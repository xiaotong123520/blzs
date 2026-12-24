import Foundation
import Combine

enum WeChatFeature: String, CaseIterable, Identifiable, Sendable {
    case liquidGlass, duoSearch
    var id: String { rawValue }
    var key: String {
        self == .liquidGlass ? "clicfg_ios26_redesign_enabled" : "clicfg_ios_websearch_duo_new_style"
    }
    var title: String { self == .liquidGlass ? GL("液态玻璃") : GL("Duo 搜索样式") }
}

struct WeChatFeatureState: Sendable {
    var enabled = false
    var readable = false
    var canRestore = false
    var error = ""
}

struct WeChatAccount: Identifiable, Sendable {
    let directory: String
    let features: [WeChatFeature: WeChatFeatureState]
    let error: String
    var id: String { directory }
    var cacheIdentifier: String {
        let parent = URL(fileURLWithPath: directory).deletingLastPathComponent().lastPathComponent
        return parent == "Caches" ? GL("默认缓存") : String(parent.prefix(12))
    }
    var enabled: Bool { features[.liquidGlass]?.enabled == true }
    init(directory: String, raw: NSDictionary) {
        self.directory = directory
        error = raw["ok"] as? Bool == true ? "" : raw["message"] as? String ?? GL("账号缓存读取失败")
        let values = raw["features"] as? [String: [String: Any]] ?? [:]
        var result: [WeChatFeature: WeChatFeatureState] = [:]
        for feature in WeChatFeature.allCases {
            let value = values[feature.key] ?? [:]
            result[feature] = WeChatFeatureState(enabled: value["enabled"] as? Bool ?? false,
                                                readable: value["readable"] as? Bool ?? false,
                                                canRestore: value["canRestore"] as? Bool ?? false,
                                                error: value["error"] as? String ?? "")
        }
        features = result
    }
}

private struct WeChatReply: Sendable {
    let ok: Bool
    let message: String
    let log: String
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("操作失败")
        log = raw["log"] as? String ?? message
    }
}

@MainActor
final class WeChatAppModel: ObservableObject {
    @Published var accounts: [WeChatAccount] = []
    @Published var selectedDirectory = ""
    @Published var manualPath = ""
    @Published var busy = false
    @Published var activity = GL("准备连接 WeChat")
    @Published var message = ""
    @Published var error: String?
    @Published var log = ""
    @Published var groups: [String] = []
    @Published var accessReady = false
    @Published var lastChecked: Date?

    var current: WeChatAccount? { accounts.first { $0.directory == selectedDirectory } }
    private func append(_ text: String) {
        let stamp = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(stamp)] \(text)\n"
    }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = GL("正在定位 WeChat 账号缓存")
        let environment = await GlassWorker.shared.run {
            let raw = QQGlassEnvironment() as NSDictionary
            return (raw["groups"] as? [String] ?? [], raw["ready"] as? Bool ?? false)
        }
        groups = environment.0
        accessReady = environment.1
        guard accessReady else {
            error = GL("当前没有可用的跨应用访问方式。请在“连接与签名设置”里检查 App Groups、hotd0g 载体或访问方式。")
            append(error!)
            return
        }
        let path = useManualPath ? manualPath.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let discovery = await GlassWorker.shared.run { () -> ([String], String) in
            if !path.isEmpty { return ([path], GL("使用手动指定的微信账号缓存目录")) }
            let raw = WeChatGlassDiscover() as NSDictionary
            return (raw["directories"] as? [String] ?? [], raw["diagnostic"] as? String ?? "")
        }
        append(discovery.1)
        guard !discovery.0.isEmpty else {
            accounts = []
            selectedDirectory = ""
            error = GL("未找到微信账号缓存。请先登录并进入微信首页，再退出微信后刷新。")
            return
        }
        activity = GL("正在读取各账号的开关")
        let directories = discovery.0
        accounts = await GlassWorker.shared.run {
            directories.map { WeChatAccount(directory: $0, raw: WeChatGlassInspect($0) as NSDictionary) }
        }
        if !accounts.contains(where: { $0.id == selectedDirectory }) {
            selectedDirectory = accounts.first(where: { $0.enabled })?.id ?? accounts.first?.id ?? ""
        }
        lastChecked = .now
        activity = GL("检查完成")
        let failures = accounts.filter { !$0.error.isEmpty }
        append(GL("识别到 \(accounts.count) 份微信账号缓存，读取成功 \(accounts.count - failures.count) 份，失败 \(failures.count) 份。"))
        for account in failures {
            append(GL("账号缓存 \(account.cacheIdentifier)：\(account.error)"))
        }
        if accounts.allSatisfy({ !$0.error.isEmpty }) { error = GL("账号缓存读取失败，详情见日志。") }
    }
    func setEnabled(_ feature: WeChatFeature, _ enabled: Bool) async {
        await change(feature, enabled: enabled, restoring: false)
    }
    func restoreOriginal(_ feature: WeChatFeature) async {
        await change(feature, enabled: false, restoring: true)
    }
    private func change(_ feature: WeChatFeature, enabled: Bool, restoring: Bool) async {
        guard !busy, let account = current, account.features[feature]?.readable == true else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = restoring ? GL("正在恢复原始设置") : GL("正在更新\(feature.title)")
        let directory = account.directory, key = feature.key
        let result = await GlassWorker.shared.run {
            WeChatReply((restoring ? WeChatGlassRestoreOriginal(directory, key)
                                   : WeChatGlassSetEnabled(directory, key, enabled)) as NSDictionary)
        }
        append("\(account.cacheIdentifier) · \(feature.title)\n\(result.log)")
        let updated = await GlassWorker.shared.run {
            WeChatAccount(directory: directory, raw: WeChatGlassInspect(directory) as NSDictionary)
        }
        if let index = accounts.firstIndex(where: { $0.id == directory }) { accounts[index] = updated }
        lastChecked = .now
        if result.ok { message = result.message } else { error = result.message }
    }
}
