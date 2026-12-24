import Foundation
import CryptoKit

@main
struct TikTokClearedCacheTests {
    static func main() throws {
        let fs = FileManager.default
        let work = fs.temporaryDirectory.appendingPathComponent("TikTokCleared-" + UUID().uuidString)
        let root = work.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: work) }
        let fixture = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let enabledFixture = try TikTokCodec.patchBlob(fixture, enabled: true, original: nil)
        let dbURL = root.appendingPathComponent(TikTokGlassStore.dbPath)
        let chunkURL = root.appendingPathComponent(TikTokGlassStore.cachePath + TikTokGlassStore.chunkName)
        let metadataURL = root.appendingPathComponent(TikTokGlassStore.cachePath + "__metadata")
        try fs.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fs.createDirectory(at: chunkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var count = 0
        func check(_ value: Bool, _ name: String) { precondition(value, name); count += 1 }
        func reject(_ operation: () throws -> Void) { do { try operation(); preconditionFailure("应停止写入") } catch { count += 1 } }
        var db: OpaquePointer?
        precondition(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func exec(_ sql: String) { precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK) }
        exec("CREATE TABLE UNIFYTABLE (DOMAIN TEXT,KEY TEXT,TYPE INTEGER,DATA BLOB,PRIMARY KEY(DOMAIN,KEY)); PRAGMA journal_mode=WAL;")
        func setBlob(_ data: Data, key: String = TikTokGlassStore.startupKey) {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO UNIFYTABLE VALUES('com.aweme.AWEStorage.foundation',?,7,?)", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            precondition(sqlite3_bind_text(statement, 1, key, -1, transient) == SQLITE_OK)
            let result = data.withUnsafeBytes { sqlite3_bind_blob(statement, 2, $0.baseAddress, Int32(data.count), transient) }
            precondition(result == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE)
        }
        func startup() -> Data {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DATA FROM UNIFYTABLE WHERE KEY='com.aweme.abtestManager.persistDataKey'", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }; precondition(sqlite3_step(statement) == SQLITE_ROW)
            return Data(bytes: sqlite3_column_blob(statement, 0), count: Int(sqlite3_column_bytes(statement, 0)))
        }
        func markPlaceholder() { exec("INSERT OR REPLACE INTO UNIFYTABLE VALUES('com.aweme.AWEStorage.foundation','com.aweme.TTKLibraCommonManager.groupData',0,NULL);") }
        func otherRows() -> SHA256.Digest {
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(db, "SELECT DOMAIN,KEY,TYPE,DATA FROM UNIFYTABLE WHERE KEY NOT IN ('com.aweme.abtestManager.persistDataKey','aweme.snssdk.com.v1.settings') ORDER BY DOMAIN,KEY", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            var hash = SHA256()
            while sqlite3_step(statement) == SQLITE_ROW {
                for column: Int32 in 0..<4 {
                    var type = sqlite3_column_type(statement, column).littleEndian
                    withUnsafeBytes(of: &type) { hash.update(data: Data($0)) }
                    var size = UInt64(sqlite3_column_bytes(statement, column)).littleEndian
                    withUnsafeBytes(of: &size) { hash.update(data: Data($0)) }
                    if let bytes = sqlite3_column_blob(statement, column) { hash.update(data: Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))) }
                }
            }
            return hash.finalize()
        }
        markPlaceholder(); setBlob(enabledFixture); setBlob(enabledFixture, key: TikTokGlassStore.settingsKey)
        exec("INSERT INTO UNIFYTABLE VALUES('other','untouched',3,X'010203');")
        let untouched = otherRows()
        let group = "ttk_tabbar_liquid_glass_config", main = "ttk_tabbar_liquid_glass_enabled"
        let chunk = try TikTokCodec.encodeChunk([group: [main: false], "server": "keep"])
        let metadata: [String: Any] = ["status": 0, "keys": [], "timestamp": 123.5, "sizes": [TikTokGlassStore.chunkName: 0, "other.chunk": 14]]
        let metadataData = try TikTokCodec.encodeChunk(metadata)
        try chunk.write(to: chunkURL); try metadataData.write(to: metadataURL)
        var store = TikTokGlassStore(backupRoot: work.appendingPathComponent("Backups")); store.fixtureRoot = root.path
        let initial = try store.inspect(container: root.path)
        check(initial.enabled && initial.cacheReady && initial.cacheMode == .cleared, "旧 chunk 仍关闭也不改变真实启动开关显示")
        check(startup() == enabledFixture && otherRows() == untouched, "检测不修改数据库")
        check(try Data(contentsOf: chunkURL) == chunk && Data(contentsOf: metadataURL) == metadataData, "检测不重新登记或改写清空的缓存索引")
        check(!fs.fileExists(atPath: store.backupRoot.path), "检测不创建备份")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        check(startup() == enabledFixture && otherRows() == untouched, "重复开启保持原数据库内容")
        let baselineURL = store.backupRoot.appendingPathComponent(root.lastPathComponent).appendingPathComponent("OriginalSettings.plist")
        let original = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(original["auxiliaryManaged"] as? Bool == false, "备份注明尚未修改停用缓存")
        var noAuxWrite = store; noAuxWrite.failFileIndex = 0
        _ = try noAuxWrite.change(container: root.path, operation: .setEnabled(false))
        let off = try store.inspect(container: root.path)
        check(!off.enabled && off.cacheReady, "关闭只由生效启动快照判断")
        check(try Data(contentsOf: chunkURL) == chunk && Data(contentsOf: metadataURL) == metadataData, "关闭不访问辅助写入分支，两个文件字节不变")
        _ = try store.change(container: root.path, operation: .restore)
        check((try store.inspect(container: root.path)).enabled, "恢复原先开启的启动配置")
        check(try Data(contentsOf: chunkURL) == chunk && Data(contentsOf: metadataURL) == metadataData && otherRows() == untouched, "恢复不复活空占位或历史缓存索引")
        for failingCommit in [false, true] {
            let before = startup()
            var failing = store; failing.failCommit = failingCommit; failing.failStartupUpdate = !failingCommit
            reject { _ = try failing.change(container: root.path, operation: .setEnabled(false)) }
            check(startup() == before && otherRows() == untouched, "失败时回滚数据库且保留空占位")
            check(try Data(contentsOf: chunkURL) == chunk && Data(contentsOf: metadataURL) == metadataData, "失败不修改已停用的辅助文件")
        }
        // 正值长度不一致与已清空索引分开处理，不能借兼容逻辑忽略损坏。
        var mismatch = metadata; mismatch["sizes"] = [TikTokGlassStore.chunkName: chunk.count + 1]
        try TikTokCodec.encodeChunk(mismatch).write(to: metadataURL)
        let warning = try store.inspect(container: root.path)
        check(warning.enabled && !warning.cacheReady && warning.cacheMode == .inconsistent, "缓存异常不误报启动开关关闭")
        let beforeMismatch = startup(), mismatchData = try Data(contentsOf: metadataURL)
        reject { _ = try store.change(container: root.path, operation: .setEnabled(false)) }
        check(try startup() == beforeMismatch && Data(contentsOf: metadataURL) == mismatchData, "未知长度差异停止写入")
        for invalid in ["0" as Any, true, -1, 0.5] {
            var bad = metadata; bad["sizes"] = [TikTokGlassStore.chunkName: invalid]
            try TikTokCodec.encodeChunk(bad).write(to: metadataURL)
            reject { _ = try store.inspect(container: root.path) }
            reject { _ = try store.change(container: root.path, operation: .setEnabled(false)) }
            check(startup() == beforeMismatch, "登记长度类型异常不改启动配置")
        }
        for mutation in 0..<3 {
            var unknown = metadata
            if mutation == 0 { unknown.removeValue(forKey: "status") }
            else if mutation == 1 { unknown["status"] = 1 }
            else { unknown["keys"] = ["groupData"] }
            try TikTokCodec.encodeChunk(unknown).write(to: metadataURL)
            check((try store.inspect(container: root.path)).cacheMode == .inconsistent, "未知零长度状态不视为停用")
            reject { _ = try store.change(container: root.path, operation: .setEnabled(false)) }
            check(startup() == beforeMismatch, "未知零长度组合停止写入")
        }
        try metadataData.write(to: metadataURL)
        setBlob(fixture, key: TikTokGlassStore.groupKey)
        check((try store.inspect(container: root.path)).cacheMode == .cleared, "有归档的零索引组合已在 SE2 确认")
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        setBlob(beforeMismatch)
        markPlaceholder()
        let activeChunk = try TikTokCodec.encodeChunk([group: [main: false], "server": "new-server-value"])
        var activeMeta = metadata; activeMeta["sizes"] = [TikTokGlassStore.chunkName: activeChunk.count, "other.chunk": 14]
        let activeData = try TikTokCodec.encodeChunk(activeMeta)
        var race = store; race.beforeWrite = { try activeData.write(to: metadataURL) }
        reject { _ = try race.change(container: root.path, operation: .setEnabled(false)) }
        check(try Data(contentsOf: metadataURL) == activeData && startup() == beforeMismatch, "并发重建索引不覆盖 TikTok 的新值")
        try activeChunk.write(to: chunkURL)
        let state = try store.inspect(container: root.path)
        check(state.enabled && !state.cacheReady && state.cacheMode == .indexed, "有效索引下启动开关与缓存对齐分别显示")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        check((try store.inspect(container: root.path)).cacheReady, "手动同步重新登记的缓存")
        let supplemented = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL), format: nil) as! [String: Any]
        check(supplemented["chunk"] as? Data == activeChunk && supplemented["startupBlob"] as? Data == enabledFixture && supplemented["auxiliaryManaged"] as? Bool == true, "首次管理有效缓存时捕获新基线，保留启动原始值")
        _ = try store.change(container: root.path, operation: .restore)
        let restored = try TikTokCodec.chunkObject(Data(contentsOf: chunkURL))
        check(restored["server"] as? String == "new-server-value" && (restored[group] as? [String: Any])?[main] as? Bool == false, "恢复保留缓存重新生成后的原始目标值和其他实验")
        check((try store.inspect(container: root.path)).enabled, "恢复后真实启动开关保持原有 true")
        try metadataData.write(to: metadataURL)
        let preservedChunk = try Data(contentsOf: chunkURL)
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        _ = try store.change(container: root.path, operation: .restore)
        check(try Data(contentsOf: chunkURL) == preservedChunk && Data(contentsOf: metadataURL) == metadataData && otherRows() == untouched, "有效索引旧基线不能覆盖当前再次清空的索引")
        print("TikTokClearedCacheTests: \(count) checks passed")
    }
}
