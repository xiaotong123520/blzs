import SwiftUI
import Combine

private struct FacebookReply: Sendable {
    var snapshot: FacebookSnapshot?
    var message = ""
    var error = ""
}

@MainActor
final class FacebookAppModel: ObservableObject {
    static let tint = Color(red: 0.03, green: 0.40, blue: 0.95)
    @Published var snapshot: FacebookSnapshot?
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var log = ""
    @Published var manualPath = ""
    private var verifiedContainer = ""
    var canOperate: Bool { !busy && snapshot != nil }

    func refresh(useManualPath: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        snapshot = nil
        let override = useManualPath ? manualPath.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let verified = verifiedContainer
        let reply = await GlassWorker.shared.run {
            let store = FacebookGlassStore()
            do {
                if !override.isEmpty { return FacebookReply(snapshot: try store.inspect(container: override)) }
                if !verified.isEmpty, let state = try? store.inspect(container: verified) { return FacebookReply(snapshot: state) }
                return FacebookReply(snapshot: try store.inspect(container: store.discover()))
            } catch { return FacebookReply(error: error.localizedDescription) }
        }
        apply(reply)
        if let state = reply.snapshot { append(GL("已识别 Facebook 共享配置及 \(state.accountCount) 份 adminMc 映射。")) }
    }

    func setEnabled(_ value: Bool) async { await change(.setEnabled(value)) }
    func restoreOriginal() async { await change(.restore) }

    private func change(_ operation: FacebookGlassStore.Operation) async {
        guard canOperate, let root = snapshot?.container else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            let store = FacebookGlassStore()
            do {
                let text = try store.change(container: root, operation: operation)
                do { return FacebookReply(snapshot: try store.inspect(container: root), message: text) }
                catch { return FacebookReply(message: text, error: GL("配置已写入，重新检测失败。") + error.localizedDescription) }
            } catch { return FacebookReply(snapshot: try? store.inspect(container: root), error: error.localizedDescription) }
        }
        apply(reply)
    }

    private func apply(_ reply: FacebookReply) {
        snapshot = reply.snapshot
        error = reply.error
        message = reply.message
        if let state = reply.snapshot { verifiedContainer = state.container }
        append(reply.message)
        append(reply.error)
    }

    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        log += "[" + DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium) + "] " + text + "\n"
    }
}
