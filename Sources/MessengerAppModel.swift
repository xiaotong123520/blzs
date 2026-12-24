import SwiftUI
import Combine

private struct MessengerReply: Sendable {
    var snapshot: MessengerSnapshot?
    var message = ""
    var error = ""
}

@MainActor
final class MessengerAppModel: ObservableObject {
    static let tint = Color(red: 0.03, green: 0.40, blue: 0.95)
    @Published var snapshot: MessengerSnapshot?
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
            let store = MessengerGlassStore()
            do {
                if !override.isEmpty { return MessengerReply(snapshot: try store.inspect(container: override)) }
                if !verified.isEmpty, let state = try? store.inspect(container: verified) { return MessengerReply(snapshot: state) }
                return MessengerReply(snapshot: try store.inspect(container: store.discover()))
            } catch { return MessengerReply(error: error.localizedDescription) }
        }
        apply(reply)
        if reply.snapshot != nil { append(GL("已识别 Messenger 共享配置。")) }
    }

    func setEnabled(_ value: Bool) async { await change(.setEnabled(value)) }
    func restoreOriginal() async { await change(.restore) }

    private func change(_ operation: MessengerGlassStore.Operation) async {
        guard canOperate, let root = snapshot?.container else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            let store = MessengerGlassStore()
            do {
                let text = try store.change(container: root, operation: operation)
                do { return MessengerReply(snapshot: try store.inspect(container: root), message: text) }
                catch { return MessengerReply(message: text, error: GL("配置已写入，重新检测失败。") + error.localizedDescription) }
            } catch { return MessengerReply(snapshot: try? store.inspect(container: root), error: error.localizedDescription) }
        }
        apply(reply)
    }

    private func apply(_ reply: MessengerReply) {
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
