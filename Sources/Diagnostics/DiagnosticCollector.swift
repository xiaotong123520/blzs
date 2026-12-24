import Foundation
import SQLite3

/// 按模块白名单收集一个账号的配置，不依赖配置解析成功，也不调用任何修改接口。
struct DiagnosticCollector {
    let request: DiagnosticRequest
    let reader: DiagnosticFileReader
    private let preferredSubdirectories: [String]
    private(set) var entries: [DiagnosticEntry] = []
    private(set) var inventory: [[String: String]] = []
    private(set) var issues: [String] = []
    private var aliases: [String: String] = [:]
    private var byteCount = 0
    private let totalLimit = 32 * 1024 * 1024

    init(request: DiagnosticRequest, reader: DiagnosticFileReader, preferredSubdirectories: [String] = []) {
        self.request = request
        self.reader = reader
        self.preferredSubdirectories = preferredSubdirectories
    }
    mutating func collect() throws {
        try Task.checkCancellation()
        switch request.app {
        case .instagram, .facebook, .messenger: try collectMeta()
        case .qq:
            let names = listing("Documents/mmkv").filter { $0.hasSuffix("_mmkv.UnitedConfig.storage") }
            let accounts = names.map { String($0.dropLast("_mmkv.UnitedConfig.storage".count)) }.filter(numeric)
            if let account = choose(accounts) {
                capture("Documents/mmkv/\(account)_mmkv.UnitedConfig.storage")
                capture("Documents/mmkv/\(account)_mmkv.UnitedConfig.storage.crc")
                filteredPlist("Library/Preferences/com.tencent.mqq.plist", keys: ["lastRunningAppVersion", "BundleOfflineFilesWholeVersion", "QUITheme_lastestThemeId", "qq_liquid_glass_enabled_" + account])
            }
        case .bili, .biliInternational: capture("Library/Preferences/dd_core_data.plist")
        case .weChat:
            var paths = preferredSubdirectories.filter { relative in
                !relative.isEmpty && !relative.hasPrefix("/") && !relative.contains("\0") &&
                relative.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                    !$0.isEmpty && $0 != "." && $0 != ".."
                }
            }
            func add(_ path: String) {
                if !paths.contains(path) { paths.append(path) }
            }
            for name in listing("Library/WechatPrivate").prefix(64) { add("Library/WechatPrivate/\(name)/mmexpt") }
            add("Library/Caches/mmexpt")
            add("Documents/mmexpt")
            if !request.selectedAccount.isEmpty, request.selectedAccount.hasPrefix(reader.root.path + "/") {
                let relative = String(request.selectedAccount.dropFirst(reader.root.path.count + 1))
                if !paths.contains(relative) { paths.insert(relative, at: 0) }
            }
            let available = paths.filter { (try? reader.size($0 + "/exptappkey.cache")) != nil }
            if let path = available.first {
                aliases[path] = "account-1/mmexpt"
                capture(path + "/exptappkey.cache"); capture(path + "/exptappitem.cache")
            } else { issues.append("wechat_account_cache_not_found") }
        case .x:
            let directory = "Documents/com.twitter.TFSFeatureSwitches.config"
            let prefix = "app.featureswitches.4."
            let accounts = listing(directory).filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }.filter(numeric)
            if let account = choose(accounts) { capture(directory + "/" + prefix + account) }
            filteredPlist("Library/Preferences/com.atebits.Tweetie2.plist", keys: ["T1LiquidGlassRedesignPersistedGate", "LiquidGlassTabBarHighlightsEnabled"])
        case .jd:
            capture("Library/Caches/JDUCTheme/JDThemeAssistant_currentCustomThemeInfo.plist")
            capture("Library/Caches/JDMobileConfig/JDMobileConfigFile.plist")
            filteredPlist("Library/Preferences/com.360buy.jdmobile.plist", keys: ["JDTabBar_theme_nextNavType", "com.jd.kll.appVersion", "JDFireHistoryVersionKey", "JMAclientVersion_JMA", "reactlastappversion"])
        case .weibo:
            let base = "Library/Preferences"
            capture(base + "/WBAB2GlobalConfiguration.plist")
            let suffix = "_WBAB2Configuration.plist"
            let accounts = listing(base).filter { $0.hasSuffix(suffix) }.map { String($0.dropLast(suffix.count)) }.filter(numeric)
            if let account = choose(accounts) { capture(base + "/" + account + suffix) }
        case .taobao:
            let base = "Documents/orange_storage"
            let pattern = #"^orange_config_([0-9]+)_([0-9]+)_TBUIKitConfig\.json$"#
            let regex = try NSRegularExpression(pattern: pattern)
            let matches = listing(base).compactMap { name -> (String, String)? in
                guard let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) else { return nil }
                let text = name as NSString
                return (name, "orange_launch_configs_\(text.substring(with: match.range(at: 1)))_\(text.substring(with: match.range(at: 2))).json")
            }
            if let pair = matches.first { capture(base + "/" + pair.0); filteredTaobaoLaunch(base + "/" + pair.1) }
            else { issues.append("taobao_ui_configuration_not_found") }
        case .tikTok:
            capture("Documents/infra-filestorage/ab_chunk/regular/com.aweme.TTKLibraCommonManager.groupData.chunk")
            capture("Documents/infra-filestorage/ab_chunk/regular/__metadata")
            try collectTikTokRows()
        }
        try Task.checkCancellation()
    }

    private func numeric(_ text: String) -> Bool { !text.isEmpty && text.count <= 32 && text.utf8.allSatisfy { (48...57).contains($0) } }
    private mutating func choose(_ values: [String]) -> String? {
        let accounts = Array(Set(values)).sorted()
        guard let account = accounts.contains(request.selectedAccount) ? request.selectedAccount : accounts.first else {
            issues.append("account_configuration_not_found"); return nil
        }
        aliases[account] = "account-1"
        if accounts.count > 1 { issues.append("one_account_only_total_\(accounts.count)") }
        return account
    }
    private mutating func listing(_ path: String) -> [String] {
        do { return try reader.list(path) }
        catch { issues.append("\(label(path)): \(error.localizedDescription)"); return [] }
    }
    private func label(_ relative: String) -> String {
        var result = relative
        for (source, alias) in aliases.sorted(by: { $0.key.count > $1.key.count }) { result = result.replacingOccurrences(of: source, with: alias) }
        return DiagnosticRedactor.text(result)
    }
    private mutating func append(_ data: Data, name: String) throws {
        guard entries.count < 64, data.count <= 16 * 1024 * 1024, byteCount + data.count <= totalLimit else {
            throw DiagnosticFailure(code: "sample_budget_exceeded")
        }
        byteCount += data.count
        entries.append(DiagnosticEntry(name: "samples/" + name, data: data))
    }
    private mutating func capture(_ relative: String) {
        do {
            let size = try reader.size(relative)
            var record = ["path": label(relative), "bytes": String(size), "status": "metadata_only"]
            if request.includeSamples {
                let data = try reader.read(relative)
                try append(data, name: label(relative)); record["status"] = "included"
            }
            inventory.append(record)
        } catch { issues.append("\(label(relative)): \(error.localizedDescription)") }
    }
    private mutating func filteredPlist(_ relative: String, keys: [String]) {
        if !request.includeSamples { inventory.append(["path": label(relative), "status": "excluded_preferences_content"]); return }
        do {
            let data = try reader.read(relative)
            guard let object = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                throw DiagnosticFailure(code: "preferences_not_dictionary")
            }
            var selected: [String: Any] = [:]
            for key in keys { selected[label(key)] = object[key] }
            let output = try PropertyListSerialization.data(fromPropertyList: selected, format: .xml, options: 0)
            try append(output, name: label(relative) + ".filtered.plist")
            inventory.append(["path": label(relative), "status": "included_selected_keys_only"])
        } catch { issues.append("\(label(relative)): \(error.localizedDescription)") }
    }
    private mutating func filteredTaobaoLaunch(_ relative: String) {
        if !request.includeSamples { inventory.append(["path": label(relative), "status": "metadata_only"]); return }
        do {
            let object = try JSONSerialization.jsonObject(with: reader.read(relative))
            var matches: [[String: Any]] = [], budget = 10000
            func visit(_ value: Any, depth: Int) {
                guard depth <= 12, budget > 0 else { return }
                budget -= 1
                if let dictionary = value as? [String: Any] {
                    if dictionary["name"] as? String == "TBUIKitConfig" { matches.append(dictionary); return }
                    for child in dictionary.values { visit(child, depth: depth + 1) }
                } else if let array = value as? [Any] { for child in array { visit(child, depth: depth + 1) } }
            }
            visit(object, depth: 0)
            guard matches.count == 1 else { throw DiagnosticFailure(code: "taobao_launch_ui_section_not_unique") }
            let data = try JSONSerialization.data(withJSONObject: matches[0], options: [.prettyPrinted, .sortedKeys])
            try append(data, name: label(relative) + ".filtered.json")
            inventory.append(["path": label(relative), "status": "included_TBUIKitConfig_only"])
        } catch { issues.append("\(label(relative)): \(error.localizedDescription)") }
    }
    private mutating func collectMeta() throws {
        if request.app == .messenger {
            if (try? reader.size("mobileconfig/mc_overrides.json")) != nil { capture("mobileconfig/mc_overrides.json") }
            return
        }
        let rootName = reader.root.lastPathComponent
        let standardBase = request.app == .instagram ? "Documents/mobileconfig" : "mobileconfig"
        let directory: String
        var base = standardBase
        if rootName.hasSuffix(".data") || (try? reader.size("params_map.txt")) != nil || (try? reader.size("params_map_kMobileConfigAdminId.txt")) != nil {
            directory = ""
        } else {
            let rootNames = try reader.list("")
            if rootNames.contains(where: { $0.hasSuffix(".data") }) { base = "" }
            let accounts = listing(base).filter { $0.hasSuffix(".data") }.map { String($0.dropLast(5)) }.filter(numeric)
            guard let account = choose(accounts) else { return }
            directory = (base.isEmpty ? "" : base + "/") + account + ".data"
        }
        let path = directory.isEmpty ? "" : directory + "/"
        let names = listing(directory)
        // 不解析或要求已知映射，未知版本也保留原始映射和当前主表供适配。
        for name in names.filter({ $0.hasPrefix("params_map") && $0.hasSuffix(".txt") }).prefix(12) { capture(path + name) }
        capture(path + "latest.idx")
        do {
            let data = try reader.read(path + "latest.idx", limit: 128)
            guard let text = String(data: data, encoding: .utf8) else { throw DiagnosticFailure(code: "index_not_utf8") }
            let revision = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard numeric(revision) else { throw DiagnosticFailure(code: "invalid_table_index") }
            capture(path + revision + ".mctable")
        } catch { issues.append("current_table: \(error.localizedDescription)") }
        let overrides = request.app == .instagram ? path + "mc_overrides.json" : (base.isEmpty ? "" : base + "/") + "mc_overrides.json"
        if (try? reader.size(overrides)) != nil { capture(overrides) }
    }

    private mutating func collectTikTokRows() throws {
        let relative = "Library/AWEStorage/UnifyStorage.sqlite"
        inventory.append(["path": relative, "status": request.includeSamples ? "selected_rows_only" : "metadata_only"])
        guard request.includeSamples else { return }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("GlassDiagnosticSQLite-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            // 数据库与 WAL 只复制到本工具的临时目录，SQLite 不会打开或写入来源数据库及 SHM。
            let database = temporary.appendingPathComponent("snapshot.sqlite")
            try reader.read(relative).write(to: database)
            if (try? reader.size(relative + "-wal")) != nil { try reader.read(relative + "-wal").write(to: URL(fileURLWithPath: database.path + "-wal")) }
            var handle: OpaquePointer?
            guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
                sqlite3_close(handle); throw DiagnosticFailure(code: "sqlite_snapshot_open_failed")
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)
            let keys = ["com.aweme.TTKLibraCommonManager.groupData", "com.aweme.abtestManager.persistDataKey", "aweme.snssdk.com.v1.settings"]
            var records: [[String: Any]] = []
            for (index, key) in keys.enumerated() {
                try Task.checkCancellation()
                var statement: OpaquePointer?
                let sql = "SELECT TYPE,DATA FROM UNIFYTABLE WHERE DOMAIN='com.aweme.AWEStorage.foundation' AND KEY=? LIMIT 2"
                guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw DiagnosticFailure(code: "sqlite_schema_unavailable") }
                defer { sqlite3_finalize(statement) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                guard sqlite3_bind_text(statement, 1, key, -1, transient) == SQLITE_OK else { throw DiagnosticFailure(code: "sqlite_bind_failed") }
                guard sqlite3_step(statement) == SQLITE_ROW else { issues.append("sqlite_target_record_missing_\(index)"); continue }
                let count = Int(sqlite3_column_bytes(statement, 1))
                var record: [String: Any] = ["key": key, "type": sqlite3_column_int64(statement, 0), "bytes": count, "sqliteType": sqlite3_column_type(statement, 1)]
                if sqlite3_column_type(statement, 1) == SQLITE_BLOB, count <= 16 * 1024 * 1024, let bytes = sqlite3_column_blob(statement, 1) {
                    let name = "TikTok/record-\(index).bin"
                    try append(Data(bytes: bytes, count: count), name: name); record["file"] = "samples/" + name
                }
                guard sqlite3_step(statement) == SQLITE_DONE else { throw DiagnosticFailure(code: "sqlite_duplicate_target_record") }
                records.append(record)
            }
            let data = try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
            try append(data, name: "TikTok/records.json")
        } catch is CancellationError { throw CancellationError() }
        catch { issues.append("sqlite: \(error.localizedDescription)") }
    }
}
