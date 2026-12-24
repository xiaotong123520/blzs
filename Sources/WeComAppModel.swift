//
//  WeComAppModel.swift
//  玻璃助手 —— 企业微信模块状态（开关 / 备份还原 / 状态说明）
//
//  数据层移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later），
//  界面与状态管理按基底 GlassAssistant（GPL-3.0）淘宝模块模式编写。
//  本文件按 GPL-3.0-or-later 发布。
//

import Foundation
import Combine

private struct WeComSnapshot: Sendable {
    let ok: Bool
    let message: String
    let container: String
    let version: String
    let enabled: Bool
    let canRestore: Bool
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("企业微信检查失败")
        container = raw["container"] as? String ?? ""
        version = raw["version"] as? String ?? GL("未知")
        enabled = raw["enabled"] as? Bool ?? false
        canRestore = raw["canRestore"] as? Bool ?? false
    }
}

@MainActor
final class WeComAppModel: ObservableObject {
    @Published var container = ""
    @Published var version = ""
    @Published var enabled = false
    @Published var canRestore = false
    @Published var manualPath = ""
    @Published var accessReady = false
    @Published var groups: [String] = []
    @Published var busy = false
    @Published var activity = GL("准备连接企业微信")
    @Published var error: String?
    @Published var message = ""
    @Published var statusText = ""
    @Published var log = ""
    var canOperate: Bool { !busy && !container.isEmpty }

    private func append(_ text: String) {
        let time = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(time)] \(text)\n"
    }
    private func apply(_ value: WeComSnapshot) {
        container = value.container
        version = value.version
        enabled = value.enabled
        canRestore = value.canRestore
        statusText = value.message
    }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = GL("正在定位企业微信配置")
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
            if !override.isEmpty { return (true, override, GL("使用手动指定的企业微信数据目录")) }
            let raw = WeComGlassDiscover() as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["container"] as? String ?? "", raw["diagnostic"] as? String ?? "")
        }
        append(discovery.2)
        guard discovery.0 else {
            container = ""
            error = GL("未找到企业微信，请先安装并打开一次，再刷新。")
            return
        }
        let root = discovery.1
        let snapshot = await GlassWorker.shared.run { WeComSnapshot(WeComGlassInspect(root) as NSDictionary) }
        guard snapshot.ok else {
            container = root
            error = snapshot.message
            append(snapshot.message)
            return
        }
        apply(snapshot)
        append(snapshot.message)
    }
    func setEnabled(_ value: Bool) async { await change(enabled: value, restore: false) }
    func restoreOriginal() async { await change(enabled: false, restore: true) }
    private func change(enabled value: Bool, restore: Bool) async {
        guard canOperate else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = restore ? GL("正在恢复企业微信原始配置") : GL("正在更新企业微信液态玻璃")
        let root = container
        let reply = await GlassWorker.shared.run { () -> (Bool, String, String) in
            let raw = (restore ? WeComGlassRestoreOriginal(root) : WeComGlassSetEnabled(root, value)) as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["message"] as? String ?? GL("企业微信设置失败"),
                    raw["log"] as? String ?? "")
        }
        if !reply.2.isEmpty { append(reply.2) }
        append(reply.1)
        let snapshot = await GlassWorker.shared.run { WeComSnapshot(WeComGlassInspect(root) as NSDictionary) }
        if snapshot.ok { apply(snapshot) }
        if reply.0 { message = reply.1 } else { error = reply.1 }
    }
}
