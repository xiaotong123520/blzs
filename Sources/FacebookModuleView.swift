import SwiftUI

struct FacebookModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: FacebookAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let tint = FacebookAppModel.tint

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                GlassFeatureHero(icon: "FacebookNativeIcon", title: GL("Facebook 液态玻璃"),
                                 subtitle: GL("开启系统原生玻璃底栏"), tint: tint,
                                 tags: [GL("已验证 591.0.0"), GL("共享配置")],
                                 items: [(GL("首页"), "house.fill"), (GL("视频"), "play.rectangle"), (GL("好友"), "person.2"), (GL("通知"), "bell"), (GL("菜单"), "line.3.horizontal")])
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(GL("正在读取与校验 Facebook 配置")).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 4)
                }
                settingsCard
                GlassCard {
                    Label(GL("操作前，请从后台完全退出 Facebook"), systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.subheadline.weight(.medium))
                    Text(GL("完成后重新打开 Facebook。设置作用于这份安装的全部账号，开关显示本地覆盖状态。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Divider()
                    Label(GL("带 Home 键设备存在额外限制"), systemImage: "iphone.gen1")
                        .font(.subheadline.weight(.medium))
                    Text(GL("SE2 实测仍需进程内模拟全面屏设备，才能显示玻璃底栏。此开关写入灰度后，Facebook 仍会自行判断设备是否支持。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }.disabled(model.busy)
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: tint)).navigationTitle("Facebook").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .facebook, operationLog: model.log + "\n" + model.error), disabled: model.busy)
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
            GlassFeatureHeading(title: GL("原生液态玻璃"), subtitle: GL("作用于全部账号"), symbol: "square.stack.3d.up.fill", tint: tint)
            if let snapshot = model.snapshot {
                Toggle(isOn: Binding(get: { snapshot.enabled }, set: { value in Task { await model.setEnabled(value) } })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(GL("系统原生底栏")).font(.headline)
                        Text(GL("开启原生 UITabBar 玻璃样式")).font(.caption).foregroundStyle(.secondary)
                    }
                }.disabled(!model.canOperate).accessibilityIdentifier("facebook.nativeGlass")
                Text(snapshot.status).font(.caption).foregroundStyle(.secondary)
                Button { Task { await model.restoreOriginal() } } label: {
                    Label(GL("恢复修改前的底栏覆盖"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                }.buttonStyle(.borderless).disabled(!model.canOperate || !snapshot.canRestore)
                    .accessibilityIdentifier("facebook.restore").padding(.top, 5)
            } else {
                Text(model.busy ? GL("正在识别共享配置") : GL("等待检测 Facebook 配置"))
                    .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
            }
        }
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定 Facebook 共享目录")) {
                    TextField(GL("Shared/AppGroup 下的容器根目录"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(GL("选择包含 mobileconfig 的 Facebook 共享容器。通常可自动识别，无需填写 UUID。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(GL("使用这个目录")) {
                        showConnection = false
                        Task { await model.refresh(useManualPath: true) }
                    }.disabled(model.busy || model.manualPath.isEmpty)
                    if let state = model.snapshot { Text(state.container).font(.caption.monospaced()).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("仅合并 mc_overrides.json 中组 80843 的参数 0、139。每次修改前备份，恢复时还原首次操作前的这两项，并保留其他灰度的当前值。原先没有文件且恢复后为空时，删除工具创建的文件。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(FacebookGlassStore().backupRoot.path).font(.caption.monospaced()).textSelection(.enabled)
                }
            }.navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
