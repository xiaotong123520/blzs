import Foundation
import Combine

struct QQAccount: Identifiable, Sendable {
    let uin: String
    let grayEnabled: Bool
    let styleEnabled: Bool
    let userEnabled: Bool
    let readable: Bool
    let error: String
    let canRestore: Bool
    var id: String { uin }
    var gateBlocked = false
    var enabled: Bool { grayEnabled && userEnabled && styleEnabled }
    var stateText: String {
        if !readable { return GL("暂不可读取") }
        if enabled && gateBlocked { return GL("键已写入，当前系统不生效") }
        if enabled { return GL("已开启") }
        if grayEnabled && userEnabled { return GL("待开启系统开关样式") }
        if grayEnabled { return GL("选项已开放") }
        return GL("未开启")
    }
}

private struct StoreSnapshot: Sendable {
    var ok = false
    var message = ""
    var container = ""
    var version = GL("未知")
    var theme = 0
    var cacheTotal = 32
    var cacheMissing = 0
    var cacheError = ""
    var accounts: [QQAccount] = []
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("操作失败")
        container = raw["container"] as? String ?? ""
        version = raw["version"] as? String ?? GL("未知")
        theme = raw["theme"] as? Int ?? 0
        if let cache = raw["cache"] as? [String: Any] {
            cacheTotal = cache["total"] as? Int ?? 32
            cacheMissing = cache["missing"] as? Int ?? 0
            if !(cache["ok"] as? Bool ?? false) { cacheError = cache["message"] as? String ?? GL("图标缓存检查失败") }
        }
        accounts = (raw["accounts"] as? [[String: Any]] ?? []).compactMap { item in
            guard let uin = item["uin"] as? String else { return nil }
            return QQAccount(uin: uin, grayEnabled: item["grayEnabled"] as? Bool ?? false,
                             styleEnabled: item["styleEnabled"] as? Bool ?? false,
                             userEnabled: item["userEnabled"] as? Bool ?? false,
                             readable: item["readable"] as? Bool ?? false,
                             error: item["error"] as? String ?? "", canRestore: item["canRestore"] as? Bool ?? false)
        }
    }
}
private struct ActionReply: Sendable {
    let ok: Bool
    let message: String
    let filled: Int
    init(_ raw: NSDictionary) {
        ok = raw["ok"] as? Bool ?? false
        message = raw["message"] as? String ?? GL("操作未完成")
        filled = raw["filled"] as? Int ?? 0
    }
}

@MainActor
final class QQAppModel: ObservableObject {
    @Published var accounts: [QQAccount] = []
    @Published var selectedAccount = ""
    @Published var container = ""
    @Published var version = ""
    @Published var theme = 0
    @Published var cacheTotal = 32
    @Published var cacheMissing = 0
    @Published var cacheKnown = false
    @Published var busy = false
    @Published var activity = GL("准备连接 QQ")
    @Published var message = ""
    @Published var error: String?
    @Published var accessReady = false
    @Published var groups: [String] = []
    @Published var log = ""
    @Published var manualPath = ""
    @Published var lastChecked: Date?

    var current: QQAccount? { accounts.first { $0.uin == selectedAccount } }
    /// QQ 9.3.95 起液态玻璃需 iOS 27+（GlassForSlabs 记录）；iOS 26 上
    /// 键写对了 QQ 也不渲染，不能报“已开启”。
    var systemGateBlocked: Bool {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 3 else { return false }
        let qqAtLeast9395 = (parts[0], parts[1], parts[2]) >= (9, 3, 95)
        return qqAtLeast9395 && major < 27
    }
    var gateWarning: String? {
        guard systemGateBlocked else { return nil }
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        return GL("QQ \(version) 的液态玻璃需要 iOS 27 或更高版本，当前 iOS \(major) 上键写进去也不生效，界面不会变。这不是没写成功；升级系统后重新开启即可。")
    }
    var cacheComplete: Bool { cacheKnown && cacheMissing == 0 }
    var canOperate: Bool { !busy && current?.readable == true && !container.isEmpty }

    private var lastAppendText = ""
    private var lastAppendCount = 0
    private func append(_ text: String) {
        // 连续相同日志合并为一行 ×N，不刷屏（如图标资源完整连刷多次）。
        if text == lastAppendText, lastAppendCount >= 1 {
            lastAppendCount += 1
            var lines = log.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if lines.last == "" { lines.removeLast() }
            if !lines.isEmpty {
                let stamp = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
                lines[lines.count - 1] = "[\(stamp)] \(text)（×\(lastAppendCount)）"
                log = lines.joined(separator: "\n") + "\n"
                return
            }
        }
        lastAppendText = text
        lastAppendCount = 1
        let stamp = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(stamp)] \(text)\n"
    }
    private func apply(_ snapshot: StoreSnapshot) {
        accounts = snapshot.accounts
        version = snapshot.version
        if systemGateBlocked {
            accounts = accounts.map { var a = $0; a.gateBlocked = true; return a }
        }
        container = snapshot.container
        theme = snapshot.theme
        cacheTotal = snapshot.cacheTotal
        cacheMissing = snapshot.cacheMissing
        cacheKnown = snapshot.cacheError.isEmpty
        if !accounts.contains(where: { $0.uin == selectedAccount }) {
            selectedAccount = accounts.first(where: { $0.enabled })?.uin ?? accounts.first?.uin ?? ""
        }
        lastChecked = .now
        if !snapshot.cacheError.isEmpty { error = snapshot.cacheError }
    }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["QQGLASS_PREVIEW"] == "1" {
            previewState()
            return
        }
#endif
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = GL("正在定位 QQ 数据目录")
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
            if !override.isEmpty { return (true, override, GL("使用手动指定的 QQ 数据目录")) }
            let raw = QQGlassDiscover() as NSDictionary
            return (raw["ok"] as? Bool ?? false, raw["container"] as? String ?? "",
                    raw["diagnostic"] as? String ?? raw["message"] as? String ?? GL("未找到 QQ"))
        }
        append(discovery.2)
        guard discovery.0 else { error = GL("未找到 QQ。请先安装并登录一次，或在连接设置中指定数据目录。"); return }
        activity = GL("正在读取账号和图标状态")
        var snapshot = await GlassWorker.shared.run {
            StoreSnapshot(QQGlassInspect(discovery.1) as NSDictionary)
        }
        guard snapshot.ok else { error = snapshot.message; append(snapshot.message); return }
        if snapshot.cacheMissing > 0 && snapshot.cacheError.isEmpty {
            activity = GL("正在补齐缺失图标")
            let repair = await GlassWorker.shared.run {
                ActionReply(QQGlassRepairCache(discovery.1) as NSDictionary)
            }
            guard repair.ok else { apply(snapshot); error = repair.message; append(repair.message); return }
            append(GL("只补入缺失动画 \(repair.filled) 个，已有文件未覆盖。"))
            message = repair.filled > 0 ? GL("已自动补齐 \(repair.filled) 个缺失图标资源") : GL("图标缓存完整，无需补齐")
            snapshot = await GlassWorker.shared.run { StoreSnapshot(QQGlassInspect(discovery.1) as NSDictionary) }
        }
        apply(snapshot)
        if accounts.isEmpty { error = GL("还没有可识别的 QQ 账号。请先在 QQ 登录一次，再刷新。") }
        append(GL("已识别 \(accounts.count) 个账号；QQ \(version)；缓存缺失 \(cacheMissing) 项。"))
        activity = GL("检查完成")
    }
    func setEnabled(_ enabled: Bool) async {
        guard canOperate else { return }
        busy = true
        defer { busy = false }
        error = nil
        message = ""
        activity = enabled ? GL("正在为这个账号开启") : GL("正在为这个账号关闭")
        let root = container, account = selectedAccount
        let result = await GlassWorker.shared.run {
            ActionReply(QQGlassSetEnabled(root, account, enabled) as NSDictionary)
        }
        append(GL("QQ \(account)：\(result.message)；补齐 \(result.filled) 项。"))
        if result.ok {
            message = result.message
            let state = await GlassWorker.shared.run { StoreSnapshot(QQGlassInspect(root) as NSDictionary) }
            if state.ok { apply(state) }
            if enabled, let warning = gateWarning { message = warning }
        } else { error = result.message }
    }
    func repairCache() async {
        guard !busy && !container.isEmpty else { return }
        busy = true
        defer { busy = false }
        error = nil
        activity = GL("正在检查缺失资源")
        let root = container
        let result = await GlassWorker.shared.run { ActionReply(QQGlassRepairCache(root) as NSDictionary) }
        if result.ok {
            message = result.filled == 0 ? GL("图标资源完整，没有改动文件") : GL("已补齐 \(result.filled) 个缺失资源")
            let state = await GlassWorker.shared.run { StoreSnapshot(QQGlassInspect(root) as NSDictionary) }
            if state.ok { apply(state) }
        } else { error = result.message }
        append(message.isEmpty ? result.message : message)
    }
    func restoreOriginal() async {
        guard canOperate, current?.canRestore == true else { return }
        busy = true
        defer { busy = false }
        error = nil
        activity = GL("正在恢复原始设置")
        let root = container, account = selectedAccount
        let result = await GlassWorker.shared.run { ActionReply(QQGlassRestoreOriginal(root, account) as NSDictionary) }
        append("QQ \(account)：\(result.message)")
        if result.ok {
            message = result.message
            let state = await GlassWorker.shared.run { StoreSnapshot(QQGlassInspect(root) as NSDictionary) }
            if state.ok { apply(state) }
        } else { error = result.message }
    }
    func clearLog() { log = ""; lastAppendText = ""; lastAppendCount = 0 }
#if targetEnvironment(simulator)
    private func previewState() {
        accounts = [QQAccount(uin: "123456789", grayEnabled: true, styleEnabled: true, userEnabled: true, readable: true, error: "", canRestore: true),
                    QQAccount(uin: "987654321", grayEnabled: false, styleEnabled: false, userEnabled: false, readable: true, error: "", canRestore: false)]
        selectedAccount = accounts[0].uin
        version = "9.3.90.610"
        theme = 1000
        cacheKnown = true
        cacheMissing = 0
        cacheTotal = 32
        container = "/preview/QQ"
        accessReady = true
        groups = ["group.com.example.wcduoglass"]
        lastChecked = .now
        message = GL("图标资源完整，已有文件未改动")
    }
#endif
}
