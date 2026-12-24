import Foundation
import Combine

private struct JDSnapshot: Sendable {
    let ok: Bool
    let message: String
    let container: String
    let version: String
    let enabled: Bool
    let canRestore: Bool
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("京东检查失败")
        container = raw["container"] as? String ?? ""
        version = raw["version"] as? String ?? GL("未知")
        enabled = raw["enabled"] as? Bool ?? false
        canRestore = raw["canRestore"] as? Bool ?? false
    }
}

@MainActor
final class JDAppModel: ObservableObject {
    @Published var container = ""
    @Published var version = ""
    @Published var enabled = false
    @Published var canRestore = false
    @Published var manualPath = ""
    @Published var accessReady = false
    @Published var groups: [String] = []
    @Published var busy = false
    @Published var activity = GL("准备连接京东")
    @Published var error: String?
    @Published var message = ""
    @Published var log = ""
    var canOperate: Bool { !busy && !container.isEmpty }

    private func append(_ text: String) {
        let time = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(time)] \(text)\n"
    }
    private func apply(_ value: JDSnapshot) {
        container = value.container
        version = value.version
        enabled = value.enabled
        canRestore = value.canRestore
    }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = GL("正在定位京东主题配置")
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
            if !override.isEmpty { return (true, override, GL("使用手动指定的京东数据目录")) }
            let raw = JDGlassDiscover() as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["container"] as? String ?? "", raw["diagnostic"] as? String ?? "")
        }
        append(discovery.2)
        guard discovery.0 else {
            container = ""
            error = GL("未找到京东，请先安装并打开首页一次，再刷新。")
            return
        }
        let root = discovery.1
        let snapshot = await GlassWorker.shared.run { JDSnapshot(JDGlassInspect(root) as NSDictionary) }
        guard snapshot.ok else {
            container = ""
            error = snapshot.message
            append(snapshot.message)
            return
        }
        apply(snapshot)
        append(GL("京东 \(version)：液态玻璃配置\(enabled ? GL("已准备") : GL("未开启"))。"))
        append(GL("启动版本号从京东 Library/Preferences/com.360buy.jdmobile.plist 自动读取。"))
    }
    func setEnabled(_ value: Bool) async { await change(enabled: value, restore: false) }
    func restoreOriginal() async { await change(enabled: false, restore: true) }
    private func change(enabled value: Bool, restore: Bool) async {
        guard canOperate else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = restore ? GL("正在恢复京东原始设置") : GL("正在更新京东液态玻璃")
        let root = container
        let reply = await GlassWorker.shared.run { () -> (Bool, String) in
            let raw = (restore ? JDGlassRestoreOriginal(root) : JDGlassSetEnabled(root, value)) as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["message"] as? String ?? GL("京东设置失败"))
        }
        append(reply.1)
        let snapshot = await GlassWorker.shared.run { JDSnapshot(JDGlassInspect(root) as NSDictionary) }
        if snapshot.ok { apply(snapshot) }
        if reply.0 { message = reply.1 } else { error = reply.1 }
    }
}
