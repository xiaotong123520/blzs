import Foundation
import SwiftUI

// 热更新：全部配置化。分组/抽屉/文案/顺序/显隐/App 列表/实验键/方案/公告
// 都从 GitHub 远程 config.json 拉取，改仓库文件即可生效，不用重装。
// 只有全新原生机制（新模块代码）才需新包，界面已说明。
struct RemoteConfig: Codable {
    var version: Int
    var announcement: String?
    var experimentKeys: [String]?
    var extraApps: [RemoteApp]?
    /// 按 Bundle ID 的远程方案：未实现液态的 App（如网易云）靠改 config 热更新，
    /// 不用发新包。status: experimental=实验未保证 / verified=已验证；group: verified/experiment
    var appSchemes: [String: AppScheme]?
    var ui: UIConfig?
    var author: AuthorConfig?
    var features: FeaturesConfig?
    var experiment: ExperimentConfig?
    /// 图标热更新：Bundle ID -> 图标 URL，改 config 即可换详情页/首页图标，不用新包
    var iconURLs: [String: String]?
    struct RemoteApp: Codable { var name: String; var bundleID: String }
    struct AppScheme: Codable {
        var name: String?
        var status: String?
        var group: String?
        var category: String?
        var note: String?
        var keys: [String]?
    }
    struct UIConfig: Codable {
        var appTitle: String?
        var heroTitle: String?
        var heroSubtitle: String?
        var heroBadges: [String]?
        var showHero: Bool?
        var showNotice: Bool?
        var noticeTitle: String?
        var noticeText: String?
        var footerText: String?
        var festivalEnabled: Bool?
        var festivalStart: String? // "12-24"
        var festivalEnd: String?   // "12-26"
        var groups: [GroupConfig]?
        var featuredBundleIDs: [String]?
        var hiddenBundleIDs: [String]?
        var pinnedBundleIDs: [String]?
        var moduleOrder: [String]?
        var moduleOverrides: [String: ModuleOverride]?
    }
    struct GroupConfig: Codable {
        var id: String
        var title: String?
        var subtitle: String?
        var visible: Bool?
        var drawer: Bool?
        var defaultExpanded: Bool?
        var order: Int?
    }
    struct ModuleOverride: Codable {
        var title: String?
        var subtitle: String?
        var capabilities: [String]?
        var visible: Bool?
    }
    struct AuthorConfig: Codable {
        var name: String?
        var wechat: String?
        var repoURL: String?
    }
    struct FeaturesConfig: Codable {
        var showSettings: Bool?
        var showAbout: Bool?
        var showHotUpdate: Bool?
        var showAnnouncementOnHome: Bool?
    }
    struct ExperimentConfig: Codable {
        var excludeKeySubstrings: [String]?
        var extraKeys: [String]?
    }
}

final class HotUpdateStore: ObservableObject {
    static let shared = HotUpdateStore()
    @Published var config: RemoteConfig?
    @Published var status: String = "未检查"
    /// 清缓存代次：清理后在途 refresh 的结果作废，不得回填内存/磁盘配置。
    private var generation = 0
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
        let gen = generation
        status = "检查中…"
        do {
            var req = URLRequest(url: url); req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: req)
            // 非 200（如 404/5xx 错误页）不解析、不写缓存，保留旧 config 与旧缓存
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode
                throw NSError(domain: "HotUpdate", code: code ?? -1, userInfo: [
                    NSLocalizedDescriptionKey: code.map { "HTTP \($0)" } ?? "非 HTTP 响应"
                ])
            }
            let cfg = try JSONDecoder().decode(RemoteConfig.self, from: data)
            guard gen == generation else { return } // 已清缓存：丢弃在途结果，不回填
            // 版本单调校验：防回滚/坏配置覆盖已缓存的较新配置（同版允许刷新）。
            if let current = config, cfg.version < current.version {
                status = "已忽略旧版远程配置 v\(cfg.version)（当前 v\(current.version)）"
                return
            }
            config = cfg
            try? data.write(to: cacheURL)
            status = "已更新到远程配置 v\(cfg.version)"
        } catch {
            guard gen == generation else { return }
            status = "热更新失败：\(error.localizedDescription)"
        }
    }
    /// 清理缓存：内存配置 + 状态 + 磁盘 remote-config.json 一并清，
    /// 界面立即回退内置默认，不等重启；下次 refresh/启动再拉取。不动备份与设置。
    @MainActor func clearCachedConfig() {
        generation += 1
        config = nil
        status = "未检查"
        try? FileManager.default.removeItem(at: cacheURL)
    }
    func scheme(for bundleID: String?) -> RemoteConfig.AppScheme? {
        guard let bundleID else { return nil }
        return config?.appSchemes?[bundleID]
    }
    /// 远程方案键 + 全局实验键（冲突键过滤在 ProbeStore 做）
    func remoteKeys(for bundleID: String) -> [String] {
        (config?.experimentKeys ?? []) + (config?.experiment?.extraKeys ?? [])
            + (scheme(for: bundleID)?.keys ?? [])
    }
    var ui: RemoteConfig.UIConfig? { config?.ui }
    func groupConfig(_ id: String) -> RemoteConfig.GroupConfig? {
        config?.ui?.groups?.first { $0.id == id }
    }
    func moduleOverride(_ id: String) -> RemoteConfig.ModuleOverride? {
        config?.ui?.moduleOverrides?[id]
    }
    func iconURL(for bundleID: String?) -> String? { guard let bundleID else { return nil }; return config?.iconURLs?[bundleID] }
    var excludeKeySubstrings: [String] { config?.experiment?.excludeKeySubstrings ?? [] }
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
            Text(GL("全部配置化热更新：分组抽屉、文案、顺序、显隐、App 列表、实验键与方案改 config 即可生效，不用重装；只有全新原生机制才需新包。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task { await store.refresh() }
    }
}
