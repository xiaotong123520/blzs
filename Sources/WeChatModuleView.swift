import SwiftUI

private let weChatGreen = GlassStyle.weChatGreen

struct WeChatModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: WeChatAppModel
    @State private var showLog = false
    @State private var showConnection = false

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                hero
                if let error = model.error {
                    GlassNotice(message: error, isError: true)
                } else if !model.message.isEmpty {
                    GlassNotice(message: model.message, isError: false)
                }
                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(model.activity).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.horizontal, 4)
                }
                accountCard
                if model.current != nil {
                    featureCard(.liquidGlass)
                    featureCard(.duoSearch)
                }
                usageCard
                footer
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: weChatGreen))
        .navigationTitle("WeChat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .weChat, selectedAccount: model.selectedDirectory, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }
                    .accessibilityLabel(GL("WeChat 操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测 WeChat"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("WeChat 日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            NativeAppIcon(name: "WeChatNativeIcon", size: 82)
                .shadow(color: weChatGreen.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("WeChat 液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("按账号缓存开启，随时恢复原始设置"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                previewItem(GL("微信"), symbol: "bubble.left.and.bubble.right.fill", selected: true)
                previewItem(GL("通讯录"), symbol: "person.crop.rectangle", selected: false)
                previewItem(GL("发现"), symbol: "safari", selected: false)
                previewItem(GL("我"), symbol: "person", selected: false)
            }
            .padding(6).frame(maxWidth: 300)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
            .shadow(color: weChatGreen.opacity(0.09), radius: 18, y: 8)
            .accessibilityLabel(GL("WeChat 液态玻璃底栏示意"))
        }.frame(maxWidth: .infinity).padding(.vertical, 16)
    }

    private func previewItem(_ title: String, symbol: String, selected: Bool) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium))
            Text(title).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(selected ? weChatGreen : Color.primary.opacity(0.8))
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(selected ? weChatGreen.opacity(0.1) : .clear, in: Capsule())
    }

    private var accountCard: some View {
        GlassCard {
            sectionHeading(GL("账号缓存"), subtitle: GL("每份缓存分别管理"), symbol: "person.crop.circle.fill")
            if model.accounts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text(model.busy ? GL("正在识别账号缓存") : GL("还没有找到微信账号缓存"))
                        .font(.subheadline.weight(.medium))
                    Text(GL("先登录微信并进入首页，再退出微信后刷新。"))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                ForEach(Array(model.accounts.enumerated()), id: \.element.id) { index, account in
                    Button { model.selectedDirectory = account.id } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle().fill(weChatGreen.opacity(0.11)).frame(width: 42, height: 42)
                                Image(systemName: "person.fill").font(.system(size: 18)).foregroundStyle(weChatGreen)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(GL("账号缓存 \(index + 1)")).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                Text(account.cacheIdentifier).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(account.error.isEmpty ? (account.enabled ? GL("已开启") : GL("未开启")) : GL("读取失败"))
                                .font(.caption).foregroundStyle(account.enabled ? .green : .secondary)
                            Image(systemName: model.selectedDirectory == account.id ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(model.selectedDirectory == account.id ? weChatGreen : .secondary.opacity(0.4))
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(model.busy)
                }.id(languageSettings.locale.identifier)
                Text(GL("以本地缓存目录区分账号，短标识不代表微信号。"))
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                if let account = model.current, !account.error.isEmpty {
                    Text(account.error).font(.footnote).foregroundStyle(.orange)
                }
            }
        }
    }

    private func featureCard(_ feature: WeChatFeature) -> some View {
        let state = model.current?.features[feature] ?? WeChatFeatureState()
        return GlassCard {
            HStack(spacing: 12) {
                Image(systemName: feature == .liquidGlass ? "sparkles" : "magnifyingglass")
                    .font(.title3).foregroundStyle(weChatGreen)
                VStack(alignment: .leading, spacing: 4) {
                    Text(feature.title).font(.headline)
                    Text(feature == .liquidGlass ? GL("悬浮标签栏与玻璃控件") : GL("独立的搜索页样式选项"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle(feature.title, isOn: Binding(get: { state.enabled }, set: { enabled in
                    Task { await model.setEnabled(feature, enabled) }
                })).labelsHidden().disabled(model.busy || !state.readable)
            }
            if feature == .duoSearch {
                Text(GL("此项受微信的设备适配限制，直板机可能没有变化；无需开启它来配合液态玻璃。"))
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            }
            if !state.error.isEmpty { Text(state.error).font(.footnote).foregroundStyle(.orange) }
            if state.canRestore {
                Divider().padding(.vertical, 2)
                Button { Task { await model.restoreOriginal(feature) } } label: {
                    Label(GL("恢复修改前的设置"), systemImage: "arrow.uturn.backward")
                        .font(.footnote).frame(maxWidth: .infinity)
                }.buttonStyle(.borderless).disabled(model.busy || !state.readable)
            }
        }
    }

    private var usageCard: some View {
        GlassCard {
            Label(GL("重新打开微信即可生效"), systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline.weight(.medium))
            Text(GL("开启前先从后台完全退出微信。关闭开关时，会优先恢复修改前的状态；若没有原始记录，则写入关闭值。切换微信账号后，请为对应缓存单独设置。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button { showConnection = true } label: {
                Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
            }
            Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }.padding(.top, 4)
    }

    private func sectionHeading(_ title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(weChatGreen)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.bottom, 5)
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定微信账号缓存")) {
                    TextField(GL("粘贴完整的 mmexpt 目录路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text(GL("请选择账号的 mmexpt 文件夹，其中应有 exptappkey.cache 和 exptappitem.cache。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(GL("使用这个目录")) {
                        showConnection = false
                        Task { await model.refresh(useManualPath: true) }
                    }.disabled(model.busy || model.manualPath.isEmpty)
                    if !model.selectedDirectory.isEmpty {
                        Text(model.selectedDirectory).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("每次写入前备份原文件，并按账号保存开关的原始状态。WeChat 的备份与 QQ 分开存放。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(WeChatGlassBackupRoot()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Section(GL("适配说明")) {
                    Text(GL("沿用 WCDuoGlass 的微信 8.0.81 实验缓存格式。其他版本会先验证文件结构，再决定能否写入。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Link(GL("WCDuoGlass 上游项目"), destination: URL(string: "https://github.com/PIE-xu/WCDuoGlass")!)
                }
            }.navigationTitle(GL("WeChat 连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
