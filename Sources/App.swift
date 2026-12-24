import SwiftUI

@main
struct GlassAssistantApp: App {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @StateObject private var registry = AppRegistry()
    @AppStorage("startupNoticeAcknowledged") private var startupNoticeAcknowledged = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                AppHubView(registry: registry)
                    .allowsHitTesting(startupNoticeAcknowledged)
                    .accessibilityHidden(!startupNoticeAcknowledged)

                if !startupNoticeAcknowledged {
                    StartupNoticeView {
                        startupNoticeAcknowledged = true
                    }
                }
            }
            .environment(\.locale, languageSettings.locale)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                languageSettings.synchronize()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                languageSettings.synchronize()
            }
            .tint(GlassStyle.qqBlue)
            .task {
                // 仅开发者显式传入启动参数时生成只读诊断，正常启动不执行。
                if ProcessInfo.processInfo.arguments.contains("--instagram-diagnose") {
                    await GlassWorker.shared.run {
                        var result: [String: Any] = ["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? ""]
                        do {
                            let store = InstagramGlassStore()
                            let root = try store.discover()
                            let snapshot = try store.inspect(container: root)
                            result["ok"] = true
                            result["container"] = root
                            result["accounts"] = snapshot.accounts.map { account -> [String: Any] in
                                ["readable": account.readable, "table": account.table,
                                 "value": account.value ?? -1, "error": account.error]
                            }
                        } catch {
                            result["ok"] = false
                            result["error"] = error.localizedDescription
                        }
                        result["diagnostic"] = GlassSandboxDiagnosticText()
                        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                            .appendingPathComponent("Diagnostics/Instagram.json")
                        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
                            try? data.write(to: url, options: .atomic)
                        }
                    }
                }
            }
        }
    }
}
