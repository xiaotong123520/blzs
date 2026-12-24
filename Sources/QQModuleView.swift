import SwiftUI

private let qqBlue = Color(red: 0.03, green: 0.57, blue: 0.95)

struct QQModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: QQAppModel
    @State private var showLog = false
    @State private var showConnection = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
                VStack(spacing: 20) {
                    hero
                    if let error = model.error {
                        notice(error, symbol: "exclamationmark.circle.fill", color: .orange)
                    } else if !model.message.isEmpty {
                        notice(model.message, symbol: "checkmark.circle.fill", color: .green)
                    }
                    if model.busy {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(model.activity).font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                        }.padding(.horizontal, 4)
                    }
                    accountCard
                    cacheCard
                    usageCard
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
            .background(background)
            .navigationTitle("QQ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .qq, selectedAccount: model.selectedAccount, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLog = true } label: { Image(systemName: "text.alignleft") }
                        .accessibilityLabel(GL("操作日志"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.busy).accessibilityLabel(GL("重新检测"))
                }
            }
            .refreshable { await model.refresh() }
            .task { await model.refresh() }
            .sheet(isPresented: $showLog) { logSheet }
            .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var background: some View {
        ZStack(alignment: .topTrailing) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [qqBlue.opacity(scheme == .dark ? 0.16 : 0.12), .clear], startPoint: .topLeading, endPoint: .center)
            Circle().fill(qqBlue.opacity(0.09)).frame(width: 260, height: 260).blur(radius: 65).offset(x: 100, y: -50)
        }.ignoresSafeArea()
    }
    private var hero: some View {
        VStack(spacing: 14) {
            NativeAppIcon(name: "QQNativeIcon", size: 82)
                .shadow(color: qqBlue.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("QQ 液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("按账号开启，缺失图标自动补齐"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                chip(GL("适配 QQ 9.3.90"), symbol: "checkmark.seal")
                chip(GL("已有资源不覆盖"), symbol: "square.stack.3d.up")
            }
            previewBar.padding(.top, 2)
        }.frame(maxWidth: .infinity).padding(.vertical, 16)
    }
    private var previewBar: some View {
        HStack(spacing: 0) {
            previewItem(GL("消息"), symbol: "bubble.left.fill", selected: true)
            previewItem(GL("联系人"), symbol: "person.crop.circle", selected: false)
            previewItem(GL("动态"), symbol: "sparkles", selected: false)
        }
        .padding(6).frame(maxWidth: 290)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
        .shadow(color: qqBlue.opacity(0.09), radius: 18, y: 8)
        .accessibilityLabel(GL("液态玻璃底栏示意"))
    }
    private func previewItem(_ title: String, symbol: String, selected: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium))
            Text(title).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(selected ? qqBlue : Color.primary.opacity(0.8))
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(selected ? qqBlue.opacity(0.1) : .clear, in: Capsule())
    }
    private var accountCard: some View {
        GlassCard {
            sectionHeading(GL("账号"), subtitle: GL("每个 QQ 号分别生效"), symbol: "person.crop.circle.fill")
            if model.accounts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text(model.busy ? GL("正在识别已登录账号") : GL("还没有找到 QQ 账号"))
                        .font(.subheadline.weight(.medium))
                    Text(GL("先在 QQ 登录一次，再点右上角刷新。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                ForEach(model.accounts) { account in
                    Button { model.selectedAccount = account.uin } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(qqBlue.opacity(0.11)).frame(width: 42, height: 42)
                                Image(systemName: "person.fill").font(.system(size: 18)).foregroundStyle(qqBlue)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(account.uin).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(.primary)
                                Text(account.stateText).font(.caption).foregroundStyle(account.enabled ? .green : .secondary)
                            }
                            Spacer()
                            Image(systemName: model.selectedAccount == account.uin ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(model.selectedAccount == account.uin ? qqBlue : .secondary.opacity(0.4))
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(model.busy)
                }.id(languageSettings.locale.identifier)
                Divider().padding(.vertical, 3)
                if let account = model.current {
                    if !account.error.isEmpty { Text(account.error).font(.footnote).foregroundStyle(.orange) }
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃")).font(.headline)
                            Text(account.enabled ? GL("这个账号已准备就绪") : GL("同时开启底栏和系统开关样式"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃"), isOn: Binding(get: { account.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden().disabled(!model.canOperate)
                    }.padding(.vertical, 5)
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复这个账号的原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !account.canRestore).padding(.top, 5)
                }
            }
        }
    }
    private var cacheCard: some View {
        GlassCard {
            sectionHeading(GL("图标资源"), subtitle: GL("只补缺失项，保留已有文件"), symbol: "square.stack.3d.up.fill")
            HStack(spacing: 14) {
                Image(systemName: model.cacheComplete ? "checkmark.circle.fill" : "square.and.arrow.down")
                    .font(.system(size: 31)).foregroundStyle(model.cacheComplete ? .green : qqBlue)
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.cacheComplete ? GL("资源完整") : model.cacheKnown ? GL("缺失 \(model.cacheMissing) 个文件") : GL("等待检查"))
                        .font(.headline)
                    Text(model.cacheKnown ? GL("\(model.cacheTotal - model.cacheMissing) / \(model.cacheTotal) · 默认与夜间主题") : GL("检测后会自动补齐缺失的动画资源"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(.vertical, 8)
            Button { Task { await model.repairCache() } } label: {
                Label(GL("检查并补齐缺失资源"), systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
            }.buttonStyle(.bordered).disabled(model.busy || model.container.isEmpty)
        }
    }
    private var usageCard: some View {
        GlassCard {
            Label(GL("操作前，请从后台完全退出 QQ"), systemImage: "rectangle.portrait.and.arrow.right")
                .font(.subheadline.weight(.medium))
            Text(GL("完成后重新打开 QQ，使用普通模式和默认主题。更换账号时，回到这里为对应 QQ 号单独开启。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
        }
    }
    private var footer: some View {
        VStack(spacing: 10) {
            if !model.version.isEmpty { Text(GL("当前 QQ \(model.version)")).font(.caption).foregroundStyle(.secondary) }
            Button { showConnection = true } label: {
                Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
            }
            Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }.padding(.top, 4)
    }
    private func chip(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary).padding(.horizontal, 9).padding(.vertical, 6)
            .background(.thinMaterial, in: Capsule())
    }
    private func sectionHeading(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(qqBlue)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.bottom, 5)
    }
    private func notice(_ message: String, symbol: String, color: Color) -> some View {
        Label(message, systemImage: symbol)
            .font(.footnote).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
    }
    private var logSheet: some View {
        NavigationStack {
            ScrollView {
                Text(model.log.isEmpty ? GL("还没有操作日志。") : model.log)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }.navigationTitle(GL("操作日志")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button(GL("完成")) { showLog = false } }
                    ToolbarItem(placement: .topBarTrailing) { ShareLink(item: model.log) { Image(systemName: "square.and.arrow.up") } }
                }
        }
    }
    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定 QQ 数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                    if !model.container.isEmpty { Text(model.container).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("每次配置写入前保存原文件；恢复原始设置时只还原本工具管理的三个开关，不覆盖其他配置项。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(QQGlassBackupRoot()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Section(GL("开源许可")) {
                    Link("WCDuoGlass", destination: URL(string: "https://github.com/PIE-xu/WCDuoGlass")!)
                    Link(GL("WQ Files · hotd0g 接入参考"), destination: URL(string: "https://github.com/kolbicz/WQFiles")!)
                    Text(GL("本工具基于 WCDuoGlass 修改，以 GPL-3.0-or-later 提供源码。worse_query 原样保留；hotd0g 接入适配自 WQ Files。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(GL("图标动画资源来自 QQ 9.3.90.610，仅用于本地缓存恢复。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}

struct GlassCard<Content: View>: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ViewBuilder var content: Content
    private var card: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        // iOS 26 原生 Liquid Glass；低版本回退毛玻璃材质，保证可编译可运行。
        // 通用卡片内含开关/按钮，用 .regular 不加 interactive，避免拦截内部触摸；
        // interactive 版见 NeteaseStyleGlassCard 预览卡。
        if #available(iOS 26.0, *) {
            card.glassEffect(.regular, in: .rect(cornerRadius: 25))
                .shadow(color: Color.black.opacity(0.025), radius: 18, y: 5)
        } else {
            card.background(Color(.secondarySystemGroupedBackground).opacity(0.94),
                            in: RoundedRectangle(cornerRadius: 25))
                .overlay(RoundedRectangle(cornerRadius: 25).stroke(.white.opacity(0.25), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.025), radius: 18, y: 5)
        }
    }
}

/// Tong 给的 iOS 26 原生 Liquid Glass 示例整合：interactive 玻璃卡 +
/// GlassEffectContainer 玻璃按钮组（播放控制样式），低版本回退材质/普通按钮。
struct NeteaseStyleGlassCard: View {
    var title: String = "晚风寄语"
    var subtitle: String = "毛玻璃效果已适配 · 侧边栏与悬浮窗正常"
    @State private var playing = false
    @State private var track = 1
    var body: some View {
        let content = VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            Text(GL("液态玻璃预览 · 第 \(track) 首\(playing ? " · 播放中" : "")"))
                .font(.caption).foregroundStyle(.secondary)
            controls
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        }
    }
    @ViewBuilder private var controls: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer {
                HStack(spacing: 12) {
                    Button(GL("上一首")) { track = max(1, track - 1) }.buttonStyle(.glass)
                    Button(playing ? GL("暂停") : GL("播放")) { playing.toggle() }.buttonStyle(.glassProminent)
                    Button(GL("下一首")) { track += 1 }.buttonStyle(.glass)
                }
            }
        } else {
            HStack(spacing: 12) {
                Button(GL("上一首")) { track = max(1, track - 1) }.buttonStyle(.bordered)
                Button(playing ? GL("暂停") : GL("播放")) { playing.toggle() }.buttonStyle(.borderedProminent)
                Button(GL("下一首")) { track += 1 }.buttonStyle(.bordered)
            }
        }
    }
}
