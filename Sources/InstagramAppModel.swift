import SwiftUI
import Combine

private struct InstagramReply: Sendable {
    var snapshot: InstagramSnapshot?
    var message = ""
    var error = ""
}

@MainActor
final class InstagramAppModel: ObservableObject {
    static let tint = Color(red: 0.80, green: 0.20, blue: 0.49)
    @Published var snapshot: InstagramSnapshot?
    @Published var selectedAccount = ""
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var log = ""
    @Published var manualPath = ""
    @Published private var preferredStyles: [String: InstagramGlassStyle] = [:]
    private var verifiedContainer = ""
    var current: InstagramAccount? { snapshot?.accounts.first { $0.id == selectedAccount } }
    var canOperate: Bool { !busy && current?.readable == true }
    var selectedStyle: InstagramGlassStyle {
        if current?.enabled == true, let value = current?.value, let style = InstagramGlassStyle(rawValue: value) { return style }
        return preferredStyles[selectedAccount] ?? .native
    }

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
            let store = InstagramGlassStore()
            do {
                if !override.isEmpty { return InstagramReply(snapshot: try store.inspect(container: override)) }
                if !verified.isEmpty, let state = try? store.inspect(container: verified) { return InstagramReply(snapshot: state) }
                return InstagramReply(snapshot: try store.inspect(container: store.discover()))
            } catch { return InstagramReply(error: error.localizedDescription) }
        }
        apply(reply)
        append(reply.error)
        if let state = reply.snapshot {
            append(GL("已识别 \(state.accounts.count) 个账号配置，其中 \(state.accounts.filter(\.readable).count) 个可操作。"))
            for account in state.accounts where !account.error.isEmpty { append(GL("账号 \(account.id)：\(account.error)")) }
        }
    }
    func setEnabled(_ value: Bool) async { await change(.setEnabled(value, style: selectedStyle)) }
    func selectStyle(_ style: InstagramGlassStyle) async {
        guard canOperate else { return }
        preferredStyles[selectedAccount] = style
        if current?.enabled == true { await change(.setEnabled(true, style: style)) }
    }
    func restoreOriginal() async { await change(.restore) }
    private func change(_ operation: InstagramGlassStore.Operation) async {
        guard canOperate, let root = snapshot?.container else { return }
        let account = selectedAccount
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            let store = InstagramGlassStore()
            do {
                let text = try store.change(container: root, account: account, operation: operation)
                do { return InstagramReply(snapshot: try store.inspect(container: root), message: text) }
                catch { return InstagramReply(message: text, error: GL("配置已写入，重新检测失败。") + error.localizedDescription) }
            } catch { return InstagramReply(snapshot: try? store.inspect(container: root), error: error.localizedDescription) }
        }
        apply(reply)
        append(GL("账号 \(account)"))
        append(reply.message)
        append(reply.error)
    }
    private func apply(_ reply: InstagramReply) {
        snapshot = reply.snapshot
        error = reply.error
        message = reply.message
        if let state = reply.snapshot {
            verifiedContainer = state.container
            if !state.accounts.contains(where: { $0.id == selectedAccount }) {
                selectedAccount = state.accounts.first(where: \.readable)?.id ?? state.accounts.first?.id ?? ""
            }
        }
    }
    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        log += "[" + DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium) + "] " + text + "\n"
    }
}
