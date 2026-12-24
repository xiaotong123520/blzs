import Foundation
import Darwin

struct DiagnosticContext: Sendable {
    var systemVersion: String
    var deviceModel: String
    var appVersion: String
    var appBuild: String
    var targetVersion: String
    var targetBuild: String
    var accessLog: String

    static func current(targetVersion: String, targetBuild: String, accessLog: String) -> Self {
        var info = utsname()
        uname(&info)
        let machineSize = MemoryLayout.size(ofValue: info.machine)
        let model = withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: machineSize) { String(cString: $0) }
        }
        return Self(systemVersion: ProcessInfo.processInfo.operatingSystemVersionString, deviceModel: model,
                    appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
                    appBuild: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
                    targetVersion: targetVersion, targetBuild: targetBuild, accessLog: accessLog)
    }
}

/// 只读取本工具日志，以及用户选择直接读取的目标白名单配置或经系统文件选择器导入的副本。
/// 直接读取复用现有跨应用访问层，仅使用只读文件接口，不调用任何目标配置写入接口。
enum DiagnosticExporter {
    static func export(_ request: DiagnosticRequest, context: DiagnosticContext, sampleDirectory: URL? = nil,
                       outputDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("GlassDiagnostics"),
                       liveSampleProvider: (() throws -> DiagnosticSampleLease)? = nil) throws -> DiagnosticExport {
        try Task.checkCancellation()
        var samples: [DiagnosticEntry] = [], inventory: [[String: String]] = [], issues: [String] = []
        var sampleOrigin = DiagnosticSampleOrigin.none
        if request.includeSamples {
            do {
                let lease: DiagnosticSampleLease?
                let directory: URL?
                var preferredSubdirectories: [String] = []
                if let liveSampleProvider {
                    let supplied = try liveSampleProvider()
                    lease = supplied
                    directory = supplied.directory
                    preferredSubdirectories = supplied.preferredSubdirectories
                    sampleOrigin = supplied.source
                } else if let sampleDirectory {
                    lease = nil
                    directory = sampleDirectory
                    sampleOrigin = .exportedCopy
                } else {
                    lease = nil
                    directory = nil
                }
                if let directory {
                    try withExtendedLifetime(lease) {
                        try Task.checkCancellation()
                        let reader = try DiagnosticFileReader(root: directory)
                        var collector = DiagnosticCollector(request: request, reader: reader,
                                                            preferredSubdirectories: preferredSubdirectories)
                        try collector.collect()
                        samples = collector.entries; inventory = collector.inventory; issues = collector.issues
                    }
                }
            } catch is CancellationError { throw CancellationError() }
            catch { issues.append("sample_import: " + error.localizedDescription) }
        }
        var safeRequestLog = request.operationLog
        if !request.selectedAccount.isEmpty { safeRequestLog = safeRequestLog.replacingOccurrences(of: request.selectedAccount, with: "<selected-account>") }
        let report: [String: Any] = [
            "formatVersion": 1,
            "generatedAtUTC": ISO8601DateFormatter().string(from: .now),
            "assistant": ["version": context.appVersion, "build": context.appBuild, "language": GlassLocalization.languageCode],
            "device": ["model": context.deviceModel, "system": context.systemVersion],
            "target": ["app": request.app.title, "bundleID": request.app.bundleID,
                       "version": DiagnosticRedactor.text(context.targetVersion), "build": DiagnosticRedactor.text(context.targetBuild)],
            "privacy": ["logsRedacted": true, "configurationSamplesRequested": request.includeSamples,
                        "configurationSamplesIncluded": samples.count, "sampleSource": sampleOrigin.rawValue,
                        "rawSamplesMayContainPersonalData": !samples.isEmpty, "automaticUpload": false,
                        "sourceConfigurationModified": false],
            "inventory": inventory,
            "issues": issues.map(DiagnosticRedactor.text)
        ]
        let reportData = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let summary = """
        Glass Assistant diagnostics
        Target: \(request.app.title)
        Assistant: \(context.appVersion) (\(context.appBuild))
        Configuration samples: \(samples.count)
        Collection issues: \(issues.count)

        This archive contains a redacted report and logs. Optional configuration samples are read
        read-only either directly from the target app's allowlisted configuration through the
        assistant's existing cross-app access path, or from an exported copy explicitly selected
        through the system file picker. Logs are redacted on a best-effort basis. Raw configuration
        samples are NOT anonymized and may contain account or installation information. Review the
        archive before sharing it privately with the maintainer.
        Do not publish it as a GitHub issue attachment or a public post without reviewing it first.

        No passwords, Keychain data, chat databases, media directories, or complete app containers are
        intentionally collected. Only the allowlisted configuration files are included. Source files
        are opened read-only. No configuration is changed and nothing is uploaded automatically.

        See report.json for missing files and collection errors. A partial archive is still useful.
        """
        var entries = [
            DiagnosticEntry(name: "README.txt", data: Data(summary.utf8)),
            DiagnosticEntry(name: "report.json", data: reportData),
            DiagnosticEntry(name: "logs/operation.txt", data: Data(DiagnosticRedactor.text(safeRequestLog).utf8)),
            DiagnosticEntry(name: "logs/access.txt", data: Data(DiagnosticRedactor.text(context.accessLog).utf8))
        ]
        entries += samples
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        // 分享文件保留到下次导出，避免分享扩展仍在读取时删除。只清理过期诊断包。
        for url in (try? FileManager.default.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            guard url.lastPathComponent.hasPrefix("GlassAssistant-Diagnostics-"), url.pathExtension == "zip",
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified < Date().addingTimeInterval(-86400) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
        let url = outputDirectory.appendingPathComponent("GlassAssistant-Diagnostics-\(request.app.rawValue)-\(UUID().uuidString).zip")
        do { try DiagnosticZIP.write(entries, to: url) }
        catch { try? FileManager.default.removeItem(at: url); throw error }
        return DiagnosticExport(url: url, sampleCount: samples.count, issueCount: issues.count)
    }
}
