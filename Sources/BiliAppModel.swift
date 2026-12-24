import SwiftUI
import Combine

private struct BiliReply: Sendable {
    var snapshot: BiliSnapshot?
    var message = ""
    var diagnostic = ""
    var error = ""
}

@MainActor
final class BiliAppModel: ObservableObject {
    let title: String
    let bundle: String
    let tint: Color
    @Published var device = BiliDevice.currentModel() ?? ""
    @Published var snapshot: BiliSnapshot?
    @Published var manualPath = ""
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var log = ""
    private var verifiedContainer = ""
    var canOperate: Bool { !busy && snapshot != nil && BiliDevice.isValid(device) }

    init(international: Bool) {
        title = international ? "bilibili 国际版" : "哔哩哔哩"
        bundle = international ? "com.bilibili.inter" : "tv.danmaku.bilianime"
        tint = international ? Color(red: 0.02, green: 0.62, blue: 0.84) : Color(red: 0.97, green: 0.29, blue: 0.54)
    }

    var previewItems: [(String, String)] {
        if bundle == "com.bilibili.inter" { return [(GL("首页"), "house.fill"), (GL("关注"), "person.2"), (GL("消息"), "bubble.left"), (GL("我的"), "person.crop.circle")] }
        return [(GL("首页"), "house.fill"), (GL("关注"), "person.2"), (GL("发布"), "plus.circle.fill"), (GL("会员购"), "bag"), (GL("我的"), "person.crop.circle")]
    }

    var iconName: String { bundle == "com.bilibili.inter" ? "BiliIntlNativeIcon" : "BiliNativeIcon" }

    var module: GlassAppModule {
        GlassAppModule(id: bundle, title: title, subtitle: "为当前机型开启自适应底栏",
                       symbol: "play.tv.fill", tint: tint, capabilities: ["自动识别机型", "手动开关"], iconStyle: .asset(iconName),
                       makeDestination: { AnyView(BiliModuleView(model: self).tint(self.tint)) })
    }

    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        snapshot = nil
        device = BiliDevice.currentModel() ?? ""
        guard BiliDevice.isValid(device) else { error = GL("无法获取当前 iPhone 的硬件标识，已停止写入。"); append(error); return }
        let model = device, bundle = bundle
        let override = useManualPath ? manualPath.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let preferred = verifiedContainer
        let reply = await GlassWorker.shared.run {
            let store = BiliGlassStore()
            do {
                if !override.isEmpty {
                    return BiliReply(snapshot: try store.inspect(container: override, bundle: bundle, model: model), diagnostic: GL("使用手动指定的数据目录"))
                }
                let resolved = try store.resolve(bundle: bundle, model: model, preferredContainer: preferred)
                return BiliReply(snapshot: resolved.0, diagnostic: resolved.1)
            } catch { return BiliReply(error: error.localizedDescription) }
        }
        snapshot = reply.snapshot
        if let state = reply.snapshot { verifiedContainer = state.container }
        error = reply.error
        append(reply.diagnostic)
        append(reply.error.isEmpty ? GL("当前机型 \(model)，配置\(reply.snapshot?.enabled == true ? GL("已开启") : GL("未开启"))。") : reply.error)
    }

    func setEnabled(_ value: Bool) async { await change(.setEnabled(value)) }
    func restoreOriginal() async { await change(.restore) }

    private func change(_ operation: BiliGlassStore.Operation) async {
        guard canOperate, let container = snapshot?.container else { return }
        // 每次写入重新读取运行本工具的设备，避免使用导入文件或历史备份中的机型。
        guard let hardware = BiliDevice.currentModel() else {
            device = ""
            error = BiliConfiguration.Issue.device.localizedDescription
            append(error)
            return
        }
        device = hardware
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let bundle = bundle
        let reply = await GlassWorker.shared.run {
            let store = BiliGlassStore()
            do {
                let text = try store.change(container: container, bundle: bundle, model: hardware, operation: operation)
                return BiliReply(snapshot: try store.inspect(container: container, bundle: bundle, model: hardware), message: text)
            } catch {
                return BiliReply(snapshot: try? store.inspect(container: container, bundle: bundle, model: hardware), error: error.localizedDescription)
            }
        }
        snapshot = reply.snapshot
        if let state = reply.snapshot { verifiedContainer = state.container }
        error = reply.error
        message = reply.message
        append(reply.error.isEmpty ? reply.message : reply.error)
    }

    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        let time = DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium)
        log += "[\(time)] \(text)\n"
    }
}
