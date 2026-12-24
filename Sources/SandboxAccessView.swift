import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SandboxRouteOption: Identifiable, Hashable {
    let id: Int
    let title: String
}

private struct SandboxEnvironmentSnapshot: Sendable {
    let groups: [String]
    let appGroup: String
    let system: String
    let build: String
    let worseQueryOSSupported: Bool
    let worseQueryPatched: Bool
    let worseQueryAvailable: Bool
    let hotdogAllowed: Bool
    let hotdogCarrier: Bool
    let hotdogStatus: String
    let hotdogIdentityProblem: String
    let route: Int

    init(_ raw: [String: Any]) {
        groups = raw["groups"] as? [String] ?? []
        appGroup = raw["appGroup"] as? String ?? ""
        system = raw["system"] as? String ?? GL("未知")
        build = raw["build"] as? String ?? GL("未知")
        worseQueryOSSupported = raw["worseQueryOSSupported"] as? Bool ?? false
        worseQueryPatched = raw["worseQueryPatched"] as? Bool ?? false
        worseQueryAvailable = raw["worseQueryAvailable"] as? Bool ?? false
        hotdogAllowed = raw["hotdogAllowed"] as? Bool ?? true
        hotdogCarrier = raw["hotdogCarrier"] as? Bool ?? false
        hotdogStatus = raw["hotdogStatus"] as? String ?? GL("尚未检测")
        hotdogIdentityProblem = raw["hotdogIdentityProblem"] as? String ?? ""
        route = raw["route"] as? Int ?? 0
    }
}

private struct SandboxTestSnapshot: Sendable {
    let ok: Bool
    let count: Int
    let status: String

    init(_ raw: [String: Any]) {
        ok = raw["ok"] as? Bool ?? false
        count = raw["count"] as? Int ?? 0
        status = raw["status"] as? String ?? "unknown"
    }
}

@MainActor
final class SandboxAccessModel: ObservableObject {
    @Published var route = 0
    @Published var routeOptions: [SandboxRouteOption] = [
        SandboxRouteOption(id: 0, title: "自动"),
        SandboxRouteOption(id: 1, title: "优先 hotd0g")
    ]
    @Published var groups: [String] = []
    @Published var appGroup = ""
    @Published var system = ""
    @Published var build = ""
    @Published var worseQueryOSSupported = false
    @Published var worseQueryPatched = false
    @Published var worseQueryAvailable = false
    @Published var hotdogAllowed = true
    @Published var hotdogCarrier = false
    @Published var hotdogStatus = GL("尚未检测")
    @Published var hotdogIdentityProblem = ""
    @Published var hotdogTestOK: Bool? = nil
    @Published var testing = false
    @Published var testMessage = ""
    @Published var testFailed = false
    @Published var log = ""
    @Published var showLogs = false
    @Published var showFolderPicker = false

    var appGroupReady: Bool { !appGroup.isEmpty }

    var summary: String {
        if worseQueryPatched { return GL("当前 iOS 构建已修补 worse_query，hotd0g 会成为可用通道。") }
        if !worseQueryOSSupported { return GL("当前系统没有 worse_query，hotd0g 作为独立通道使用。") }
        if !appGroupReady { return GL("当前签名没有可用的 App Group，将直接使用 hotd0g。") }
        switch route {
        case 1: return GL("先尝试 hotd0g，失败后回到 worse_query。")
        case 2: return GL("只尝试 worse_query，不调用 hotd0g。")
        default: return GL("先尝试 worse_query，失败时自动回退到 hotd0g。")
        }
    }

    var worseQueryText: String {
        if worseQueryPatched { return GL("系统已修补") }
        if !worseQueryOSSupported { return GL("此系统不支持") }
        if !appGroupReady { return GL("缺少 App Group") }
        return GL("可用")
    }

    var appGroupText: String {
        appGroupReady ? appGroup : GL("未取得（hotd0g 不依赖）")
    }

    var carrierText: String {
        // 载体书签就绪不等于 hotd0g 可用：签名不认/测试失败时绝不显示已就绪。
        if !hotdogIdentityProblem.isEmpty { return GL("不可用：多开/签名不认（worse_query 照常）") }
        if hotdogTestOK == false { return GL("不可用：测试失败") }
        if !hotdogAllowed { return GL("当前访问方式禁用了 hotd0g") }
        if hotdogTestOK == true { return GL("可用（测试通过）") }
        return hotdogCarrier ? GL("载体已就绪（未测试）") : GL("未找到，请在下方选择文件夹")
    }
    var carrierReady: Bool { hotdogTestOK == true && hotdogIdentityProblem.isEmpty }

    private func displayRoute(_ value: Int) -> String {
        switch value {
        case 1: return GL("优先 hotd0g")
        case 2: return GL("仅 worse_query")
        default: return GL("自动")
        }
    }

    func refresh() async {
        let snapshot = await GlassWorker.shared.run {
            SandboxEnvironmentSnapshot(GlassSandboxEnvironment())
        }
        groups = snapshot.groups
        appGroup = snapshot.appGroup
        system = snapshot.system
        build = snapshot.build
        worseQueryOSSupported = snapshot.worseQueryOSSupported
        worseQueryPatched = snapshot.worseQueryPatched
        worseQueryAvailable = snapshot.worseQueryAvailable
        hotdogAllowed = snapshot.hotdogAllowed
        hotdogCarrier = snapshot.hotdogCarrier
        hotdogStatus = snapshot.hotdogStatus
        hotdogIdentityProblem = snapshot.hotdogIdentityProblem
        route = snapshot.route
        var options = [
            SandboxRouteOption(id: 0, title: "自动"),
            SandboxRouteOption(id: 1, title: "优先 hotd0g")
        ]
        if worseQueryAvailable {
            options.append(SandboxRouteOption(id: 2, title: "仅 worse_query"))
        }
        routeOptions = options
        if !options.contains(where: { $0.id == route }) { route = 0 }
        let lines = await GlassWorker.shared.run { GlassSandboxDiagnosticText() }
        log = lines
    }

    func selectRoute(_ newValue: Int) async {
        route = newValue
        _ = await GlassWorker.shared.run { GlassSandboxSetRoute(newValue) }
        await refresh()
        if newValue == 1 || (!worseQueryAvailable && route != 2) {
            await testHotdog()
        }
    }

    func setCarrier(_ url: URL) async {
        testing = true
        testFailed = false
        testMessage = GL("正在保存文件夹书签…")
        defer { testing = false }
        let saved = await GlassWorker.shared.run { GlassSandboxSetHotdogCarrierURL(url) }
        if !saved {
            testFailed = true
            testMessage = GL("所选项目没有提供可用的 FileProvider 书签。请选择“我的 iPhone”或其他文件提供方中的文件夹。")
            await refresh()
            return
        }
        await refresh()
        await testHotdog()
    }

    func testHotdog() async {
        testing = true
        testFailed = false
        testMessage = GL("正在连接 Siri 快捷指令并列出 App 容器…")
        let snapshot = await GlassWorker.shared.run {
            SandboxTestSnapshot(GlassSandboxTestHotdog())
        }
        testFailed = !snapshot.ok
        hotdogTestOK = snapshot.ok
        if snapshot.ok {
            testMessage = GL("hotd0g 可用，已列出 \(snapshot.count) 个 App 容器。")
        } else if snapshot.status.contains("4097") || !hotdogIdentityProblem.isEmpty {
            testMessage = GL("hotd0g 不可用：多开/签名不认，系统切断了连接（4097）。不是功能坏了；系统开关请用 Bundle ID 与签名标识一致的那一份打开，其它功能走 worse_query 照常。也可以点下方选择“我的 iPhone”文件夹试书签路径，但签名对不上时书签也救不了。")
        } else {
            testMessage = GL("hotd0g 测试失败：\(snapshot.status.isEmpty ? hotdogStatus : snapshot.status)")
        }
        await refresh()
        testing = false
    }

    func diagnosticsSummary() -> String {
        [
            GL("系统：\(system)（\(build)）"),
            GL("访问方式：\(displayRoute(route))"),
            "worse_query：\(worseQueryText)；App Group：\(appGroup.isEmpty ? GL("无") : appGroup)",
            GL("hotd0g：载体\(hotdogCarrier ? GL("已就绪") : GL("未就绪"))；\(hotdogStatus)"),
            "",
            GL("访问层日志："),
            log.isEmpty ? GL("（暂无）") : log
        ].joined(separator: "\n")
    }
}

struct SandboxAccessSection: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @StateObject private var state = SandboxAccessModel()

    var body: some View {
        Group {
        Section(GL("跨应用访问")) {
            Picker(GL("访问方式"), selection: Binding(
                get: { state.route },
                set: { value in Task { await state.selectRoute(value) } }
            )) {
                ForEach(state.routeOptions) { option in
                    Text(LocalizedStringKey(option.title)).tag(option.id)
                }
            }
            Text(state.summary).font(.footnote).foregroundStyle(.secondary)
            LabeledContent("worse_query", value: state.worseQueryText)
            LabeledContent("App Groups", value: state.appGroupText)
            if !state.groups.isEmpty {
                Text(state.groups.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
            LabeledContent("hotd0g", value: state.carrierText)
                .foregroundStyle(state.carrierReady ? Color.green : (state.hotdogIdentityProblem.isEmpty && state.hotdogTestOK != false ? Color.secondary : Color.orange))
            if !state.hotdogIdentityProblem.isEmpty {
                Text(state.hotdogIdentityProblem)
                    .font(.footnote).foregroundStyle(.orange)
            }
        }

        Section(GL("hotd0g 本地载体")) {
            Button {
                state.showFolderPicker = true
            } label: {
                Label(GL("选择“我的 iPhone”中的文件夹…"), systemImage: "folder.badge.plus")
            }
            .disabled(state.testing)
            Button {
                Task { await state.testHotdog() }
            } label: {
                Label(state.testing ? GL("正在测试 hotd0g…") : GL("测试 hotd0g"), systemImage: "bolt.horizontal.circle")
            }
            .disabled(state.testing)
            if state.testing { ProgressView() }
            if !state.testMessage.isEmpty {
                Text(state.testMessage)
                    .font(.footnote)
                    .foregroundStyle(state.testFailed ? .orange : .green)
            }
            Text(GL("iOS 18 和 iOS 27 上的 hotd0g 通常需要 FileProvider 书签；iCloud 云盘开启时一般会自动找到，关闭时请选择一次“我的 iPhone”里的文件夹。这里只保存系统书签，不会读取、复制或修改所选文件夹。"))
                .font(.footnote).foregroundStyle(.secondary)
        }

        Section {
            DisclosureGroup(GL("访问诊断日志"), isExpanded: $state.showLogs) {
                ScrollView {
                    Text(state.log.isEmpty ? GL("还没有访问日志。") : state.log)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 220)
                Button {
                    UIPasteboard.general.string = state.diagnosticsSummary()
                } label: {
                    Label(GL("复制诊断信息"), systemImage: "doc.on.doc")
                }
            }
            Text(GL("系统 \(state.system)（\(state.build)）"))
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        }
        .task { await state.refresh() }
        .sheet(isPresented: $state.showFolderPicker) {
            DocumentFolderPicker(
                onPick: { url in
                    state.showFolderPicker = false
                    Task { await state.setCarrier(url) }
                },
                onCancel: { state.showFolderPicker = false }
            ).ignoresSafeArea()
        }
    }
}

struct DocumentFolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) } else { onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
