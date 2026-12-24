import Foundation
import CryptoKit

@main
struct TikTokFileTests {
    static func main() throws {
        let fs = FileManager.default
        let work = fs.temporaryDirectory.appendingPathComponent("TikTokTests-" + UUID().uuidString)
        try fs.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: work) }
        let fixture = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        var count = 0
        func check(_ condition: Bool, _ name: String) { precondition(condition, name); count += 1 }
        func reject(_ operation: () throws -> Void) { do { try operation(); preconditionFailure("应拒绝") } catch { count += 1 } }
        let root = work.appendingPathComponent("11111111-1111-1111-1111-111111111111")
        let dbURL = root.appendingPathComponent(TikTokGlassStore.dbPath)
        let chunkURL = root.appendingPathComponent(TikTokGlassStore.cachePath + TikTokGlassStore.chunkName)
        let metaURL = root.appendingPathComponent(TikTokGlassStore.cachePath + "__metadata")
        try fs.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fs.createDirectory(at: chunkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let realDatabase = CommandLine.arguments.count > 2 && !CommandLine.arguments[2].hasPrefix("--")
        if realDatabase {
            let source = URL(fileURLWithPath: CommandLine.arguments[2])
            for suffix in ["", "-wal", "-shm"] {
                let file = source.appendingPathComponent("UnifyStorage.sqlite" + suffix)
                if fs.fileExists(atPath: file.path) { try fs.copyItem(at: file, to: URL(fileURLWithPath: dbURL.path + suffix)) }
            }
        }
        var db: OpaquePointer?
        check(sqlite3_open(dbURL.path, &db) == SQLITE_OK, "创建数据库")
        defer { sqlite3_close(db) }
        func exec(_ query: String) { precondition(sqlite3_exec(db, query, nil, nil, nil) == SQLITE_OK) }
        exec("PRAGMA journal_mode=WAL;")
        if !realDatabase { exec("CREATE TABLE UNIFYTABLE (DOMAIN TEXT, KEY TEXT, TYPE INTEGER, DATA BLOB, PRIMARY KEY(DOMAIN,KEY));") }
        func setBlob(_ data: Data, key: String = TikTokGlassStore.groupKey) {
            var st: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO UNIFYTABLE VALUES('com.aweme.AWEStorage.foundation',?,7,?)", -1, &st, nil) == SQLITE_OK)
            defer { sqlite3_finalize(st) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            precondition(sqlite3_bind_text(st, 1, key, -1, transient) == SQLITE_OK)
            let status = data.withUnsafeBytes { sqlite3_bind_blob(st, 2, $0.baseAddress, Int32(data.count), transient) }
            precondition(status == SQLITE_OK && sqlite3_step(st) == SQLITE_DONE)
        }
        func getBlob(_ key: String = TikTokGlassStore.groupKey) -> Data {
            var st: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DATA FROM UNIFYTABLE WHERE DOMAIN='com.aweme.AWEStorage.foundation' AND KEY=?", -1, &st, nil) == SQLITE_OK)
            precondition(sqlite3_bind_text(st, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK)
            defer { sqlite3_finalize(st) }; precondition(sqlite3_step(st) == SQLITE_ROW)
            return Data(bytes: sqlite3_column_blob(st, 0), count: Int(sqlite3_column_bytes(st, 0)))
        }
        if realDatabase { check(getBlob() == fixture, "实际导出数据库和 WAL 提供预期的当前记录") }
        else { setBlob(fixture) }
        if !realDatabase {
            let file = CommandLine.arguments[1]
            let paired = CommandLine.arguments.contains("--startup=same") ? file : file.hasSuffix(".bplist") ? String(file.dropLast(7)) : file + ".bplist"
            setBlob(try Data(contentsOf: URL(fileURLWithPath: paired)), key: TikTokGlassStore.startupKey)
        }
        let startupFixture = getBlob(TikTokGlassStore.startupKey)
        let startupPrefix = startupFixture.starts(with: Data("bplist00".utf8)) ? 8 : 6
        setBlob(startupFixture, key: TikTokGlassStore.settingsKey)
        exec("INSERT INTO UNIFYTABLE VALUES('other','unrelated',3,X'010203');")
        func otherRecordsFingerprint() -> SHA256.Digest {
            var st: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DOMAIN,KEY,TYPE,DATA FROM UNIFYTABLE ORDER BY DOMAIN,KEY", -1, &st, nil) == SQLITE_OK)
            defer { sqlite3_finalize(st) }
            var hash = SHA256()
            while sqlite3_step(st) == SQLITE_ROW {
                let isTarget = String(cString: sqlite3_column_text(st, 0)) == "com.aweme.AWEStorage.foundation" && [TikTokGlassStore.groupKey, TikTokGlassStore.startupKey, TikTokGlassStore.settingsKey].contains(String(cString: sqlite3_column_text(st, 1)))
                for index: Int32 in 0..<4 {
                    var type = sqlite3_column_type(st, index).littleEndian
                    withUnsafeBytes(of: &type) { hash.update(data: Data($0)) }
                    let omitted = isTarget && index == 3
                    var size = UInt64(omitted ? 0 : Int(sqlite3_column_bytes(st, index))).littleEndian
                    withUnsafeBytes(of: &size) { hash.update(data: Data($0)) }
                    if !omitted, let bytes = sqlite3_column_blob(st, index) { hash.update(data: Data(bytes: bytes, count: Int(sqlite3_column_bytes(st, index)))) }
                }
            }
            return hash.finalize()
        }
        let untouchedFingerprint = otherRecordsFingerprint()
        let group = "ttk_tabbar_liquid_glass_config", main = "ttk_tabbar_liquid_glass_enabled", non = "ttk_tabbar_non_fullscreen_liquid_glass_enabled"
        let config: [String: Any] = [group: [main: false, "other": "preserve"], "unrelated": "keep", "large": Int64(9007199254740993)]
        let chunk = try TikTokCodec.encodeChunk(config)
        let meta = try TikTokCodec.encodeChunk(["sizes": [TikTokGlassStore.chunkName: chunk.count, "other.chunk": 77], "unknown": "keep"])
        try chunk.write(to: chunkURL); try meta.write(to: metaURL)
        var store = TikTokGlassStore(backupRoot: work.appendingPathComponent("Backups")); store.fixtureRoot = root.path
        check(try store.discover() == root.path, "发现")
        let initial = try store.inspect(container: root.path)
        check(!initial.enabled && initial.cacheReady && !initial.canRestore, "检测原始状态")
        check(getBlob() == fixture, "检测不写主记录")
        check(getBlob(TikTokGlassStore.startupKey) == startupFixture, "检测不写启动快照")
        check(try Data(contentsOf: chunkURL) == chunk, "检测不写辅助文件")
        check(!fs.fileExists(atPath: store.backupRoot.path), "检测不创建备份")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let state = try store.inspect(container: root.path)
        check(state.enabled && state.cacheReady && state.canRestore, "开启三个文件同步")
        let mainState = try TikTokCodec.blobState(getBlob())
        check(mainState["main"] as? Bool == true && mainState["nonFullscreen"] as? Bool == true, "布尔开关")
        let startupState = try TikTokCodec.blobState(getBlob(TikTokGlassStore.startupKey))
        check(startupState["main"] as? Bool == true && startupState["nonFullscreen"] as? Bool == true, "启动快照两个开关同步")
        check(getBlob(TikTokGlassStore.startupKey).prefix(startupPrefix) == startupFixture.prefix(startupPrefix), "启动快照保留自身封装")
        check(otherRecordsFingerprint() == untouchedFingerprint, "开启只更新目标 DATA，其他行和 TYPE 保持一致")
        let prefixLength = fixture.starts(with: Data("bplist00".utf8)) ? 8 : 6
        check(getBlob().prefix(prefixLength) == fixture.prefix(prefixLength), "开启保留原始封装格式")
        check(state.encoding == (startupPrefix == 8 ? "bplist" : "ttzip-zstd"), "状态准确报告生效启动快照的编码")
        check(try TikTokCodec.blobState(getBlob(TikTokGlassStore.settingsKey))["main"] as? Bool == true, "第三条记录同步开启")
        _ = try store.setAntiReset(container: root.path, enabled: true)
        check((try store.inspect(container: root.path)).antiReset, "防还原真实状态")
        let guarded = getBlob(TikTokGlassStore.startupKey)
        setBlob(startupFixture, key: TikTokGlassStore.startupKey)
        check(getBlob(TikTokGlassStore.startupKey) == guarded, "防还原拦截 replace")
        exec("UPDATE UNIFYTABLE SET DATA=X'00' WHERE KEY='com.aweme.abtestManager.persistDataKey'")
        exec("DELETE FROM UNIFYTABLE WHERE KEY='com.aweme.abtestManager.persistDataKey'")
        check(getBlob(TikTokGlassStore.startupKey) == guarded, "防还原拦截 update delete")
        var failedGuard = store; failedGuard.failCommit = true
        reject { _ = try failedGuard.change(container: root.path, operation: .setEnabled(false)) }
        check((try store.inspect(container: root.path)).antiReset && getBlob(TikTokGlassStore.startupKey) == guarded, "失败回滚同时恢复触发器")
        _ = try store.change(container: root.path, operation: .restore)
        check(!(try store.inspect(container: root.path)).antiReset, "恢复删除触发器")
        check(try TikTokCodec.blobState(getBlob(TikTokGlassStore.settingsKey))["main"] as? Bool != true, "恢复第三条记录")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        _ = try store.setAntiReset(container: root.path, enabled: true)
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        check(!(try store.inspect(container: root.path)).antiReset, "关闭底栏删除触发器")
        reject { _ = try store.setAntiReset(container: root.path, enabled: true) }
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        _ = try store.setAntiReset(container: root.path, enabled: true)
        _ = try store.setAntiReset(container: root.path, enabled: false)
        check(!(try store.inspect(container: root.path)).antiReset, "独立关闭防还原")
        let beforeSettings = getBlob(TikTokGlassStore.settingsKey)
        var settingsRace = store
        settingsRace.beforeWrite = { setBlob(startupFixture, key: TikTokGlassStore.settingsKey) }
        reject { _ = try settingsRace.change(container: root.path, operation: .setEnabled(false)) }
        check(getBlob(TikTokGlassStore.settingsKey) == startupFixture, "第三条记录并发修改不会被覆盖")
        setBlob(beforeSettings, key: TikTokGlassStore.settingsKey)
        let enabledBlob = getBlob(), enabledChunk = try Data(contentsOf: chunkURL)
        setBlob(startupFixture, key: TikTokGlassStore.startupKey)
        check(!(try store.inspect(container: root.path)).enabled, "复现旧版主记录已开但启动快照未开，不误报就绪")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        check(try getBlob() == enabledBlob && Data(contentsOf: chunkURL) == enabledChunk, "重复开启幂等")
        let encoded = try TikTokCodec.chunkObject(Data(contentsOf: chunkURL))
        check(encoded["unrelated"] as? String == "keep" && encoded["large"] as? Int64 == 9007199254740993, "保留其他 JSON 字段和大整数")
        let metadata = try TikTokCodec.chunkObject(Data(contentsOf: metaURL))
        check((metadata["sizes"] as? [String: Int])?["other.chunk"] == 77 && metadata["unknown"] as? String == "keep", "保留其他元数据")
        check(fs.fileExists(atPath: dbURL.path + "-wal") && fs.fileExists(atPath: dbURL.path + "-shm"), "保留 WAL SHM")
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        check(!(try store.inspect(container: root.path)).main, "关闭")
        check(try TikTokCodec.blobState(getBlob(TikTokGlassStore.startupKey))["main"] as? Bool == false, "启动快照关闭")
        check(otherRecordsFingerprint() == untouchedFingerprint, "关闭保留其他全部记录")
        var later = try TikTokCodec.chunkObject(Data(contentsOf: chunkURL)); later["serverNew"] = "later"
        let laterData = try TikTokCodec.encodeChunk(later); try laterData.write(to: chunkURL)
        var laterMeta = try TikTokCodec.chunkObject(Data(contentsOf: metaURL)); var sizes = laterMeta["sizes"] as! [String: Any]; sizes[TikTokGlassStore.chunkName] = laterData.count; laterMeta["sizes"] = sizes
        try TikTokCodec.encodeChunk(laterMeta).write(to: metaURL)
        _ = try store.change(container: root.path, operation: .restore)
        let restored = try TikTokCodec.chunkObject(Data(contentsOf: chunkURL)); let restoredGroup = restored[group] as! [String: Any]
        check(restored["serverNew"] as? String == "later" && restoredGroup[non] == nil && restoredGroup[main] as? Bool == false, "只恢复目标键")
        check(try TikTokCodec.blobState(getBlob())["nonFullscreen"] as? Bool == false, "主记录恢复")
        check(getBlob().prefix(prefixLength) == fixture.prefix(prefixLength), "恢复保留当前封装格式")
        check(try TikTokCodec.blobState(getBlob(TikTokGlassStore.startupKey))["nonFullscreen"] as? Bool == false, "启动快照恢复原始字段")
        check(getBlob(TikTokGlassStore.startupKey).prefix(startupPrefix) == startupFixture.prefix(startupPrefix), "恢复保留启动快照当前封装")
        check(otherRecordsFingerprint() == untouchedFingerprint, "恢复保留其他全部记录")
        let baselineURL = store.backupRoot.appendingPathComponent(root.lastPathComponent).appendingPathComponent("OriginalSettings.plist")
        var legacy = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        legacy.removeValue(forKey: "startupBlob")
        let legacyData = try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)
        try legacyData.write(to: baselineURL)
        _ = try store.inspect(container: root.path)
        check(try Data(contentsOf: baselineURL) == legacyData, "只读检测不迁移旧备份")
        let startupBeforeMigration = getBlob(TikTokGlassStore.startupKey)
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let migrated = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(migrated["blob"] as? Data == legacy["blob"] as? Data && migrated["startupBlob"] as? Data == startupBeforeMigration, "旧备份保留首次基线，补存未管理过的启动快照")
        _ = try store.change(container: root.path, operation: .restore)
        let beforeBlob = getBlob(), beforeStartup = getBlob(TikTokGlassStore.startupKey), beforeChunk = try Data(contentsOf: chunkURL), beforeMeta = try Data(contentsOf: metaURL)
        for index in [0, 1] {
            var failure = store; failure.failFileIndex = index
            reject { _ = try failure.change(container: root.path, operation: .setEnabled(true)) }
            check(getBlob() == beforeBlob, "辅助失败数据库回滚")
            check(getBlob(TikTokGlassStore.startupKey) == beforeStartup, "辅助失败启动快照保持原样")
            check(try Data(contentsOf: chunkURL) == beforeChunk, "辅助失败 chunk 回滚")
            check(try Data(contentsOf: metaURL) == beforeMeta, "辅助失败元数据回滚")
        }
        var failure = store; failure.failCommit = true
        reject { _ = try failure.change(container: root.path, operation: .setEnabled(true)) }
        check(getBlob() == beforeBlob, "提交失败主记录回滚")
        check(getBlob(TikTokGlassStore.startupKey) == beforeStartup, "提交失败启动快照回滚")
        check(try Data(contentsOf: chunkURL) == beforeChunk, "提交失败辅助回滚")
        check(try Data(contentsOf: metaURL) == beforeMeta, "提交失败元数据回滚")
        check(otherRecordsFingerprint() == untouchedFingerprint, "提交失败不改变其他记录")
        var secondRecordFailure = store; secondRecordFailure.failStartupUpdate = true
        reject { _ = try secondRecordFailure.change(container: root.path, operation: .setEnabled(true)) }
        check(getBlob() == beforeBlob && getBlob(TikTokGlassStore.startupKey) == beforeStartup, "第二条记录失败时两条记录共同回滚")
        check(try Data(contentsOf: chunkURL) == beforeChunk && Data(contentsOf: metaURL) == beforeMeta, "第二条记录失败时辅助文件回滚")
        var race = store; race.beforeWrite = { try Data("changed".utf8).write(to: chunkURL) }
        reject { _ = try race.change(container: root.path, operation: .setEnabled(true)) }
        check(try getBlob() == beforeBlob && Data(contentsOf: chunkURL) == Data("changed".utf8), "不覆盖并发修改")
        try beforeChunk.write(to: chunkURL)
        var startupRace = store
        let concurrentStartup = try TikTokCodec.patchBlob(beforeStartup, enabled: true, original: nil)
        startupRace.beforeWrite = { setBlob(concurrentStartup, key: TikTokGlassStore.startupKey) }
        reject { _ = try startupRace.change(container: root.path, operation: .setEnabled(true)) }
        check(getBlob() == beforeBlob && getBlob(TikTokGlassStore.startupKey) == concurrentStartup, "不覆盖启动快照并发修改")
        setBlob(beforeStartup, key: TikTokGlassStore.startupKey)
        let bad = Data("unknown!configuration".utf8)
        setBlob(bad)
        reject { _ = try store.inspect(container: root.path) }
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        check(getBlob() == bad, "未知编码拒绝写入")
        check(try Data(contentsOf: chunkURL) == beforeChunk, "未知编码不修改辅助缓存")
        setBlob(beforeBlob)
        setBlob(bad, key: TikTokGlassStore.startupKey)
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        check(try getBlob() == beforeBlob && Data(contentsOf: chunkURL) == beforeChunk, "未知启动快照格式拒绝且不改变主记录和缓存")
        setBlob(beforeStartup, key: TikTokGlassStore.startupKey)
        exec("DELETE FROM UNIFYTABLE WHERE KEY='com.aweme.abtestManager.persistDataKey';")
        reject { _ = try store.inspect(container: root.path) }
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        check(try getBlob() == beforeBlob && Data(contentsOf: chunkURL) == beforeChunk, "缺失启动快照不误报成功也不写文件")
        setBlob(beforeStartup, key: TikTokGlassStore.startupKey)
        var untouched: OpaquePointer?
        check(sqlite3_prepare_v2(db, "SELECT TYPE,hex(DATA) FROM UNIFYTABLE WHERE DOMAIN='other' AND KEY='unrelated'", -1, &untouched, nil) == SQLITE_OK, "检查其他记录")
        check(sqlite3_step(untouched) == SQLITE_ROW && sqlite3_column_int(untouched, 0) == 3 && String(cString: sqlite3_column_text(untouched, 1)) == "010203", "其他记录逐值保持原样")
        sqlite3_finalize(untouched)
        reject { _ = try store.inspect(container: root.path + "/../bad") }
        try fs.removeItem(at: chunkURL); try fs.createSymbolicLink(at: chunkURL, withDestinationURL: metaURL)
        reject { _ = try store.inspect(container: root.path) }
        print("TikTokFileTests [\(prefixLength == 8 ? "bplist" : "ttzip-zstd")\(realDatabase ? ", real database" : "")]: \(count) checks passed")
    }
}
