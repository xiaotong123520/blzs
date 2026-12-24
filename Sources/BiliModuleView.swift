import SwiftUI

struct BiliModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: BiliAppModel
    @State private var showingConnection = false
    @State private var showingLog = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                GlassFeatureHero(icon: model.iconName, title: model.iconName == "BiliIntlNativeIcon" ? GL("bilibili 液态玻璃") : GL("哔哩哔哩 液态玻璃"),
                                 subtitle: model.iconName == "BiliIntlNativeIcon" ? GL("国际版专属的四项悬浮底栏") : GL("熟悉的内容，轻盈的悬浮底栏"), tint: model.tint,
                                 tags: [GL("自动识别机型"), GL("手动开启")],
                                 items: model.previewItems)
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) { ProgressView(); Text(GL("正在读取与校验配置")).font(.subheadline).foregroundStyle(.secondary); Spacer() }
                        .padding(.horizontal, 4)
                }
                GlassCard {
                    GlassFeatureHeading(title: GL("液态玻璃"), subtitle: GL("当前安装独立生效"), symbol: "sparkles", tint: model.tint)
                    GlassFeatureStatus(title: model.snapshot == nil ? GL("等待检测") : model.snapshot!.enabled ? GL("底栏已准备就绪") : GL("使用经典底栏"),
                                       detail: GL("自动检测只读，切换开关后才写入"), ready: model.snapshot?.enabled == true, tint: model.tint)
                    Divider().padding(.vertical, 3)
                    Toggle(isOn: Binding(get: { model.snapshot?.enabled == true }, set: { value in
                        Task { await model.setEnabled(value) }
                    })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃底栏")).font(.headline)
                            Text(GL("同时开启灰度与本机适配")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!model.canOperate)
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复原始设置"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || model.snapshot?.canRestore != true).padding(.top, 5)
                }
                GlassCard {
                    GlassFeatureHeading(title: GL("设备适配"), subtitle: GL("自动获取运行本工具的 iPhone"), symbol: "iphone", tint: model.tint)
                    GlassFeatureStatus(title: model.device.isEmpty ? GL("等待识别") : model.device,
                                       detail: model.snapshot?.modelAllowed == true ? GL("本机已加入适配名单") : GL("开启时只追加本机，保留原有机型"),
                                       ready: model.snapshot?.modelAllowed == true, tint: model.tint)
                }
                GlassCard {
                    Label(GL("使用说明"), systemImage: "info.circle").font(.headline)
                    Text(GL("操作前请从后台完全退出对应 B 站。完成后重新打开 B 站。首次设置会自动备份，原始设置可随时恢复；实际外观还取决于系统与客户端。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VStack(spacing: 10) {
                    Button { showingConnection = true } label: { Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote) }
                        .disabled(model.busy)
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: model.tint))
        .navigationTitle(GLText(model.title)).navigationBarTitleDisplayMode(.inline)
        .task { if model.snapshot == nil { await model.refresh() } }
        .refreshable { await model.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: model.bundle == "com.bilibili.inter" ? .biliInternational : .bili, operationLog: model.log + "\n" + model.error), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingLog = true } label: { Image(systemName: "text.alignleft") }
                    .accessibilityLabel(GL("操作日志"))
            }
        }
        .sheet(isPresented: $showingConnection) {
            NavigationStack {
                Form {
                    SandboxAccessSection()
                    Section(GL("手动指定数据目录")) {
                        TextField(GL("对应 B 站的数据容器路径"), text: $model.manualPath, axis: .vertical)
                            .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(GL("使用这个目录")) {
                            showingConnection = false
                            Task { await model.refresh(useManualPath: true) }
                        }.disabled(model.busy || model.manualPath.isEmpty)
                        if let state = model.snapshot { Text(state.container).font(.caption.monospaced()).textSelection(.enabled) }
                    }
                    Section(GL("备份与恢复")) {
                        Text(GL("每次写入前保存原文件，首次原始设置按国内版／国际版及安装目录分别保存。恢复只处理两个灰度字段及本工具固定的版本号，保留其他配置的后续变化。"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(GL("开启时固定两层配置版本为 999999，关闭和恢复会解除本工具的版本固定。可能影响后续灰度更新。")).font(.footnote).foregroundStyle(.secondary)
                        Text(BiliGlassStore().backupRoot.path).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }.navigationTitle(GL("连接设置"))
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showingConnection = false } } }
            }
        }
        .sheet(isPresented: $showingLog) { ModuleLogSheet(title: GL("操作日志"), log: model.log) }
    }
}
