import Foundation
import SQLite3

@main
struct DiagnosticExportTests {
    static var checks = 0
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message); checks += 1
    }
    static func expectFailure(_ action: () throws -> Void) {
        do { try action(); preconditionFailure("预期操作失败") } catch { checks += 1 }
    }
    static func main() async throws {
        let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let sources = base.appendingPathComponent("sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        func put(_ relative: String, _ data: Data) throws {
            let file = sources.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        func text(_ relative: String, _ value: String) throws { try put(relative, Data(value.utf8)) }
        func plist(_ relative: String, _ object: [String: Any]) throws {
            try put(relative, PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0))
        }
        let account = "123456789"
        let ig = "Documents/mobileconfig/\(account).data"
        try text(ig + "/params_map.txt", "v2,unknown-new-schema,9000\nnew mapping\n")
        try text(ig + "/params_map_kMobileConfigAdminId.txt", "admin mapping")
        try text(ig + "/latest.idx", "37\n")
        try put(ig + "/37.mctable", Data([0x01, 0x02, 0x03, 0x04]))
        try text(ig + "/mc_overrides.json", "{\"sample\":true}")
        try text(ig + "/38.mctable", "old table must not be exported")
        try text(ig + "/cookies.txt", "DO_NOT_EXPORT_COOKIE")
        let fb = "mobileconfig/\(account).data"
        try text(fb + "/params_map_kMobileConfigAdminId.txt", "unknown FB mapping")
        try text(fb + "/latest.idx", "3")
        try text(fb + "/3.mctable", "FB table")
        try text("mobileconfig/mc_overrides.json", "{}")
        try text("Documents/mmkv/\(account)_mmkv.UnitedConfig.storage", "opaque QQ configuration")
        try text("Documents/mmkv/\(account)_mmkv.UnitedConfig.storage.crc", "CRC")
        try plist("Library/Preferences/com.tencent.mqq.plist", ["lastRunningAppVersion": "9.3.90", "qq_liquid_glass_enabled_" + account: true, "sessionid": "DO_NOT_EXPORT_PREF_SECRET"])
        try plist("Library/Preferences/dd_core_data.plist", ["format": "new-bili-format"])
        try text("Library/WechatPrivate/account-cache/mmexpt/exptappkey.cache", "WeChat key")
        try text("Library/WechatPrivate/account-cache/mmexpt/exptappitem.cache", "WeChat item")
        try text("Documents/com.twitter.TFSFeatureSwitches.config/app.featureswitches.4." + account, "opaque X settings")
        try plist("Library/Preferences/com.atebits.Tweetie2.plist", ["T1LiquidGlassRedesignPersistedGate": true, "currentAccountID": account, "sessionid": "DO_NOT_EXPORT_PREF_SECRET"])
        try plist("Library/Caches/JDUCTheme/JDThemeAssistant_currentCustomThemeInfo.plist", ["result": ["navType": 1]])
        try plist("Library/Caches/JDMobileConfig/JDMobileConfigFile.plist", ["GlassEffectAdapter": ["Switch": ["enable": "1"]]])
        try plist("Library/Preferences/com.360buy.jdmobile.plist", ["com.jd.kll.appVersion": "16.2.0", "token": "DO_NOT_EXPORT_PREF_SECRET"])
        try plist("Library/Preferences/WBAB2GlobalConfiguration.plist", ["flags": true])
        try plist("Library/Preferences/\(account)_WBAB2Configuration.plist", ["flags": true])
        try text("Documents/orange_storage/orange_config_100_0_TBUIKitConfig.json", "{\"name\":\"TBUIKitConfig\",\"content\":{\"flag\":true}}")
        try text("Documents/orange_storage/orange_launch_configs_100_0.json", "{\"list\":[{\"name\":\"TBUIKitConfig\",\"content\":{\"flag\":true}},{\"name\":\"SensitiveSection\",\"token\":\"DO_NOT_EXPORT_LAUNCH_SECRET\"}]}")
        try text("Documents/infra-filestorage/ab_chunk/regular/com.aweme.TTKLibraCommonManager.groupData.chunk", "opaque chunk")
        try text("Documents/infra-filestorage/ab_chunk/regular/__metadata", "metadata")
        try text("Documents/chat.sqlite", "DO_NOT_EXPORT_CHAT")
        try text("Documents/passwords.txt", "DO_NOT_EXPORT_PASSWORD")
        try FileManager.default.createDirectory(at: sources.appendingPathComponent("Library/AWEStorage"), withIntermediateDirectories: true)
        let database = sources.appendingPathComponent("Library/AWEStorage/UnifyStorage.sqlite")
        var db: OpaquePointer?
        check(sqlite3_open(database.path, &db) == SQLITE_OK, "创建测试数据库失败")
        defer { if db != nil { sqlite3_close(db) } }
        func sql(_ text: String) {
            check(sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK, text)
        }
        sql("PRAGMA journal_mode=WAL")
        sql("CREATE TABLE UNIFYTABLE (DOMAIN TEXT, KEY TEXT, TYPE INTEGER, DATA BLOB)")
        sql("INSERT INTO UNIFYTABLE VALUES ('com.aweme.AWEStorage.foundation','com.aweme.TTKLibraCommonManager.groupData',0,NULL)")
        sql("INSERT INTO UNIFYTABLE VALUES ('com.aweme.AWEStorage.foundation','com.aweme.abtestManager.persistDataKey',1,X'313233')")
        sql("INSERT INTO UNIFYTABLE VALUES ('other','cookies',1,X'444F5F4E4F545F4558504F52545F44425F534543524554')")
        let context = DiagnosticContext(systemVersion: "iOS test", deviceModel: "iPhone-test", appVersion: "2.0.0", appBuild: "33", targetVersion: "999.0", targetBuild: "123", accessLog: "container 12345678-ABCD-1234-ABCD-123456789ABC user person@example.com\ncookie=DO_NOT_EXPORT_LOG_SECRET\n")
        let before = try snapshot(sources)
        for app in DiagnosticApp.allCases {
            var request = DiagnosticRequest(app: app, selectedAccount: account, operationLog: "account \(account)\npassword: DO_NOT_EXPORT_LOG_SECRET")
            request.includeSamples = true
            let output = try DiagnosticExporter.export(request, context: context, sampleDirectory: sources, outputDirectory: base.appendingPathComponent("archives"))
            check(output.sampleCount > 0, "模块没有收集样本：\(app)")
            let entries = try unzip(output.url)
            let report = try JSONSerialization.jsonObject(with: entries["report.json"]!) as! [String: Any]
            check((report["target"] as! [String: String])["version"] == "999.0", "版本未记录")
            check(entries.keys.allSatisfy { !$0.contains(account) }, "归档名称泄漏账号")
            check(!entries.keys.contains(where: { $0.contains("chat.sqlite") || $0.contains("cookies.txt") || $0.contains("passwords.txt") || $0.hasSuffix("UnifyStorage.sqlite") }), "不应导出完整数据库或登录文件")
            for entry in entries.values {
                let readable = String(decoding: entry, as: UTF8.self)
                for marker in ["DO_NOT_EXPORT_PREF_SECRET", "DO_NOT_EXPORT_CHAT", "DO_NOT_EXPORT_PASSWORD", "DO_NOT_EXPORT_LOG_SECRET", "DO_NOT_EXPORT_LAUNCH_SECRET", "DO_NOT_EXPORT_DB_SECRET"] {
                    check(!readable.contains(marker), "敏感数据泄漏：\(marker)")
                }
            }
            if app == .instagram {
                check(entries["samples/Documents/mobileconfig/account-1.data/37.mctable"] == Data([1,2,3,4]), "未知 Instagram 映射未保留主表")
                check(!entries.keys.contains(where: { $0.contains("38.mctable") }), "导出了非当前主表")
            }
        }
        let after = try snapshot(sources)
        check(after == before, "来源配置或数据库被修改")
        let direct = try DiagnosticExporter.export(DiagnosticRequest(app: .instagram, includeSamples: true), context: context, sampleDirectory: sources.appendingPathComponent(ig), outputDirectory: base.appendingPathComponent("direct"))
        check(direct.sampleCount >= 4, "直接选择账号目录失败")
        let directReport = try JSONSerialization.jsonObject(with: try unzip(direct.url)["report.json"]!) as! [String: Any]
        check((directReport["privacy"] as! [String: Any])["sampleSource"] as? String == "user_selected_exported_copy", "文件副本来源未记录")
        let partial = try DiagnosticExporter.export(DiagnosticRequest(app: .instagram, includeSamples: true), context: context, sampleDirectory: base.appendingPathComponent("missing"), outputDirectory: base.appendingPathComponent("partial"))
        check(partial.issueCount > 0 && partial.sampleCount == 0, "缺失样本时未生成部分报告")
        let minimal = try DiagnosticExporter.export(DiagnosticRequest(app: .instagram), context: context, sampleDirectory: sources, outputDirectory: base.appendingPathComponent("minimal"))
        let minimalEntries = try unzip(minimal.url)
        check(minimalEntries.count == 4, "默认导出包含配置样本")
        let minimalReport = try JSONSerialization.jsonObject(with: minimalEntries["report.json"]!) as! [String: Any]
        check((minimalReport["privacy"] as! [String: Any])["sampleSource"] as? String == "none", "默认报告不应声称包含样本")

        var liveLeaseReleased = false
        let live = try DiagnosticExporter.export(DiagnosticRequest(app: .weChat, includeSamples: true), context: context,
                                                 outputDirectory: base.appendingPathComponent("live"), liveSampleProvider: {
            DiagnosticSampleLease(directory: sources, releaseAccess: { liveLeaseReleased = true })
        })
        let liveEntries = try unzip(live.url)
        let liveReport = try JSONSerialization.jsonObject(with: liveEntries["report.json"]!) as! [String: Any]
        check(live.sampleCount == 2 && (liveReport["privacy"] as! [String: Any])["sampleSource"] as? String == "live_target_container", "直接读取来源未收集样本或未记录")
        check(liveLeaseReleased, "直接读取令牌未在导出结束后释放")
        let unavailable = try DiagnosticExporter.export(DiagnosticRequest(app: .weChat, includeSamples: true), context: context,
                                                         outputDirectory: base.appendingPathComponent("live-unavailable"), liveSampleProvider: {
            throw DiagnosticFailure(code: "live_target_container_unavailable")
        })
        let unavailableEntries = try unzip(unavailable.url)
        let unavailableReport = try JSONSerialization.jsonObject(with: unavailableEntries["report.json"]!) as! [String: Any]
        check(unavailable.sampleCount == 0 && unavailable.issueCount == 1, "直接读取失败时未生成部分报告")
        check((unavailableReport["issues"] as? [String])?.first?.contains("live_target_container_unavailable") == true, "直接读取失败提示未写入报告")
        check(unavailableEntries["logs/operation.txt"] != nil && unavailableEntries["logs/access.txt"] != nil, "直接读取失败时丢失基础日志")

        let liveWeChatRoot = base.appendingPathComponent("live-wechat")
        let deepRelative = "Library/CustomWechat/deep/account-cache/mmexpt"
        let deepDirectory = liveWeChatRoot.appendingPathComponent(deepRelative)
        try FileManager.default.createDirectory(at: deepDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: liveWeChatRoot.appendingPathComponent("Library/WechatPrivate"), withIntermediateDirectories: true)
        try Data("LIVE_WECHAT_KEY".utf8).write(to: deepDirectory.appendingPathComponent("exptappkey.cache"))
        try Data("LIVE_WECHAT_ITEM".utf8).write(to: deepDirectory.appendingPathComponent("exptappitem.cache"))
        let hinted = try DiagnosticExporter.export(DiagnosticRequest(app: .weChat, includeSamples: true), context: context,
                                                    outputDirectory: base.appendingPathComponent("live-hinted"), liveSampleProvider: {
            DiagnosticSampleLease(directory: liveWeChatRoot, preferredSubdirectories: ["../outside", deepRelative], releaseAccess: {})
        })
        let hintedEntries = try unzip(hinted.url)
        check(hintedEntries["samples/account-1/mmexpt/exptappkey.cache"] == Data("LIVE_WECHAT_KEY".utf8), "直接读取未使用微信深层缓存位置")
        check(hinted.issueCount == 0 && hinted.sampleCount == 2, "微信直接读取混入无效路径或遗漏样本")

        let reader = try DiagnosticFileReader(root: sources)
        try FileManager.default.createSymbolicLink(at: sources.appendingPathComponent("linked"), withDestinationURL: base)
        expectFailure { _ = try reader.read("../outside") }
        expectFailure { _ = try reader.read("linked/outside") }
        expectFailure { _ = try reader.read("/etc/passwd") }
        expectFailure { _ = try reader.read("Documents/passwords.txt", limit: 1) }
        expectFailure { try DiagnosticZIP.write([DiagnosticEntry(name: "../escape", data: Data())], to: base.appendingPathComponent("bad.zip")) }
        expectFailure { try DiagnosticZIP.write([DiagnosticEntry(name: "a", data: Data()), DiagnosticEntry(name: "a", data: Data())], to: base.appendingPathComponent("bad.zip")) }
        let unicode = base.appendingPathComponent("unicode.zip")
        try DiagnosticZIP.write([DiagnosticEntry(name: "说明.txt", data: Data("完整诊断".utf8)), DiagnosticEntry(name: "empty.txt", data: Data())], to: unicode)
        let unicodeEntries = try unzip(unicode)
        check(unicodeEntries["说明.txt"] == Data("完整诊断".utf8), "ZIP UTF-8 不兼容")
        let redacted = DiagnosticRedactor.text("user 123456789 person@example.com\nAuthorization: Bearer SECRET\n/Users/someone/a /WechatPrivate/abc123/mmexpt")
        check(!redacted.contains("123456789") && !redacted.contains("person@example.com") && !redacted.contains("SECRET") && !redacted.contains("someone") && !redacted.contains("abc123"), "脱敏失败")
        let extraRedacted = DiagnosticRedactor.text([
            "token=EXTRA_TOKEN_VALUE",
            "accessToken=EXTRA_CAMEL_TOKEN",
            "api_key: EXTRA_API_KEY_VALUE",
            "pass_ticket=EXTRA_PASS_TICKET",
            "skey=EXTRA_SKEY_VALUE",
            "pwd=EXTRA_PWD_VALUE",
            "X-Authorization: Bearer EXTRA_BEARER_VALUE",
            "C:\\Users\\alice\\AppData\\Glass",
            "harmless version 2.0.0 count=42"
        ].joined(separator: "\n"))
        for marker in ["EXTRA_TOKEN_VALUE", "EXTRA_CAMEL_TOKEN", "EXTRA_API_KEY_VALUE", "EXTRA_PASS_TICKET", "EXTRA_SKEY_VALUE", "EXTRA_PWD_VALUE", "EXTRA_BEARER_VALUE", "alice"] {
            check(!extraRedacted.contains(marker), "扩展脱敏失败：\(marker)")
        }
        check(extraRedacted.contains("harmless version 2.0.0 count=42"), "脱敏误伤普通诊断信息")

        let limited = base.appendingPathComponent("limit-fixture")
        try FileManager.default.createDirectory(at: limited, withIntermediateDirectories: true)
        let exact = Data(repeating: 0x5A, count: 1024)
        try exact.write(to: limited.appendingPathComponent("exact.bin"))
        let limitedReader = try DiagnosticFileReader(root: limited)
        let exactRead = try limitedReader.read("exact.bin", limit: 1024)
        check(exactRead == exact, "单文件上限边界被误拒绝")
        try Data(count: 1025).write(to: limited.appendingPathComponent("over.bin"))
        expectFailure { _ = try limitedReader.read("over.bin", limit: 1024) }
        let oversizeArchive = base.appendingPathComponent("oversize.zip")
        expectFailure {
            try DiagnosticZIP.write([DiagnosticEntry(name: "oversize.bin", data: Data(count: 32 * 1024 * 1024 + 1))], to: oversizeArchive)
        }
        check(!FileManager.default.fileExists(atPath: oversizeArchive.path), "超限归档残留文件")

        check(DiagnosticExportProblem.classify(CancellationError()) == .cancelled, "取消错误分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.userCancelled.rawValue)) == .cancelled, "文件选择器取消失败")
        check(DiagnosticExportProblem.classify(DiagnosticFailure(code: "archive_size_limit")) == .sizeLimit, "归档大小错误分类失败")
        check(DiagnosticExportProblem.classify(DiagnosticFailure(code: "root_unavailable_13")) == .access, "访问错误分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileWriteOutOfSpace.rawValue)) == .storage, "空间不足分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))) == .storage, "POSIX 空间不足分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))) == .access, "POSIX 权限错误分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: "fixture", code: 1)) == .failed, "未知错误分类失败")
        check(DiagnosticExportProblem.classify(NSError(domain: "fixture", code: 2), fallback: .access) == .access, "文件选择器兜底分类失败")
        let keys = [DiagnosticExportProblem.cancelled, .access, .sizeLimit, .storage, .failed].map(\.messageKey)
        check(Set(keys).count == 5 && keys.allSatisfy { !$0.isEmpty }, "错误提示文案键不完整")

        let cancelRoot = base.appendingPathComponent("cancelled-export")
        let (exportGate, exportContinuation) = AsyncStream<Void>.makeStream()
        let cancelledExport = Task { () throws -> DiagnosticExport in
            var gate = exportGate.makeAsyncIterator()
            _ = await gate.next()
            return try DiagnosticExporter.export(DiagnosticRequest(app: .qq, operationLog: "large enough to cancel"), context: context, outputDirectory: cancelRoot)
        }
        cancelledExport.cancel()
        exportContinuation.finish()
        do {
            _ = try await cancelledExport.value
            preconditionFailure("取消后仍完成了导出")
        } catch is CancellationError { checks += 1 } catch { preconditionFailure("取消返回了错误类型：\(error)") }
        check(((try? FileManager.default.contentsOfDirectory(at: cancelRoot, includingPropertiesForKeys: nil)) ?? []).isEmpty, "取消后残留诊断包")

        let cancelledZIP = base.appendingPathComponent("cancelled.zip")
        let (zipGate, zipContinuation) = AsyncStream<Void>.makeStream()
        let cancelledZIPTask = Task { () throws -> Void in
            var gate = zipGate.makeAsyncIterator()
            _ = await gate.next()
            try DiagnosticZIP.write([DiagnosticEntry(name: "kept.txt", data: Data("完整诊断".utf8))], to: cancelledZIP)
        }
        cancelledZIPTask.cancel()
        zipContinuation.finish()
        do {
            try await cancelledZIPTask.value
            preconditionFailure("取消后仍写入了 ZIP")
        } catch is CancellationError { checks += 1 } catch { preconditionFailure("取消 ZIP 返回了错误类型：\(error)") }
        check(!FileManager.default.fileExists(atPath: cancelledZIP.path), "取消 ZIP 后残留文件")

        let (readGate, readContinuation) = AsyncStream<Void>.makeStream()
        let cancelledRead = Task { () throws -> Data in
            var gate = readGate.makeAsyncIterator()
            _ = await gate.next()
            return try reader.read("Documents/passwords.txt")
        }
        cancelledRead.cancel()
        readContinuation.finish()
        do {
            _ = try await cancelledRead.value
            preconditionFailure("取消后仍完成了文件读取")
        } catch is CancellationError { checks += 1 } catch { preconditionFailure("取消读取返回了错误类型：\(error)") }
        print("DiagnosticExportTests: \(checks) checks passed across \(DiagnosticApp.allCases.count) app modules")
    }
    static func snapshot(_ root: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let iterator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let url as URL in iterator {
            if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                result[String(url.path.dropFirst(root.path.count + 1))] = try Data(contentsOf: url)
            }
        }
        return result
    }
    static func unzip(_ archive: URL) throws -> [String: Data] {
        // 使用系统 Python 的 ZIP 读取器独立校验目录、CRC 和 UTF-8 文件名。
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-c", "import sys,zipfile,json,base64; z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None; print(json.dumps({n:base64.b64encode(z.read(n)).decode() for n in z.namelist()}))", archive.path]
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        check(process.terminationStatus == 0, "标准 ZIP 解码失败")
        let values = try JSONSerialization.jsonObject(with: data) as! [String: String]
        return values.mapValues { Data(base64Encoded: $0)! }
    }
}
