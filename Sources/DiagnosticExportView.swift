import SwiftUI
import UniformTypeIdentifiers

private enum DiagnosticSampleMode: String {
    case live
    case exportedCopy
}

struct DiagnosticExportButton: View {
    let request: DiagnosticRequest
    var disabled = false
    @State private var destination: DiagnosticRequest?
    @Environment(\.locale) private var locale

    var body: some View {
        Button { destination = request } label: { Image(systemName: "doc.zipper") }
            .disabled(disabled)
            .accessibilityLabel(Text("导出诊断文件"))
            .accessibilityIdentifier("diagnosticExportButton")
            .sheet(item: $destination) { selection in DiagnosticExportView(request: selection) }
    }
}

struct DiagnosticExportView: View {
    let request: DiagnosticRequest
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var targetVersion = ""
    @State private var targetBuild = ""
    @State private var includeSamples = false
    @State private var sampleMode = DiagnosticSampleMode.live
    @State private var sampleDirectory: URL?
    @State private var showFilePicker = false
    @State private var busy = false
    @State private var cancelRequested = false
    @State private var result: DiagnosticExport?
    @State private var failure: DiagnosticExportProblem?
    @State private var wasCancelled = false
    @State private var exportTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(GL("名称"), value: request.app.title)
                    TextField(GL("目标 App 版本（选填）"), text: $targetVersion)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(GL("构建号（选填）"), text: $targetBuild)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: { Text(GL("即使检测失败，也可导出设备信息、脱敏操作日志和访问日志。")) }
                .disabled(busy)
                Section {
                    Toggle(GL("附带配置样本"), isOn: $includeSamples)
                        .onChange(of: includeSamples) { _, _ in resetOutcome() }
                    if includeSamples {
                        Picker(GL("配置来源"), selection: $sampleMode) {
                            Text(GL("直接读取目标 App")).tag(DiagnosticSampleMode.live)
                            Text(GL("已导出的配置副本")).tag(DiagnosticSampleMode.exportedCopy)
                        }
                        .onChange(of: sampleMode) { _, _ in resetOutcome() }
                        if sampleMode == .live {
                            Text(GL("复用现有跨应用访问方式只读扫描目标 App 的配置，无需先导出副本。访问失败时仍生成报告并记录提示。"))
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Button { showFilePicker = true } label: {
                                Label(sampleDirectory == nil ? GL("选择已导出的配置文件夹") : GL("重新选择配置文件夹"), systemImage: "folder")
                            }
                            if sampleDirectory != nil { Label(GL("已选择文件夹"), systemImage: "checkmark.circle") }
                            Text(GL("可通过系统文件选择器选择配置副本，例如用 WQ Files 等工具已导出的文件夹。Instagram 可选择账号 .data 或 mobileconfig 文件夹；其他 App 选择包含 Documents、Library 的根目录。"))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text(GL("配置样本可能包含账号相关信息，无法保证完全脱敏。请先退出目标 App，检查导出内容后仅私下发送给维护者。不会自动上传或修改配置。"))
                }
                .disabled(busy)
                Section {
                    if busy {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(GL("正在导出诊断…")).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .accessibilityIdentifier("diagnosticExportProgress")
                        Button(role: .cancel) { cancelExport() } label: {
                            Label(cancelRequested ? GL("正在取消…") : GL("取消"), systemImage: "xmark.circle")
                        }
                        .disabled(cancelRequested)
                        .accessibilityIdentifier("cancelDiagnosticExport")
                    } else {
                        Button { startExport() } label: {
                            Label(GL("一键导出诊断"), systemImage: "doc.zipper")
                        }
                        .disabled(includeSamples && sampleMode == .exportedCopy && sampleDirectory == nil)
                        .accessibilityIdentifier("generateDiagnosticArchive")
                    }
                    if let result {
                        ShareLink(item: result.url) { Label(GL("分享诊断 ZIP"), systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("shareDiagnosticArchive")
                        Text(GL("诊断包已生成，包含 \(result.sampleCount) 个配置样本，\(result.issueCount) 项收集提示。缺少文件时仍会保留可用报告。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if wasCancelled {
                        Label(GL("已取消导出，未生成新的诊断包。"), systemImage: "xmark.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("diagnosticExportCancelled")
                    }
                    if let failure {
                        Label(GLText(failure.messageKey), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                            .accessibilityIdentifier("diagnosticExportFailed")
                    }
                }
            }
            .navigationTitle(GL("导出诊断文件"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { dismiss() } } }
            .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.folder]) { selection in
                switch selection {
                case .success(let url):
                    sampleDirectory = url
                    resetOutcome()
                case .failure(let error):
                    let problem = DiagnosticExportProblem.classify(error, fallback: .access)
                    if problem != .cancelled {
                        result = nil
                        wasCancelled = false
                        failure = problem
                    }
                }
            }
            .onChange(of: targetVersion) { _, _ in resetOutcome() }
            .onChange(of: targetBuild) { _, _ in resetOutcome() }
            .onDisappear { exportTask?.cancel() }
        }
        .environment(\.locale, languageSettings.locale)
    }

    @MainActor
    private func startExport() {
        guard !busy else { return }
        resetOutcome()
        cancelRequested = false
        busy = true
        let exportRequest = DiagnosticRequest(app: request.app, selectedAccount: request.selectedAccount,
                                              operationLog: request.operationLog, includeSamples: includeSamples)
        let useLiveSamples = includeSamples && sampleMode == .live
        let selected = includeSamples && sampleMode == .exportedCopy ? sampleDirectory : nil
        let version = String(targetVersion.prefix(64)), build = String(targetBuild.prefix(64))
        exportTask = Task { @MainActor in
            let scoped = selected?.startAccessingSecurityScopedResource() ?? false
            defer {
                if scoped { selected?.stopAccessingSecurityScopedResource() }
                busy = false
                cancelRequested = false
                exportTask = nil
            }
            let reply = await GlassWorker.shared.run { () -> Result<DiagnosticExport, Error> in
                do {
                    try Task.checkCancellation()
                    let context = DiagnosticContext.current(targetVersion: version, targetBuild: build, accessLog: GlassSandboxDiagnosticText())
                    if useLiveSamples {
                        return .success(try DiagnosticExporter.export(exportRequest, context: context, liveSampleProvider: {
                            try DiagnosticLiveAccess.lease(for: exportRequest.app, selectedAccount: exportRequest.selectedAccount)
                        }))
                    }
                    return .success(try DiagnosticExporter.export(exportRequest, context: context, sampleDirectory: selected))
                } catch { return .failure(error) }
            }
            if Task.isCancelled || cancelRequested {
                if case .success(let archive) = reply { try? FileManager.default.removeItem(at: archive.url) }
                if cancelRequested {
                    resetOutcome()
                    wasCancelled = true
                }
                return
            }
            switch reply {
            case .success(let archive): result = archive
            case .failure(let error): failure = DiagnosticExportProblem.classify(error)
            }
        }
    }

    @MainActor
    private func cancelExport() {
        guard busy, !cancelRequested else { return }
        cancelRequested = true
        exportTask?.cancel()
    }

    @MainActor
    private func resetOutcome() {
        result = nil
        failure = nil
        wasCancelled = false
    }
}

struct DiagnosticAppPicker: View {
    @Environment(\.locale) private var locale
    @State private var selected: DiagnosticRequest?

    var body: some View {
        List(DiagnosticApp.allCases, id: \.self) { app in
            Button { selected = DiagnosticRequest(app: app) } label: {
                HStack {
                    Text(verbatim: app.title)
                    Spacer()
                    Image(systemName: "doc.zipper")
                }
            }
            .accessibilityIdentifier("diagnosticApp_" + app.rawValue)
        }
        .navigationTitle(Text("导出诊断文件"))
        .sheet(item: $selected) { request in DiagnosticExportView(request: request) }
    }
}
