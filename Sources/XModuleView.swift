import SwiftUI

struct XModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: XAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color.primary

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                hero
                if let error = model.error { GlassNotice(message: error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(model.activity).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 4)
                }
                accountCard
                GlassCard {
                    Label(GL("重新打开 X 即可生效"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.medium))
                    Text(GL("操作前请从后台完全退出 X。为其他账号预设后，切换到该账号，再回助手检查并补齐本地设置，然后重新启动 X。恢复原始设置会保留其他灰度项。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Text(GL("Highlight selected tab 默认关闭，可在 X 的“设置和隐私 → 外观”中开启。助手补齐配置时会保留已记录的高光选择。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前 X \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle("X").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .x, selectedAccount: model.selectedAccount, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("X 操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测 X"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("X 日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            XBrandIcon(size: 82)
                .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("X 液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("按账号开启，重新启动后保留"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Label(GL("已在 SE2 · iOS 26.0.1 验证文件方案"), systemImage: "checkmark.seal")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7).background(.thinMaterial, in: Capsule())
            HStack(spacing: 0) {
                previewItem(GL("主页"), symbol: "house.fill", selected: true)
                previewItem(GL("探索"), symbol: "magnifyingglass", selected: false)
                previewItem("Grok", symbol: "sparkle", selected: false)
                previewItem(GL("通知"), symbol: "bell", selected: false)
                previewItem(GL("聊天"), symbol: "bubble.left", selected: false)
            }.padding(6).frame(maxWidth: 300)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.07), radius: 18, y: 8)
                .accessibilityLabel(GL("X 液态玻璃底栏示意"))
        }.frame(maxWidth: .infinity).padding(.vertical, 16)
    }
    private func previewItem(_ title: String, symbol: String, selected: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium))
            Text(title).font(.system(size: 9, weight: .semibold))
        }.foregroundStyle(selected ? accent : Color.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(selected ? accent.opacity(0.09) : .clear, in: Capsule())
    }
    private var accountCard: some View {
        GlassCard {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.fill").foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(GL("账号")).font(.headline)
                    Text(GL("液态玻璃与滑动高亮按账号设置")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.bottom, 5)
            if model.accounts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text(model.busy ? GL("正在识别 X 账号") : GL("还没有找到 X 账号")).font(.subheadline.weight(.medium))
                    Text(GL("先在 X 登录一次，再点右上角刷新。")).font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                ForEach(model.accounts) { account in
                    Button { model.selectedAccount = account.id } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(accent.opacity(0.07)).frame(width: 42, height: 42)
                                Image(systemName: "person.fill").font(.system(size: 18)).foregroundStyle(accent)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(account.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                Text(account.readable ? account.detail : GL("暂不可读取"))
                                    .font(.caption).foregroundStyle(account.enabled ? .green : .secondary)
                            }
                            Spacer()
                            Image(systemName: account.id == model.selectedAccount ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(account.id == model.selectedAccount ? accent : .secondary.opacity(0.4))
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(model.busy)
                }.id(languageSettings.locale.identifier)
                Divider().padding(.vertical, 3)
                if let account = model.current {
                    if !account.error.isEmpty { Text(account.error).font(.footnote).foregroundStyle(.orange) }
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃")).font(.headline)
                            Text(account.active ? GL("为当前登录账号设置") : GL("为这个账号预先设置"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃"), isOn: Binding(get: { account.enabled }, set: { enabled in
                            Task { await model.setEnabled(enabled) }
                        }))
                        .labelsHidden()
                        // 独立设置开关颜色，避免深色模式的白色主色与白色滑块混在一起。
                        .tint(GlassStyle.qqBlue)
                        .disabled(!model.canOperate)
                    }.padding(.vertical, 5)
                    if account.enabled && (!account.configurationReady || !account.localSettingsReady) {
                        Button { Task { await model.setEnabled(true) } } label: {
                            Label(account.configurationReady ? GL("同步启动设置") : GL("补齐液态玻璃配置"), systemImage: "sparkles").font(.footnote).frame(maxWidth: .infinity)
                        }.buttonStyle(.borderless).disabled(!model.canOperate)
                    }
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复这个账号的原始设置"), systemImage: "arrow.uturn.backward").font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !account.canRestore).padding(.top, 5)
                }
            }
        }
    }
    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定 X 数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的 X 容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                    if !model.container.isEmpty { Text(model.container).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("管理七个液态玻璃布尔灰度及原有兼容字符串，包含快捷发帖、回复、缩放、滚动和官方高光入口。仅为当前登录账号同步本地设置；关闭与恢复按字段还原，保留其他配置的后续变化。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(XGlassBackupRoot()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Section(GL("适配说明")) {
                    Text(GL("已适配 X 12.53（Build 29）的七项液态玻璃灰度。实际效果取决于 X 版本与系统支持，官方高光开关可在 X 的外观设置中管理。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(GL("本工具通过修改配置文件持久开启，日常运行 X 无需注入。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle(GL("X 连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
