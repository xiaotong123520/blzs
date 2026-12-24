import SwiftUI

struct MessengerModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: MessengerAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let tint = MessengerAppModel.tint

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                GlassFeatureHero(icon: "", title: GL("Messenger 液态玻璃"),
                                 subtitle: GL("管理浮动底栏交互覆盖"), tint: tint,
                                 tags: [GL("本地灰度覆盖"), GL("共享配置")],
                                 items: [(GL("聊天"), "bubble.left.and.bubble.right"), (GL("好友"), "person.2"), (GL("菜单"), "line.3.horizontal")],
                                 bundleID: MessengerGlassStore.bundle)
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(GL("正在读取与校验 Messenger 配置")).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 4)
                }
                settingsCard
                GlassCard {
                    Label(GL("操作前，请从后台完全退出 Messenger"), systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.subheadline.weight(.medium))
                    Text(GL("完成后重新打开 Messenger。设置作用于这份安装的全部账号，开关显示本地覆盖状态。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Divider()
                    Text(GL("SE2 实测可写入覆盖，客户端仍使用自绘底栏，尚未确认外观变化。"))
                        .font(.footnote).foregroundStyle(.secondary)

                }
                VStack(spacing: 10) {
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }.disabled(model.busy)
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: tint)).navigationTitle("Messenger").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .messenger, operationLog: model.log + "\n" + model.error), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测"))
            }
        }
        .task { await model.refresh() }.refreshable { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("操作日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }

    private var settingsCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("液态玻璃"), subtitle: GL("作用于全部账号"), symbol: "square.stack.3d.up.fill", tint: tint)
            if let snapshot = model.snapshot {
                Toggle(isOn: Binding(get: { snapshot.enabled }, set: { value in Task { await model.setEnabled(value) } })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(GL("浮动底栏交互")).font(.headline)
                        Text(GL("仅修改浮动底栏交互参数")).font(.caption).foregroundStyle(.secondary)
                    }
                }.disabled(!model.canOperate).accessibilityIdentifier("facebook.nativeGlass")
                Text(snapshot.status).font(.caption).foregroundStyle(.secondary)
                Button { Task { await model.restoreOriginal() } } label: {
                    Label(GL("恢复修改前的底栏覆盖"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                }.buttonStyle(.borderless).disabled(!model.canOperate || !snapshot.canRestore)
                    .accessibilityIdentifier("facebook.restore").padding(.top, 5)
            } else {
                Text(model.busy ? GL("正在识别共享配置") : GL("等待检测 Messenger 配置"))
                    .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
            }
        }
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定 Messenger 共享目录")) {
                    TextField(GL("Shared/AppGroup 下的容器根目录"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(GL("选择包含 mobileconfig 的 Messenger 共享容器。通常可自动识别，无需填写 UUID。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(GL("使用这个目录")) {
                        showConnection = false
                        Task { await model.refresh(useManualPath: true) }
                    }.disabled(model.busy || model.manualPath.isEmpty)
                    if let state = model.snapshot { Text(state.container).font(.caption.monospaced()).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("仅合并 mc_overrides.json 中组 102680 的参数 176。每次修改前备份，恢复时还原首次操作前的这一项，并保留其他灰度的当前值。原先没有文件且恢复后为空时，删除工具创建的文件。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(MessengerGlassStore().backupRoot.path).font(.caption.monospaced()).textSelection(.enabled)
                }
            }.navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
