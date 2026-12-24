import Foundation
import CryptoKit

@main
struct TikTokPlaceholderTests {
    static func main() throws {
        let fs = FileManager.default
        let work = fs.temporaryDirectory.appendingPathComponent("TikTokPlaceholder-" + UUID().uuidString)
        let root = work.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: work) }
        let fixture = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let dbURL = root.appendingPathComponent(TikTokGlassStore.dbPath)
        let chunkURL = root.appendingPathComponent(TikTokGlassStore.cachePath + TikTokGlassStore.chunkName)
        let metadataURL = root.appendingPathComponent(TikTokGlassStore.cachePath + "__metadata")
        try fs.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fs.createDirectory(at: chunkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var count = 0
        func check(_ condition: Bool, _ name: String) { precondition(condition, name); count += 1 }
        func reject(_ operation: () throws -> Void, containing: String? = nil) {
            do { try operation(); preconditionFailure("应拒绝操作") }
            catch { if let containing { precondition(error.localizedDescription.contains(containing), error.localizedDescription) }; count += 1 }
        }
        var db: OpaquePointer?
        precondition(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func exec(_ sql: String) { precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK) }
        exec("CREATE TABLE UNIFYTABLE (DOMAIN TEXT,KEY TEXT,TYPE INTEGER,DATA BLOB,PRIMARY KEY(DOMAIN,KEY)); PRAGMA journal_mode=WAL;")
        func setBlob(_ data: Data, key: String) {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO UNIFYTABLE VALUES('com.aweme.AWEStorage.foundation',?,7,?)", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            precondition(sqlite3_bind_text(statement, 1, key, -1, transient) == SQLITE_OK)
            let status = data.withUnsafeBytes { sqlite3_bind_blob(statement, 2, $0.baseAddress, Int32(data.count), transient) }
            precondition(status == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE)
        }
        func startup() -> Data {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DATA FROM UNIFYTABLE WHERE KEY='com.aweme.abtestManager.persistDataKey'", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            precondition(sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_type(statement, 0) == SQLITE_BLOB)
            return Data(bytes: sqlite3_column_blob(statement, 0), count: Int(sqlite3_column_bytes(statement, 0)))
        }
        func placeholder() -> Bool {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT TYPE,DATA FROM UNIFYTABLE WHERE KEY='com.aweme.TTKLibraCommonManager.groupData'", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            return sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int64(statement, 0) == 0 && sqlite3_column_type(statement, 1) == SQLITE_NULL && sqlite3_step(statement) == SQLITE_DONE
        }
        func markPlaceholder() { exec("INSERT OR REPLACE INTO UNIFYTABLE VALUES('com.aweme.AWEStorage.foundation','com.aweme.TTKLibraCommonManager.groupData',0,NULL);") }
        func unrelatedFingerprint() -> SHA256.Digest {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DOMAIN,KEY,TYPE,DATA FROM UNIFYTABLE WHERE KEY NOT IN ('com.aweme.abtestManager.persistDataKey','aweme.snssdk.com.v1.settings') ORDER BY DOMAIN,KEY", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            var hash = SHA256()
            while sqlite3_step(statement) == SQLITE_ROW {
                for index: Int32 in 0..<4 {
                    var type = sqlite3_column_type(statement, index).littleEndian
                    withUnsafeBytes(of: &type) { hash.update(data: Data($0)) }
                    var size = UInt64(sqlite3_column_bytes(statement, index)).littleEndian
                    withUnsafeBytes(of: &size) { hash.update(data: Data($0)) }
                    if let pointer = sqlite3_column_blob(statement, index) { hash.update(data: Data(bytes: pointer, count: Int(sqlite3_column_bytes(statement, index)))) }
                }
            }
            return hash.finalize()
        }
        markPlaceholder()
        setBlob(fixture, key: TikTokGlassStore.startupKey)
        setBlob(fixture, key: TikTokGlassStore.settingsKey)
        exec("INSERT INTO UNIFYTABLE VALUES('other','untouched',42,X'010203');")
        let group = "ttk_tabbar_liquid_glass_config", main = "ttk_tabbar_liquid_glass_enabled"
        let chunk = try TikTokCodec.encodeChunk([group: [main: false, "unrelated": "keep"], "later": "preserve"])
        let metadata = try TikTokCodec.encodeChunk(["sizes": [TikTokGlassStore.chunkName: chunk.count, "other": 77]])
        try chunk.write(to: chunkURL); try metadata.write(to: metadataURL)
        var store = TikTokGlassStore(backupRoot: work.appendingPathComponent("Backups")); store.fixtureRoot = root.path
        let fingerprint = unrelatedFingerprint()
        let initial = try store.inspect(container: root.path)
        check(!initial.enabled && initial.cacheReady && initial.usesStartupSnapshotOnly, "空占位使用真实启动快照检测")
        check(placeholder() && startup() == fixture && unrelatedFingerprint() == fingerprint, "检测不修改空占位或其他数据库行")
        check(!fs.fileExists(atPath: store.backupRoot.path), "检测不创建备份")
        check(try Data(contentsOf: chunkURL) == chunk && Data(contentsOf: metadataURL) == metadata, "检测不改辅助文件")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let on = try store.inspect(container: root.path)
        check(on.enabled && on.cacheReady && on.usesStartupSnapshotOnly, "空占位开启后状态就绪")
        check(placeholder() && unrelatedFingerprint() == fingerprint, "开启不复活空记录也不改 TYPE 或其他行")
        let encoding = fixture.starts(with: Data("bplist00".utf8)) ? "bplist" : "ttzip-zstd"
        check(try on.encoding == encoding && TikTokCodec.blobState(startup())["encoding"] as? String == encoding, "保留启动快照封装")
        let baselineURL = store.backupRoot.appendingPathComponent(root.lastPathComponent).appendingPathComponent("OriginalSettings.plist")
        let original = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(original["blob"] == nil && original["groupPlaceholder"] as? Bool == true && original["startupBlob"] as? Data == fixture, "备份准确记录空占位而不虚构归档")
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        check(!(try store.inspect(container: root.path)).enabled && placeholder(), "关闭保持空占位")
        _ = try store.change(container: root.path, operation: .restore)
        check(try TikTokCodec.blobState(startup()) as NSDictionary == TikTokCodec.blobState(fixture) as NSDictionary, "恢复首次启动快照目标值")
        check(try Data(contentsOf: chunkURL) == chunk && placeholder() && unrelatedFingerprint() == fingerprint, "恢复保留原始缓存与空占位")
        let beforeStartup = startup(), beforeChunk = try Data(contentsOf: chunkURL), beforeMetadata = try Data(contentsOf: metadataURL)
        for kind in 0..<4 {
            var failing = store
            if kind < 2 { failing.failFileIndex = kind }
            else if kind == 2 { failing.failStartupUpdate = true }
            else { failing.failCommit = true }
            reject { _ = try failing.change(container: root.path, operation: .setEnabled(true)) }
            check(startup() == beforeStartup && placeholder() && unrelatedFingerprint() == fingerprint, "失败回滚启动快照且空占位保持原样")
            check(try Data(contentsOf: chunkURL) == beforeChunk && Data(contentsOf: metadataURL) == beforeMetadata, "失败回滚两个辅助文件")
        }
        // TikTok 在检测和写入之间重新生成 Libra 归档时必须停止，保留并发结果。
        var race = store; race.beforeWrite = { setBlob(fixture, key: TikTokGlassStore.groupKey) }
        reject({ _ = try race.change(container: root.path, operation: .setEnabled(true)) }, containing: "配置发生变化")
        check(startup() == beforeStartup && !placeholder(), "并发重建记录不会被覆盖")
        check(try Data(contentsOf: chunkURL) == beforeChunk, "并发变化不改辅助缓存")
        let baselineBeforeInspect = try Data(contentsOf: baselineURL)
        _ = try store.inspect(container: root.path)
        check(try Data(contentsOf: baselineURL) == baselineBeforeInspect, "只读检测不补全空占位基线")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let supplemented = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(supplemented["blob"] as? Data == fixture && supplemented["startupBlob"] as? Data == fixture, "首次手动操作捕获重新生成的归档，不覆盖启动基线")
        _ = try store.change(container: root.path, operation: .restore)
        check(!((try store.inspect(container: root.path)).enabled), "补存后的基线可以恢复")
        markPlaceholder()
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        check(try placeholder() && store.inspect(container: root.path).enabled, "旧版有归档基线时仍接受当前空占位")
        _ = try store.change(container: root.path, operation: .restore)
        check(placeholder() && unrelatedFingerprint() == fingerprint, "旧版恢复不把历史归档写回已清空的记录")
        var legacy = supplemented; legacy.removeValue(forKey: "startupBlob"); legacy.removeValue(forKey: "groupPlaceholder")
        try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0).write(to: baselineURL)
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let migrated = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(migrated["blob"] as? Data == fixture && migrated["startupBlob"] is Data && placeholder(), "兼容 1.6.1 备份并保留当前空占位")
        _ = try store.change(container: root.path, operation: .restore)
        let validationStartup = startup(), validationChunk = try Data(contentsOf: chunkURL)
        for mutation in [
            "UPDATE UNIFYTABLE SET TYPE=7,DATA=NULL WHERE KEY='com.aweme.TTKLibraCommonManager.groupData'",
            "UPDATE UNIFYTABLE SET TYPE=0,DATA=X'' WHERE KEY='com.aweme.TTKLibraCommonManager.groupData'",
            "DELETE FROM UNIFYTABLE WHERE KEY='com.aweme.TTKLibraCommonManager.groupData'"
        ] {
            exec(mutation)
            reject { _ = try store.inspect(container: root.path) }
            reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
            check(try Data(contentsOf: chunkURL) == validationChunk && startup() == validationStartup, "未知空值或缺失记录不改目标文件")
            markPlaceholder()
        }
        exec("UPDATE UNIFYTABLE SET TYPE=0,DATA=NULL WHERE KEY='com.aweme.abtestManager.persistDataKey'")
        reject({ _ = try store.inspect(container: root.path) }, containing: "DATA 类型异常")
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        check(try placeholder() && Data(contentsOf: chunkURL) == validationChunk, "启动快照为空时不以辅助缓存误报成功")
        setBlob(validationStartup, key: TikTokGlassStore.startupKey)
        try Data("invalid".utf8).write(to: chunkURL)
        reject { _ = try store.inspect(container: root.path) }
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        check(startup() == validationStartup && placeholder(), "空占位模式仍校验辅助缓存结构")
        try validationChunk.write(to: chunkURL)
        exec("ALTER TABLE UNIFYTABLE RENAME TO ORIGINALTABLE;")
        reject({ _ = try store.inspect(container: root.path) }, containing: "数据库操作失败")
        exec("CREATE VIEW UNIFYTABLE AS SELECT * FROM ORIGINALTABLE UNION ALL SELECT * FROM ORIGINALTABLE WHERE KEY='com.aweme.TTKLibraCommonManager.groupData';")
        reject({ _ = try store.inspect(container: root.path) }, containing: "记录不唯一")
        reject({ _ = try store.change(container: root.path, operation: .setEnabled(true)) }, containing: "记录不唯一")
        exec("DROP VIEW UNIFYTABLE; ALTER TABLE ORIGINALTABLE RENAME TO UNIFYTABLE;")
        check(startup() == validationStartup && placeholder() && unrelatedFingerprint() == fingerprint, "数据库失败和重复记录拒绝后其他数据不变")
        print("TikTokPlaceholderTests [\(encoding)]: \(count) checks passed")
    }
}
