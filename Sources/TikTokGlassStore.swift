import Foundation
import CoreFoundation
import Darwin

private func tikTokError(_ text: String) -> NSError {
    NSError(domain: "TikTokGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
}

enum TikTokCacheMode: String, Sendable { case indexed, cleared, inconsistent }

struct TikTokSnapshot: Sendable {
    let container: String
    let encoding: String
    let main: Bool
    let nonFullscreen: Bool
    let cacheReady: Bool
    let canRestore: Bool
    let usesStartupSnapshotOnly: Bool
    let cacheMode: TikTokCacheMode
    var antiReset = false
    var enabled: Bool { main && nonFullscreen }
}

private struct TikTokRecord: Equatable {
    let storageType: Int64
    let data: Data?
}

private final class TikTokDatabase {
    var handle: OpaquePointer?
    static let filter = " WHERE DOMAIN='com.aweme.AWEStorage.foundation' AND KEY=?"
    init(_ path: String, write: Bool) throws {
        let status = sqlite3_open_v2(path, &handle, write ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY, nil)
        guard status == SQLITE_OK else { let text = failure(); sqlite3_close(handle); handle = nil; throw text }
        sqlite3_busy_timeout(handle, 1500)
    }
    deinit { sqlite3_close(handle) }
    func failure() -> NSError { tikTokError(GL("TikTok 数据库操作失败：") + String(cString: sqlite3_errmsg(handle))) }
    func exec(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }
    func record(_ key: String, allowsPlaceholder: Bool = false) throws -> TikTokRecord {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT TYPE,DATA FROM UNIFYTABLE" + Self.filter, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, key, -1, transient) == SQLITE_OK else { throw failure() }
        let status = sqlite3_step(statement)
        if status == SQLITE_DONE { throw tikTokError(GL("TikTok 配置记录不存在（\(key)），请先启动 TikTok 一次并完全退出。")) }
        guard status == SQLITE_ROW else { throw failure() }
        guard sqlite3_column_type(statement, 0) == SQLITE_INTEGER else { throw tikTokError(GL("TikTok 配置记录 TYPE 类型异常（\(key)），未修改。")) }
        let storageType = sqlite3_column_int64(statement, 0)
        let columnType = sqlite3_column_type(statement, 1)
        let data: Data?
        if allowsPlaceholder && storageType == 0 && columnType == SQLITE_NULL {
            // TikTok 可将 Libra 缓存迁移到 chunk，留下 TYPE=0、DATA=NULL 的占位记录。
            data = nil
        } else {
            guard columnType == SQLITE_BLOB else { throw tikTokError(GL("TikTok 配置记录 DATA 类型异常（\(key)，TYPE=\(storageType)，SQLite 类型=\(columnType)），未修改。")) }
            let count = Int(sqlite3_column_bytes(statement, 1))
            guard count > 0, count <= 64 * 1024 * 1024, let bytes = sqlite3_column_blob(statement, 1) else { throw tikTokError(GL("TikTok 配置记录为空或过大（\(key)），未修改。")) }
            data = Data(bytes: bytes, count: count)
        }
        let next = sqlite3_step(statement)
        if next == SQLITE_ROW { throw tikTokError(GL("TikTok 配置记录不唯一（\(key)），已停止操作。")) }
        guard next == SQLITE_DONE else { throw failure() }
        return TikTokRecord(storageType: storageType, data: data)
    }
    func read(_ key: String = TikTokGlassStore.startupKey) throws -> Data {
        guard let data = try record(key).data else {
            throw tikTokError(GL("TikTok 配置记录 DATA 为空（\(key)），未修改。"))
        }
        return data
    }
    func update(_ data: Data, key: String = TikTokGlassStore.groupKey) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "UPDATE UNIFYTABLE SET DATA=?" + Self.filter, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let status = data.withUnsafeBytes { sqlite3_bind_blob(statement, 1, $0.baseAddress, Int32(data.count), transient) }
        guard status == SQLITE_OK, sqlite3_bind_text(statement, 2, key, -1, transient) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_DONE, sqlite3_changes(handle) == 1 else { throw failure() }
    }
    // 只管理本模块创建的三个触发器，保护整条启动快照。
    static let guardPrefix = "ga_tiktok_guard_v1_"
    func guardDefinitions() throws -> [String: String] {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT name,sql FROM sqlite_master WHERE type='trigger' AND name GLOB 'ga_tiktok_guard_v1_*'", -1, &st, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(st) }
        var result: [String: String] = [:]
        var code = sqlite3_step(st)
        while code == SQLITE_ROW {
            guard let name = sqlite3_column_text(st, 0), let sql = sqlite3_column_text(st, 1) else { throw failure() }
            result[String(cString: name)] = String(cString: sql)
            code = sqlite3_step(st)
        }
        guard code == SQLITE_DONE else { throw failure() }
        return result
    }
    static var expectedGuards: [String: String] {
        Dictionary(uniqueKeysWithValues: ["INSERT", "UPDATE", "DELETE"].map { op in
            let side = op == "INSERT" ? "NEW" : "OLD"
            let name = guardPrefix + op.lowercased()
            let sql = "CREATE TRIGGER \(name) BEFORE \(op) ON UNIFYTABLE WHEN \(side).DOMAIN='com.aweme.AWEStorage.foundation' AND \(side).KEY='com.aweme.abtestManager.persistDataKey' BEGIN SELECT RAISE(IGNORE); END"
            return (name, sql)
        })
    }
    func guardEnabled() throws -> Bool {
        let definitions = try guardDefinitions()
        guard definitions.allSatisfy({ Self.expectedGuards[$0.key] == $0.value }) else {
            throw tikTokError(GL("TikTok 防还原触发器结构不匹配，未修改。"))
        }
        guard definitions.isEmpty || definitions.count == 3 else { throw tikTokError(GL("TikTok 防还原触发器不完整，请先关闭防还原。")) }
        return definitions.count == 3
    }
    func removeGuards() throws {
        let definitions = try guardDefinitions()
        guard definitions.allSatisfy({ Self.expectedGuards[$0.key] == $0.value }) else { throw tikTokError(GL("TikTok 防还原触发器结构不匹配，未修改。")) }
        for name in definitions.keys { try exec("DROP TRIGGER " + name) }
    }
    func installGuards() throws {
        guard try guardDefinitions().isEmpty else { throw tikTokError(GL("TikTok 防还原触发器已存在。")) }
        for sql in Self.expectedGuards.values { try exec(sql) }
        guard try guardEnabled() else { throw failure() }
    }
    func backup(to url: URL) throws {
        var destination: OpaquePointer?
        guard sqlite3_open_v2(url.path, &destination, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            sqlite3_close(destination); throw tikTokError(GL("无法保存 TikTok 数据库备份。"))
        }
        defer { sqlite3_close(destination) }
        guard let backup = sqlite3_backup_init(destination, "main", handle, "main") else { throw tikTokError(GL("无法初始化 TikTok 数据库备份。")) }
        let status = sqlite3_backup_step(backup, -1)
        let finish = sqlite3_backup_finish(backup)
        guard status == SQLITE_DONE, finish == SQLITE_OK else { throw tikTokError(GL("TikTok 数据库备份未完成，未修改文件。")) }
    }
}

struct TikTokGlassStore {
    enum Operation: Sendable { case setEnabled(Bool), restore }
    static let bundle = "com.zhiliaoapp.musically"
    static let dbPath = "Library/AWEStorage/UnifyStorage.sqlite"
    static let groupKey = "com.aweme.TTKLibraCommonManager.groupData"
    static let settingsKey = "aweme.snssdk.com.v1.settings"
    static let startupKey = "com.aweme.abtestManager.persistDataKey"
    static let chunkName = "com.aweme.TTKLibraCommonManager.groupData.chunk"
    static let cachePath = "Documents/infra-filestorage/ab_chunk/regular/"
    let backupRoot: URL
#if TIKTOK_GLASS_TESTING
    var fixtureRoot: String?
    var beforeWrite: (() throws -> Void)?
    var failFileIndex: Int?
    var failCommit = false
    var failStartupUpdate = false
#endif
    init(backupRoot: URL? = nil) {
        self.backupRoot = backupRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups/TikTok")
    }
    private func cacheMode(_ metadata: [AnyHashable: Any], chunkSize: Int, groupPlaceholder: Bool) throws -> TikTokCacheMode {
        guard let sizes = metadata["sizes"] as? [String: Any], let value = sizes[Self.chunkName] as? NSNumber,
              CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
              value.doubleValue >= 0, value.doubleValue <= Double(64 * 1024 * 1024),
              value.doubleValue == Double(value.int64Value) else { throw tikTokError(GL("TikTok 辅助缓存登记长度类型不受支持，未修改。")) }
        if value.intValue == chunkSize { return .indexed }
        // SE2 已验证零索引与有效归档并存，辅助文件保持原样。
        if value.intValue == 0,
           let status = metadata["status"] as? NSNumber, CFGetTypeID(status) != CFBooleanGetTypeID(), status.doubleValue == 0,
           let keys = metadata["keys"] as? [Any], keys.isEmpty { return .cleared }
        return .inconsistent
    }
    func discover() throws -> String {
#if TIKTOK_GLASS_TESTING
        guard let fixtureRoot else { throw tikTokError(GL("没有测试目录。")) }; return fixtureRoot
#else
        var diagnostic: NSString?
        guard let root = GlassDataContainerForBundleIdentifier(Self.bundle, &diagnostic) else { throw tikTokError(GL("未找到 TikTok，请先打开一次。\n") + (diagnostic as String? ?? "")) }
        return root
#endif
    }
    func inspect(container: String) throws -> TikTokSnapshot {
        try access(container) { root in
            let db = try TikTokDatabase(path(root, Self.dbPath).path, write: false)
            let groupRecord = try db.record(Self.groupKey, allowsPlaceholder: true)
            let startup = try TikTokCodec.blobState(db.read(Self.startupKey))
            let settings = try TikTokCodec.blobState(db.read(Self.settingsKey))
            let state = try groupRecord.data.map { try TikTokCodec.blobState($0) } ?? startup
            let chunkData = try read(path(root, Self.cachePath + Self.chunkName))
            let chunk = try TikTokCodec.chunkObject(chunkData)
            let metadata = try TikTokCodec.chunkObject(read(path(root, Self.cachePath + "__metadata")))
            let auxiliary = try TikTokCodec.configurationState(chunk)
            let main = startup["main"] as? Bool == true, non = startup["nonFullscreen"] as? Bool == true
            let mode = try cacheMode(metadata, chunkSize: chunkData.count, groupPlaceholder: groupRecord.data == nil)
            let matches = startup["main"] as? Bool == settings["main"] as? Bool && startup["nonFullscreen"] as? Bool == settings["nonFullscreen"] as? Bool &&
                startup["main"] as? Bool == state["main"] as? Bool && startup["nonFullscreen"] as? Bool == state["nonFullscreen"] as? Bool &&
                (mode == .cleared || (mode == .indexed && auxiliary["main"] as? Bool == state["main"] as? Bool && auxiliary["nonFullscreen"] as? Bool == state["nonFullscreen"] as? Bool))
            return TikTokSnapshot(container: root, encoding: startup["encoding"] as? String ?? "unknown", main: main, nonFullscreen: non, cacheReady: matches, canRestore: try baseline(root) != nil, usesStartupSnapshotOnly: groupRecord.data == nil, cacheMode: mode, antiReset: try db.guardEnabled())
        }
    }
    func change(container: String, operation: Operation) throws -> String {
        try access(container) { root in
            let db = try TikTokDatabase(path(root, Self.dbPath).path, write: true)
            let urls = [path(root, Self.cachePath + Self.chunkName), path(root, Self.cachePath + "__metadata")]
            let originals = try urls.map(read)
            let groupRecord = try db.record(Self.groupKey, allowsPlaceholder: true)
            let blob = groupRecord.data
            let startupBlob = try db.read(Self.startupKey)
            let settingsBlob = try db.read(Self.settingsKey)
            let hadGuard = try db.guardEnabled()
            let chunk = try TikTokCodec.chunkObject(originals[0])
            let metadata = try TikTokCodec.chunkObject(originals[1])
            let mode = try cacheMode(metadata, chunkSize: originals[0].count, groupPlaceholder: blob == nil)
            guard mode != .inconsistent else { throw tikTokError(GL("TikTok 辅助缓存与元数据长度不匹配（登记 \((metadata["sizes"] as? [String: Any])?[Self.chunkName] ?? GL("未知"))，实际 \(originals[0].count)），未修改。")) }
            var saved = try baseline(root)
            let restoring: Bool, enabled: Bool
            switch operation { case .restore: restoring = true; enabled = false
            case .setEnabled(let value): restoring = false; enabled = value }
            if restoring && saved == nil, hadGuard {
                return try setAntiReset(container: root, enabled: false)
            }
            if restoring && saved == nil { throw tikTokError(GL("当前 TikTok 安装还没有原始设置备份。")) }
            // 旧版没有修改启动快照；首次手动操作时补存当前快照，保留旧的 Libra 基线。
            var supplementBaseline = false
            if saved != nil && saved?["startupBlob"] == nil { saved?["startupBlob"] = startupBlob; supplementBaseline = true }
            if saved != nil && saved?["settingsBlob"] == nil { saved?["settingsBlob"] = settingsBlob; supplementBaseline = true }
            // 空占位之后若由 TikTok 重新生成归档，首次手动操作再补存该归档基线。
            if saved != nil && saved?["blob"] == nil, let blob { saved?["blob"] = blob; supplementBaseline = true }
            // 在停用状态下从未修改过辅助文件，首次重新登记后再捕获它的基线。
            if mode == .indexed && saved?["auxiliaryManaged"] as? Bool == false {
                saved?["chunk"] = originals[0]; saved?["metadata"] = originals[1]
                saved?["auxiliaryManaged"] = true; supplementBaseline = true
            }
            let oldBlob = restoring ? saved?["blob"] as? Data : nil
            let oldStartup = restoring ? saved?["startupBlob"] as? Data : nil
            let oldSettings = restoring ? saved?["settingsBlob"] as? Data : nil
            let newSettings = try TikTokCodec.patchBlob(settingsBlob, enabled: enabled, original: oldSettings)
            let oldChunk: [AnyHashable: Any]?
            if restoring {
                guard let chunkData = saved?["chunk"] as? Data else {
                    throw tikTokError(GL("TikTok 原始辅助缓存备份格式异常，未修改。"))
                }
                oldChunk = try TikTokCodec.chunkObject(chunkData)
            } else { oldChunk = nil }
            let newBlob = try blob.map { try TikTokCodec.patchBlob($0, enabled: enabled, original: oldBlob) }
            let newStartup = try TikTokCodec.patchBlob(startupBlob, enabled: enabled, original: oldStartup)
            var outputs = originals
            if mode == .indexed {
                let patched = try TikTokCodec.patchConfiguration(chunk, enabled: enabled, original: oldChunk)
                let newChunk = NSDictionary(dictionary: patched).isEqual(to: chunk) ? originals[0] : try TikTokCodec.encodeChunk(patched)
                guard var sizes = metadata["sizes"] as? [String: Any] else {
                    throw tikTokError(GL("TikTok 辅助缓存元数据格式异常，未修改。"))
                }
                sizes[Self.chunkName] = newChunk.count
                var newMetadata = metadata; newMetadata["sizes"] = sizes
                let newMeta = NSDictionary(dictionary: newMetadata).isEqual(to: metadata) ? originals[1] : try TikTokCodec.encodeChunk(newMetadata)
                outputs = [newChunk, newMeta]
            }
            let base = directory(root)
            let transaction = base.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: transaction, withIntermediateDirectories: true)
            // SQLite 官方备份 API 包含 WAL 中已提交的数据，不移动或删除 WAL/SHM。
            try db.backup(to: transaction.appendingPathComponent("UnifyStorage.sqlite"))
            var record: [String: Any] = ["container": root, "bundle": Self.bundle, "groupPlaceholder": blob == nil, "startupBlob": startupBlob, "settingsBlob": settingsBlob, "chunk": originals[0], "metadata": originals[1], "auxiliaryManaged": mode == .indexed]
            if let blob { record["blob"] = blob }
            let recordData = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
            try save(recordData, to: transaction.appendingPathComponent("Before.plist"))
            if saved == nil { try save(recordData, to: base.appendingPathComponent("OriginalSettings.plist")) }
            else if supplementBaseline, let saved {
                let baselineData = try PropertyListSerialization.data(fromPropertyList: saved, format: .binary, options: 0)
                let baselineURL = base.appendingPathComponent("OriginalSettings.plist")
                try baselineData.write(to: baselineURL, options: .atomic)
                guard try Data(contentsOf: baselineURL) == baselineData else { throw tikTokError(GL("TikTok 启动快照基线保存失败，未修改目标配置。")) }
            }
            var journal: [String: Any] = ["pending": true, "container": root, "bundle": Self.bundle, "date": Date()]
            let journalURL = transaction.appendingPathComponent("Transaction.plist")
            func saveJournal() throws {
                try PropertyListSerialization.data(fromPropertyList: journal, format: .binary, options: 0).write(to: journalURL, options: .atomic)
            }
            try saveJournal()
#if TIKTOK_GLASS_TESTING
            try beforeWrite?()
#endif
            let attributes = try urls.map { try FileManager.default.attributesOfItem(atPath: $0.path) }
            try db.exec("BEGIN IMMEDIATE")
            var written: [Int] = []
            do {
                guard try db.record(Self.groupKey, allowsPlaceholder: true) == groupRecord, try db.read(Self.startupKey) == startupBlob, try db.read(Self.settingsKey) == settingsBlob, try db.guardEnabled() == hadGuard, try urls.map(read) == originals else { throw tikTokError(GL("TikTok 配置发生变化，请完全退出后重试。")) }
                try db.removeGuards()
                for index in urls.indices where outputs[index] != originals[index] {
                    try safe(root, urls[index])
                    written.append(index)
#if TIKTOK_GLASS_TESTING
                    if failFileIndex == index { try Data("partial".utf8).write(to: urls[index]); throw tikTokError(GL("模拟辅助文件写入失败")) }
#endif
                    try write(outputs[index], to: urls[index], attributes: attributes[index])
                    guard try read(urls[index]) == outputs[index] else { throw tikTokError(GL("TikTok 辅助缓存回读失败。")) }
                }
                if let newBlob, newBlob != blob { try db.update(newBlob) }
#if TIKTOK_GLASS_TESTING
                if failStartupUpdate { throw tikTokError(GL("模拟第二条数据库记录更新失败")) }
#endif
                if newStartup != startupBlob { try db.update(newStartup, key: Self.startupKey) }
                if newSettings != settingsBlob { try db.update(newSettings, key: Self.settingsKey) }
                let expectedGroup = TikTokRecord(storageType: groupRecord.storageType, data: newBlob)
                guard try db.record(Self.groupKey, allowsPlaceholder: true) == expectedGroup, try db.read(Self.startupKey) == newStartup, try db.read(Self.settingsKey) == newSettings else { throw tikTokError(GL("TikTok 数据库回读失败。")) }
                if hadGuard && enabled && !restoring { try db.installGuards() }
#if TIKTOK_GLASS_TESTING
                if failCommit { throw tikTokError(GL("模拟数据库提交失败")) }
#endif
                try db.exec("COMMIT")
            } catch {
                let failure = error.localizedDescription
                var rollbackOK = true
                do {
                    try db.exec("ROLLBACK")
                    if try db.record(Self.groupKey, allowsPlaceholder: true) != groupRecord || db.read(Self.startupKey) != startupBlob || db.read(Self.settingsKey) != settingsBlob || db.guardEnabled() != hadGuard { rollbackOK = false }
                } catch { rollbackOK = false }
                for index in written.reversed() {
                    do {
                        try safe(root, urls[index]); try write(originals[index], to: urls[index], attributes: attributes[index])
                        if try read(urls[index]) != originals[index] { rollbackOK = false }
                    } catch { rollbackOK = false }
                }
                journal["pending"] = !rollbackOK; journal["rolledBack"] = rollbackOK; try? saveJournal()
                throw tikTokError(failure + (rollbackOK ? GL("。本次修改已回滚。") : GL("。部分回滚失败，备份位于：") + transaction.path))
            }
            journal["pending"] = false; try? saveJournal()
            return restoring ? GL("已恢复 TikTok 原始开关，请重新启动 TikTok。") : enabled ? GL("已同步三份数据库配置与有效辅助缓存，请重新启动 TikTok。") : GL("已关闭液态玻璃底栏，请重新启动 TikTok。")
        }
    }
    func setAntiReset(container: String, enabled: Bool) throws -> String {
        try access(container) { root in
            let db = try TikTokDatabase(path(root, Self.dbPath).path, write: true)
            let before = try db.guardDefinitions()
            let backup = directory(root).appendingPathComponent("Guard-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
            try db.backup(to: backup.appendingPathComponent("UnifyStorage.sqlite"))
            try db.exec("BEGIN IMMEDIATE")
            do {
                guard try db.guardDefinitions() == before else { throw tikTokError(GL("TikTok 配置发生变化，请完全退出后重试。")) }
                try db.removeGuards()
                if enabled {
                    let state = try TikTokCodec.blobState(db.read(Self.startupKey))
                    guard state["main"] as? Bool == true && state["nonFullscreen"] as? Bool == true else {
                        throw tikTokError(GL("请先开启 TikTok 液态玻璃，再启用防还原。"))
                    }
                    try db.installGuards()
                }
                guard try db.guardEnabled() == enabled else { throw db.failure() }
                try db.exec("COMMIT")
            } catch { try? db.exec("ROLLBACK"); throw error }
            return enabled ? GL("已开启防还原，启动快照内其他实验也将暂停更新。") : GL("已删除防还原触发器，启动配置可正常更新。")
        }
    }
    private func path(_ root: String, _ relative: String) -> URL { URL(fileURLWithPath: root).appendingPathComponent(relative) }
    private func directory(_ root: String) -> URL { backupRoot.appendingPathComponent(URL(fileURLWithPath: root).lastPathComponent) }
    private func baseline(_ root: String) throws -> [String: Any]? {
        let url = directory(root).appendingPathComponent("OriginalSettings.plist")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let record = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any],
              record["container"] as? String == root, record["bundle"] as? String == Self.bundle,
              let chunk = record["chunk"] as? Data else { throw tikTokError(GL("TikTok 备份与当前安装不匹配。")) }
        if let value = record["blob"] {
            guard let blob = value as? Data else { throw tikTokError(GL("TikTok 原始 Libra 归档备份格式异常。")) }
            _ = try TikTokCodec.blobState(blob)
        } else {
            guard record["groupPlaceholder"] as? Bool == true, record["startupBlob"] is Data else { throw tikTokError(GL("TikTok 原始配置备份不完整。")) }
        }
        _ = try TikTokCodec.chunkObject(chunk)
        if let startup = record["startupBlob"] {
            guard let data = startup as? Data else { throw tikTokError(GL("TikTok 启动快照备份格式异常。")) }
            _ = try TikTokCodec.blobState(data)
        }
        if let data = record["settingsBlob"] as? Data { _ = try TikTokCodec.blobState(data) }
        return record
    }
    private func safe(_ root: String, _ target: URL) throws {
        guard target.path.hasPrefix(root + "/") else { throw tikTokError(GL("TikTok 文件路径越界。")) }
        var cursor = root
        for part in [""] + String(target.path.dropFirst(root.count + 1)).components(separatedBy: "/") {
            if !part.isEmpty { cursor += "/" + part }
            var info = stat()
            guard lstat(cursor, &info) == 0, (info.st_mode & S_IFMT) == (cursor == target.path ? S_IFREG : S_IFDIR) else { throw tikTokError(GL("TikTok 文件不存在或路径含符号链接：") + cursor) }
        }
    }
    private func access<T>(_ container: String, operation: (String) throws -> T) throws -> T {
        guard !container.split(separator: "/").contains("..") else { throw tikTokError(GL("TikTok 路径含非法跳转。")) }
        var root = (container as NSString).standardizingPath
        if root.hasPrefix("/private/var/") { root.removeFirst(8) }
        var own = (NSHomeDirectory() as NSString).standardizingPath
        if own.hasPrefix("/private/var/") { own.removeFirst(8) }
        guard root != own else { throw tikTokError(GL("已拒绝玻璃助手自身目录。")) }
#if TIKTOK_GLASS_TESTING
        guard let fixtureRoot, root == (fixtureRoot as NSString).standardizingPath else { throw tikTokError(GL("测试路径不合法。")) }
#else
        let prefix = "/var/mobile/Containers/Data/Application/"
        guard root.hasPrefix(prefix), UUID(uuidString: String(root.dropFirst(prefix.count))) != nil else { throw tikTokError(GL("TikTok 数据目录不合法。")) }
        var method: NSString?
        let handle = WCGrantAccess(root, &method)
        guard handle >= 0 else { throw tikTokError(GL("无法访问 TikTok：") + (method as String? ?? GL("请检查连接与签名设置"))) }
        defer { WCReleaseAccess(handle) }
#endif
        for relative in [Self.dbPath, Self.cachePath + Self.chunkName, Self.cachePath + "__metadata"] { try safe(root, path(root, relative)) }
        for suffix in ["-wal", "-shm", "-journal"] {
            let url = path(root, Self.dbPath + suffix)
            if FileManager.default.fileExists(atPath: url.path) { try safe(root, url) }
        }
        return try operation(root)
    }
    private func read(_ url: URL) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw tikTokError(GL("无法读取 TikTok 文件：") + url.lastPathComponent) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? file.close() }
        let data = try file.read(upToCount: 64 * 1024 * 1024 + 1) ?? Data()
        guard !data.isEmpty, data.count <= 64 * 1024 * 1024 else { throw tikTokError(GL("TikTok 文件为空或过大。")) }
        return data
    }
    private func save(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .withoutOverwriting)
        guard try Data(contentsOf: url) == data else { throw tikTokError(GL("TikTok 备份回读失败。")) }
    }
    private func write(_ data: Data, to url: URL, attributes: [FileAttributeKey: Any]) throws {
        try data.write(to: url, options: .atomic)
        var keep: [FileAttributeKey: Any] = [.posixPermissions: attributes[.posixPermissions] ?? 0o600]
#if os(iOS)
        keep[.protectionKey] = attributes[.protectionKey]
#endif
        try FileManager.default.setAttributes(keep, ofItemAtPath: url.path)
    }
}
