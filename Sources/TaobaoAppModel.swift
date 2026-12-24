import Foundation
import Combine

private struct TaobaoSnapshot: Sendable {
    let ok: Bool
    let message: String
    let container: String
    let version: String
    let enabled: Bool
    let canRestore: Bool
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("淘宝检查失败")
        container = raw["container"] as? String ?? ""
        version = raw["version"] as? String ?? GL("未知")
        enabled = raw["enabled"] as? Bool ?? false
        canRestore = raw["canRestore"] as? Bool ?? false
    }
}

@MainActor
final class TaobaoAppModel: ObservableObject {
    @Published var container = ""
    @Published var version = ""
    @Published var enabled = false
    @Published var canRestore = false
    @Published var manualPath = ""
    @Published var accessReady = false
    @Published var groups: [String] = []
    @Published var busy = false
    @Published var activity = GL("准备连接淘宝")
    @Published var error: String?
    @Published var message = ""
    @Published var log = ""
    var canOperate: Bool { !busy && !container.isEmpty }

    private func append(_ text: String) {
        let time = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(time)] \(text)\n"
    }
    private func apply(_ value: TaobaoSnapshot) {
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
        activity = GL("正在定位淘宝界面配置")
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
            if !override.isEmpty { return (true, override, GL("使用手动指定的淘宝数据目录")) }
            let raw = TaobaoGlassDiscover() as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["container"] as? String ?? "", raw["diagnostic"] as? String ?? "")
        }
        append(discovery.2)
        guard discovery.0 else {
            container = ""
            error = GL("未找到淘宝，请先安装并打开首页一次，再刷新。")
            return
        }
        let root = discovery.1
        let snapshot = await GlassWorker.shared.run { TaobaoSnapshot(TaobaoGlassInspect(root) as NSDictionary) }
        guard snapshot.ok else {
            container = ""
            error = snapshot.message
            append(snapshot.message)
            return
        }
        apply(snapshot)
        append(GL("淘宝 \(version)：系统底栏配置\(enabled ? GL("已写入") : GL("未开启"))。"))
    }
    func setEnabled(_ value: Bool) async { await change(enabled: value, restore: false) }
    func restoreOriginal() async { await change(enabled: false, restore: true) }
    private func change(enabled value: Bool, restore: Bool) async {
        guard canOperate else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = restore ? GL("正在恢复淘宝原始配置") : GL("正在更新淘宝系统底栏")
        let root = container
        let reply = await GlassWorker.shared.run { () -> (Bool, String) in
            let raw = (restore ? TaobaoGlassRestoreOriginal(root) : TaobaoGlassSetEnabled(root, value)) as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["message"] as? String ?? GL("淘宝设置失败"))
        }
        // 淘宝系统液态底栏需 iOS 27 才渲染（docs/IMPLEMENTATION.md）；iOS 26 写成功也不生效，别误导。
        let gated = reply.0 && value && !restore
            && ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27
        let shown = gated ? GL("键已写入，当前系统不生效：淘宝系统底栏需要 iOS 27") : reply.1
        append(shown)
        let snapshot = await GlassWorker.shared.run { TaobaoSnapshot(TaobaoGlassInspect(root) as NSDictionary) }
        if snapshot.ok { apply(snapshot) }
        if reply.0 { message = shown } else { error = shown }
    }
}
