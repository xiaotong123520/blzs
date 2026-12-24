import Foundation
import Combine

struct XAccount: Identifiable, Sendable {
    let id: String
    let enabled: Bool
    let highlightsReady: Bool
    let configurationReady: Bool
    let highlightsEnabled: Bool
    let localSettingsReady: Bool
    let active: Bool
    let readable: Bool
    let canRestore: Bool
    let error: String
    var name: String {
        let parts = id.split(separator: "-")
        return parts.count > 1 ? parts.dropLast().joined(separator: "-") : id
    }
    var detail: String {
        guard enabled else { return active ? GL("当前登录 · 未开启") : GL("未开启") }
        let status = active ? GL("当前登录 · 已开启") : GL("已预设开启")
        guard configurationReady else { return status + GL(" · 灰度待补齐") }
        guard active else { return status + GL(" · 官方高光入口已配置") }
        return status + (highlightsEnabled ? GL(" · 高光已开启") : GL(" · 高光已关闭"))
    }
}

private struct XSnapshot: Sendable {
    let ok: Bool
    let message: String
    let container: String
    let version: String
    let startupGate: Bool
    let highlightsPreference: Bool
    let accounts: [XAccount]
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("X 检查失败")
        container = raw["container"] as? String ?? ""
        version = raw["version"] as? String ?? GL("未知")
        startupGate = raw["startupGate"] as? Bool ?? false
        highlightsPreference = raw["highlightsPreference"] as? Bool ?? false
        accounts = (raw["accounts"] as? [[String: Any]] ?? []).compactMap { value in
            guard let id = value["account"] as? String else { return nil }
            return XAccount(id: id, enabled: value["enabled"] as? Bool ?? false,
                            highlightsReady: value["highlightsReady"] as? Bool ?? false,
                            configurationReady: value["configurationReady"] as? Bool ?? false,
                            highlightsEnabled: value["highlightsEnabled"] as? Bool ?? false,
                            localSettingsReady: value["localSettingsReady"] as? Bool ?? false,
                            active: value["active"] as? Bool ?? false, readable: value["readable"] as? Bool ?? false,
                            canRestore: value["canRestore"] as? Bool ?? false, error: value["error"] as? String ?? "")
        }
    }
}

@MainActor
final class XAppModel: ObservableObject {
    @Published var accounts: [XAccount] = []
    @Published var selectedAccount = ""
    @Published var container = ""
    @Published var version = ""
    @Published var startupGate = false
    @Published var manualPath = ""
    @Published var accessReady = false
    @Published var groups: [String] = []
    @Published var busy = false
    @Published var activity = GL("准备连接 X")
    @Published var error: String?
    @Published var message = ""
    @Published var log = ""
    var current: XAccount? { accounts.first { $0.id == selectedAccount } }
    var canOperate: Bool { !busy && current?.readable == true && !container.isEmpty }

    private func append(_ text: String) {
        let time = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(time)] \(text)\n"
    }
    private func apply(_ snapshot: XSnapshot) {
        accounts = snapshot.accounts
        container = snapshot.container
        version = snapshot.version
        startupGate = snapshot.startupGate
        if !accounts.contains(where: { $0.id == selectedAccount }) {
            selectedAccount = accounts.first(where: { $0.active })?.id ?? accounts.first?.id ?? ""
        }
    }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = GL("正在定位 X 的账号配置")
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
        let override = useManualPath ? manualPath.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let discovery = await GlassWorker.shared.run { () -> (Bool, String, String) in
            if !override.isEmpty { return (true, override, GL("使用手动指定的 X 数据目录")) }
            let raw = XGlassDiscover() as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["container"] as? String ?? "", raw["diagnostic"] as? String ?? "")
        }
        append(discovery.2)
        guard discovery.0 else {
            accounts = []
            error = GL("未找到 X，请先安装并登录一次，再刷新。")
            return
        }
        let root = discovery.1
        let snapshot = await GlassWorker.shared.run { XSnapshot(XGlassInspect(root) as NSDictionary) }
        guard snapshot.ok else { error = snapshot.message; append(snapshot.message); return }
        apply(snapshot)
        if accounts.isEmpty { error = GL("还没有找到 X 账号灰度缓存，请先登录并进入 X 首页。") }
        append(GL("X \(version)：识别到 \(accounts.count) 个账号，启动缓存\(startupGate ? GL("已开启") : GL("已关闭"))，本地滑动高亮\(snapshot.highlightsPreference ? GL("已开启") : GL("未开启"))。"))
    }
    func setEnabled(_ enabled: Bool) async { await change(enabled: enabled, restore: false) }
    func restoreOriginal() async { await change(enabled: false, restore: true) }
    private func change(enabled: Bool, restore: Bool) async {
        guard canOperate else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = restore ? GL("正在恢复 X 原始设置") : GL("正在更新 X 液态玻璃")
        let root = container, account = selectedAccount
        let reply = await GlassWorker.shared.run { () -> (Bool, String) in
            let raw = (restore ? XGlassRestoreOriginal(root, account) : XGlassSetEnabled(root, account, enabled)) as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["message"] as? String ?? GL("X 设置失败"))
        }
        append(reply.1)
        let snapshot = await GlassWorker.shared.run { XSnapshot(XGlassInspect(root) as NSDictionary) }
        if snapshot.ok { apply(snapshot) }
        if reply.0 { message = reply.1 } else { error = reply.1 }
    }
}
