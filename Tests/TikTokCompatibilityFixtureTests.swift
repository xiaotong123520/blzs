import Foundation
import CryptoKit

@main
struct TikTokCompatibilityFixtureTests {
    static func main() throws {
        let fs = FileManager.default
        let database = URL(fileURLWithPath: CommandLine.arguments[1])
        let cache = URL(fileURLWithPath: CommandLine.arguments[2])
        let temp = fs.temporaryDirectory.appendingPathComponent("TikTokActual-" + UUID().uuidString)
        let root = temp.appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: temp) }
        let dbURL = root.appendingPathComponent(TikTokGlassStore.dbPath)
        let cacheURL = root.appendingPathComponent(TikTokGlassStore.cachePath)
        try fs.createDirectory(at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fs.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let source = database.appendingPathComponent("UnifyStorage.sqlite" + suffix)
            if fs.fileExists(atPath: source.path) { try fs.copyItem(at: source, to: URL(fileURLWithPath: dbURL.path + suffix)) }
        }
        for name in [TikTokGlassStore.chunkName, "__metadata"] {
            try fs.copyItem(at: cache.appendingPathComponent(name), to: cacheURL.appendingPathComponent(name))
        }
        let chunkURL = cacheURL.appendingPathComponent(TikTokGlassStore.chunkName)
        let metadataURL = cacheURL.appendingPathComponent("__metadata")
        let originalData = try Data(contentsOf: chunkURL)
        let originalChunk = try TikTokCodec.chunkObject(originalData)
        let originalMetadata = try TikTokCodec.chunkObject(Data(contentsOf: metadataURL))
        var store = TikTokGlassStore(backupRoot: temp.appendingPathComponent("Backups"))
        store.fixtureRoot = root.path
        var checks = 0
        func check(_ value: Bool) { precondition(value, "真实缓存兼容性检查失败：\(checks + 1)"); checks += 1 }
        func fingerprint() -> SHA256.Digest {
            var database: OpaquePointer?
            precondition(sqlite3_open_v2(dbURL.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
            defer { sqlite3_close(database) }
            var statement: OpaquePointer?
            precondition(sqlite3_prepare_v2(database, "SELECT DOMAIN,KEY,TYPE,DATA FROM UNIFYTABLE ORDER BY DOMAIN,KEY", -1, &statement, nil) == SQLITE_OK)
            defer { sqlite3_finalize(statement) }
            var hash = SHA256()
            while sqlite3_step(statement) == SQLITE_ROW {
                let target = String(cString: sqlite3_column_text(statement, 0)) == "com.aweme.AWEStorage.foundation" && [TikTokGlassStore.groupKey, TikTokGlassStore.startupKey, TikTokGlassStore.settingsKey].contains(String(cString: sqlite3_column_text(statement, 1)))
                for index: Int32 in 0..<4 {
                    var type = sqlite3_column_type(statement, index).littleEndian
                    withUnsafeBytes(of: &type) { hash.update(data: Data($0)) }
                    let omitted = target && index == 3
                    var size = UInt64(omitted ? 0 : Int(sqlite3_column_bytes(statement, index))).littleEndian
                    withUnsafeBytes(of: &size) { hash.update(data: Data($0)) }
                    if !omitted, let bytes = sqlite3_column_blob(statement, index) { hash.update(data: Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, index)))) }
                }
            }
            return hash.finalize()
        }
        let untouched = fingerprint()
        let before = try store.inspect(container: root.path)
        check(["bplist", "ttzip-zstd"].contains(before.encoding))
        if CommandLine.arguments.contains("--expect-placeholder-enabled") { check(before.enabled && before.usesStartupSnapshotOnly) }
        if CommandLine.arguments.contains("--expect-cleared-enabled") { check(before.enabled && before.cacheMode == .cleared) }
        check(try Data(contentsOf: chunkURL) == originalData)
        check(fingerprint() == untouched)
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        let on = try store.inspect(container: root.path)
        check(on.enabled && on.cacheReady && on.encoding == before.encoding)
        check(fingerprint() == untouched)
        let group = "ttk_tabbar_liquid_glass_config"
        var expected = originalChunk
        var flags = originalChunk[group] as? [String: Any] ?? [:]
        flags["ttk_tabbar_liquid_glass_enabled"] = true
        flags["ttk_tabbar_non_fullscreen_liquid_glass_enabled"] = true
        if before.cacheMode == .indexed { expected[group] = flags }
        let changed = try TikTokCodec.chunkObject(Data(contentsOf: chunkURL))
        check(NSDictionary(dictionary: changed).isEqual(to: expected))
        func verifyMetadata() throws {
            var expected = originalMetadata
            var sizes = expected["sizes"] as! [String: Any]
            if before.cacheMode == .indexed { sizes[TikTokGlassStore.chunkName] = try Data(contentsOf: chunkURL).count }
            expected["sizes"] = sizes
            let actual = try TikTokCodec.chunkObject(Data(contentsOf: metadataURL))
            check(NSDictionary(dictionary: actual).isEqual(to: expected))
        }
        try verifyMetadata()
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        check(!(try store.inspect(container: root.path)).enabled)
        check(fingerprint() == untouched)
        if before.cacheMode == .cleared {
            check(try Data(contentsOf: chunkURL) == originalData)
            check(try NSDictionary(dictionary: TikTokCodec.chunkObject(Data(contentsOf: metadataURL))).isEqual(to: originalMetadata))
        }
        _ = try store.change(container: root.path, operation: .restore)
        check(try NSDictionary(dictionary: TikTokCodec.chunkObject(Data(contentsOf: chunkURL))).isEqual(to: originalChunk))
        try verifyMetadata()
        let restored = try store.inspect(container: root.path)
        check(restored.main == before.main && restored.nonFullscreen == before.nonFullscreen && restored.cacheReady == before.cacheReady)
        check(fingerprint() == untouched)
        print("TikTokCompatibilityFixtureTests [real database + real chunk/metadata]: \(checks) checks passed")
    }
}
