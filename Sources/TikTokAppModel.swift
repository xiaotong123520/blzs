import SwiftUI
import Combine

private struct TikTokReply: Sendable {
    var snapshot: TikTokSnapshot?
    var message = ""
    var error = ""
}

@MainActor
final class TikTokAppModel: ObservableObject {
    static let tint = Color(red: 0.02, green: 0.65, blue: 0.69)
    @Published var snapshot: TikTokSnapshot?
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var log = ""
    @Published var manualPath = ""
    private var verifiedContainer = ""
    var canOperate: Bool { !busy && snapshot != nil }
    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        error = ""; message = ""; snapshot = nil
        let override = useManualPath ? manualPath.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let verified = verifiedContainer
        let reply = await GlassWorker.shared.run {
            let store = TikTokGlassStore()
            do {
                if !override.isEmpty { return TikTokReply(snapshot: try store.inspect(container: override)) }
                if !verified.isEmpty, let state = try? store.inspect(container: verified) { return TikTokReply(snapshot: state) }
                return TikTokReply(snapshot: try store.inspect(container: store.discover()))
            } catch { return TikTokReply(error: error.localizedDescription) }
        }
        apply(reply)
        if !reply.error.isEmpty { append(reply.error); return }
        if let state = reply.snapshot {
            append(GL("TikTok：启动配置") + (state.enabled ? GL("已开启。") : GL("未开启。")) + GL("编码：") + state.encoding + GL("；辅助缓存状态：") + state.cacheMode.rawValue + "。")
            if !state.cacheReady { append(GL("启动开关与辅助缓存分别显示；缓存尚未同步，不等于底栏开关已关闭。")) }
        }
    }
    func setEnabled(_ value: Bool) async { await change(.setEnabled(value)) }
    func setAntiReset(_ value: Bool) async {
        guard canOperate, let root = snapshot?.container else { return }
        busy = true; defer { busy = false }; error = ""; message = ""
        let reply = await GlassWorker.shared.run {
            let store = TikTokGlassStore()
            do {
                let text = try store.setAntiReset(container: root, enabled: value)
                return TikTokReply(snapshot: try store.inspect(container: root), message: text)
            }
            catch { return TikTokReply(snapshot: try? store.inspect(container: root), error: error.localizedDescription) }
        }
        apply(reply); append(reply.message); append(reply.error)
    }
    func restoreOriginal() async { await change(.restore) }
    private func change(_ operation: TikTokGlassStore.Operation) async {
        guard canOperate, let root = snapshot?.container else { return }
        busy = true; defer { busy = false }; error = ""; message = ""
        let reply = await GlassWorker.shared.run {
            let store = TikTokGlassStore()
            do {
                let text = try store.change(container: root, operation: operation)
                do { return TikTokReply(snapshot: try store.inspect(container: root), message: text) }
                catch { return TikTokReply(message: text, error: GL("配置已写入，但重新检测失败：") + error.localizedDescription) }
            } catch { return TikTokReply(snapshot: try? store.inspect(container: root), error: error.localizedDescription) }
        }
        apply(reply); append(reply.message); append(reply.error)
    }
    private func apply(_ reply: TikTokReply) {
        snapshot = reply.snapshot; error = reply.error; message = reply.message
        if let state = reply.snapshot { verifiedContainer = state.container }
    }
    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        log += "[" + DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium) + "] " + text + "\n"
    }
}
