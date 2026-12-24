import Foundation
import SwiftUI

// 热更新：App 列表 / 实验候选键 / 公告文案从 GitHub 远程 JSON 拉取，不用重装。
// 原生代码（新模块/新机制）仍需新包，界面已说明。
struct RemoteConfig: Codable {
    var version: Int
    var announcement: String?
    var experimentKeys: [String]?
    var extraApps: [RemoteApp]?
    /// 按 Bundle ID 的远程方案：未实现液态的 App（如网易云）靠改 config 热更新，
    /// 不用发新包。status: experimental=实验未保证 / verified=已验证；group: verified/experiment
    var appSchemes: [String: AppScheme]?
    struct RemoteApp: Codable { var name: String; var bundleID: String }
    struct AppScheme: Codable {
        var name: String?
        var status: String?
        var group: String?
        var category: String?
        var note: String?
        var keys: [String]?
    }
}

final class HotUpdateStore: ObservableObject {
    static let shared = HotUpdateStore()
    @Published var config: RemoteConfig?
    @Published var status: String = "未检查"
    private let url = URL(string: "https://raw.githubusercontent.com/xiaotong123520/blzs/main/config.json")!
    private var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("remote-config.json")
    }
    init() {
        if let data = try? Data(contentsOf: cacheURL),
           let cfg = try? JSONDecoder().decode(RemoteConfig.self, from: data) { config = cfg }
    }
    @MainActor func refresh() async {
        status = "检查中…"
        do {
            var req = URLRequest(url: url); req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: req)
            let cfg = try JSONDecoder().decode(RemoteConfig.self, from: data)
            config = cfg
            try? data.write(to: cacheURL)
            status = "已更新到远程配置 v\(cfg.version)"
        } catch { status = "热更新失败：\(error.localizedDescription)" }
    }
    func scheme(for bundleID: String?) -> RemoteConfig.AppScheme? {
        guard let bundleID else { return nil }
        return config?.appSchemes?[bundleID]
    }
    /// 远程方案键 + 全局实验键（冲突键过滤在 ProbeStore 做）
    func remoteKeys(for bundleID: String) -> [String] {
        (config?.experimentKeys ?? []) + (scheme(for: bundleID)?.keys ?? [])
    }
    var extraProbeApps: [ProbeApp] {
        (config?.extraApps ?? []).filter { extra in
            !ProbeCatalog.verifiedApps.contains { $0.bundleID == extra.bundleID }
                && !ProbeCatalog.apps.contains { $0.bundleID == extra.bundleID }
        }.map {
            ProbeApp(name: $0.name, bundleID: $0.bundleID, bundleIDSource: .publicList,
                     priority: .normal, scanHint: "远程热更新新增")
        }
    }
}

struct HotUpdateSection: View {
    @ObservedObject var store = HotUpdateStore.shared
    var body: some View {
        Section(GL("热更新")) {
            if let a = store.config?.announcement { Text(a).font(.footnote) }
            LabeledContent(GL("远程配置"), value: store.status)
            Button(GL("立即检查热更新")) { Task { await store.refresh() } }
            Text(GL("App 列表、实验候选键、公告文案可热更新，不用重装；原生代码（新模块）仍需新包。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task { await store.refresh() }
    }
}
