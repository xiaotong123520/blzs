import SwiftUI

struct InstagramModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: InstagramAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let tint = InstagramAppModel.tint

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                GlassFeatureHero(icon: "InstagramNativeIcon", title: GL("Instagram 液态玻璃"), subtitle: GL("为每个账号开启玻璃悬浮底栏"), tint: tint,
                                 tags: [GL("已验证 459.1.0"), GL("支持非全面屏")],
                                 items: [(GL("首页"), "house.fill"), (GL("短片"), "play.rectangle"), (GL("消息"), "paperplane"), (GL("搜索"), "magnifyingglass"), (GL("我"), "person.crop.circle")])
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(GL("正在读取与校验账号配置")).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 4)
                }
                accountCard
                GlassCard {
                    Label(GL("操作前，请从后台完全退出 Instagram"), systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.subheadline.weight(.medium))
                    Text(GL("完成后重新打开 Instagram。默认使用系统原生样式 2，也可选择 Instagram 样式 1。每个账号单独设置，本地覆盖优先于服务端缓存。"))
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
        .background(GlassBackground(tint: tint)).navigationTitle("Instagram").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .instagram, selectedAccount: model.selectedAccount, operationLog: model.log + "\n" + model.error), disabled: model.busy)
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

    private var accountCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("账号"), subtitle: GL("每个账号分别生效"), symbol: "person.crop.circle.fill", tint: tint)
            if let snapshot = model.snapshot {
                ForEach(snapshot.accounts) { account in
                    Button { model.selectedAccount = account.id } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(tint)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(GL("账号 \(account.id)")).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text(account.stateText).font(.caption).foregroundStyle(account.enabled ? .green : .secondary)
                            }
                            Spacer()
                            Image(systemName: model.selectedAccount == account.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(model.selectedAccount == account.id ? tint : .secondary)
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(model.busy)
                }.id(languageSettings.locale.identifier)
                if let account = model.current {
                    Divider().padding(.vertical, 3)
                    if !account.error.isEmpty { Text(account.error).font(.footnote).foregroundStyle(.orange) }
                    Picker(GL("开启样式"), selection: Binding(get: { model.selectedStyle }, set: { style in
                        Task { await model.selectStyle(style) }
                    })) {
                        ForEach(InstagramGlassStyle.allCases) { style in Text(style.title).tag(style) }.id(languageSettings.locale.identifier)
                    }.pickerStyle(.menu).disabled(!model.canOperate)
                    Toggle(isOn: Binding(get: { account.enabled }, set: { value in Task { await model.setEnabled(value) } })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃底栏")).font(.headline)
                            Text(GL("单项本地覆盖，按账号生效")).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!model.canOperate)
                    Text(account.overrideValue == nil ? GL("当前跟随灰度配置") : GL("已设置本地底栏覆盖"))
                        .font(.caption).foregroundStyle(.secondary)
                    if !account.table.isEmpty { Text(GL("当前配置表 \(account.table)")).font(.caption).foregroundStyle(.secondary) }
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复这个账号修改前的覆盖"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !account.canRestore).padding(.top, 5)
                }
            } else {
                Text(model.busy ? GL("正在识别已登录账号") : GL("等待检测 Instagram 账号"))
                    .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18)
            }
        }
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定 Instagram 共享目录")) {
                    TextField(GL("Shared/AppGroup 下的容器根目录"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(GL("选择包含 Documents/mobileconfig 的 Instagram 共享容器。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(GL("使用这个目录")) {
                        showConnection = false
                        Task { await model.refresh(useManualPath: true) }
                    }.disabled(model.busy || model.manualPath.isEmpty)
                    if let snapshot = model.snapshot { Text(snapshot.container).font(.caption.monospaced()).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("只合并 mc_overrides.json 中的底栏参数，默认样式 2，样式 1 可选。每次写入前备份，恢复时还原修改前的底栏覆盖，并保留其他灰度的新值。首次操作前没有覆盖文件且恢复后内容为空时，会删除工具创建的文件。旧版的主表备份继续保留。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(InstagramGlassStore().backupRoot.path).font(.caption.monospaced()).textSelection(.enabled)
                }
            }.navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
