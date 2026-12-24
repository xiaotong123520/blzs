import SwiftUI

struct TikTokModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: TikTokAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let tint = TikTokAppModel.tint
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                GlassFeatureHero(icon: "TikTokNativeIcon", title: GL("TikTok 液态玻璃"), subtitle: GL("让短视频底栏轻盈悬浮"), tint: tint,
                                 tags: [GL("适配 48.2.0"), GL("支持非全面屏")],
                                 items: [(GL("首页"), "house.fill"), (GL("好友"), "person.2"), (GL("发布"), "plus.rectangle.fill"), (GL("消息"), "bubble.left.and.bubble.right"), (GL("我"), "person.crop.circle")])
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) { ProgressView(); Text(GL("正在读取与校验配置")).font(.subheadline).foregroundStyle(.secondary); Spacer() }.padding(.horizontal, 4)
                }
                GlassCard {
                    GlassFeatureHeading(title: GL("液态玻璃"), subtitle: GL("同步底栏与启动配置"), symbol: "sparkles", tint: tint)
                    GlassFeatureStatus(title: model.snapshot == nil ? GL("等待检测") : model.snapshot!.enabled ? GL("底栏配置已开启") : GL("底栏配置未就绪"),
                                       detail: GL("检测只读，点击开关后才写入"), ready: model.snapshot?.enabled == true, tint: tint)
                    Divider().padding(.vertical, 3)
                    Toggle(isOn: Binding(get: { model.snapshot?.enabled == true }, set: { value in Task { await model.setEnabled(value) } })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃底栏")).font(.headline)
                            Text(GL("同时允许非全面屏设备使用")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!model.canOperate)
                    Divider().padding(.vertical, 3)
                    Toggle(isOn: Binding(get: { model.snapshot?.antiReset == true }, set: { value in Task { await model.setAntiReset(value) } })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("防还原")).font(.headline)
                            Text(GL("冻结启动快照，其中其他实验也会暂停更新")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!model.canOperate || (model.snapshot?.enabled != true && model.snapshot?.antiReset != true))
                        .accessibilityIdentifier("tiktok.antiReset")
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复原始设置"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || (model.snapshot?.canRestore != true && model.snapshot?.antiReset != true)).padding(.top, 5)
                }
                GlassCard {
                    GlassFeatureHeading(title: GL("配置状态"), subtitle: GL("独立检查启动开关与缓存状态"), symbol: "square.stack.3d.up.fill", tint: tint)
                    GlassFeatureStatus(title: model.snapshot?.cacheMode == .cleared ? GL("启动配置已就绪") : model.snapshot?.cacheReady == true ? GL("缓存已同步") : GL("缓存待核对"),
                                       detail: GL("保留其他实验，写入前自动备份"), ready: model.snapshot?.cacheReady == true, tint: tint)
                    if model.snapshot?.enabled == true && model.snapshot?.cacheReady == false && model.snapshot?.cacheMode == .indexed {
                        Button { Task { await model.setEnabled(true) } } label: {
                            Label(GL("同步底栏配置"), systemImage: "arrow.triangle.2.circlepath").font(.footnote).frame(maxWidth: .infinity)
                        }.buttonStyle(.borderless).disabled(!model.canOperate)
                    }
                }
                GlassCard {
                    Label(GL("操作前，请从后台完全退出 TikTok"), systemImage: "rectangle.portrait.and.arrow.right").font(.subheadline.weight(.medium))
                    Text(GL("完成后重新打开 TikTok。方案已在 SE2、TikTok 48.2.0 冷启动验证，实际外观依客户端与系统而定。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    Button { showConnection = true } label: { Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote) }.disabled(model.busy)
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: tint)).navigationTitle("TikTok").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .tikTok, operationLog: model.log + "\n" + model.error), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) { Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("操作日志")) }
            ToolbarItem(placement: .topBarTrailing) { Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }.disabled(model.busy).accessibilityLabel(GL("重新检测")) }
        }
        .task { await model.refresh() }.refreshable { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("操作日志"), log: model.log) }
        .sheet(isPresented: $showConnection) {
            NavigationStack {
                Form {
                    SandboxAccessSection()
                    Section(GL("手动指定 TikTok 数据目录")) {
                        TextField(GL("对应 TikTok 的数据容器路径"), text: $model.manualPath, axis: .vertical)
                            .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }.disabled(model.busy || model.manualPath.isEmpty)
                        if let state = model.snapshot { Text(state.container).font(.caption.monospaced()).textSelection(.enabled) }
                    }
                    Section(GL("原始设置与备份")) {
                        Text(GL("同步启动快照、设置缓存、Libra 缓存和有效 chunk。零索引辅助文件保留原样。恢复时删除防还原触发器，并还原两个目标键。"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(TikTokGlassStore().backupRoot.path).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }.navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
            }
        }
    }
}
