//
//  WeComModuleView.swift
//  玻璃助手 —— 企业微信模块界面（开关 + 备份/还原 + 状态说明）
//
//  数据层移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later），
//  界面按基底 GlassAssistant（GPL-3.0）淘宝模块模式编写；图标按 Bundle ID 在线拉取（RemoteAppIcon，符号仅作占位回退）。
//  本文件按 GPL-3.0-or-later 发布。
//

import SwiftUI

struct WeComModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: WeComAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 0.05, green: 0.45, blue: 0.95)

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
                GlassCard {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(GL("液态玻璃（Solarium）")).font(.headline)
                            Text(model.container.isEmpty ? GL("等待识别企业微信配置") : GL("当前安装的本地配置"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃（Solarium）"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden()
                            .disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Divider().padding(.vertical, 3)
                    Text(GL("向 Documents/MMappedKV/mmkv.default 末尾追加 WWKLegacyUIKitAppearanceForceEnabled：开启写 -1（关闭旧外观回退），关闭写 1（强制回退）。追加式日志，不覆盖企业微信后来写入的其他配置。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    if !model.statusText.isEmpty {
                        Text(model.statusText)
                            .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    }
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复企业微信原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("机制说明"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("企业微信已用新 SDK 编译，系统默认渲染液态玻璃，但非折叠屏会被内部兼容逻辑回退旧外观；本开关关掉该回退。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                GlassCard {
                    Label(GL("完全退出企业微信后再操作"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("企业微信运行中会拒绝写入，请先从多任务界面上滑完全退出，设置后重新打开。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前企业微信 \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 GlassForSlabs · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("企业微信")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("企业微信操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测企业微信"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("企业微信日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            RemoteAppIcon(bundleID: "com.tencent.ww", size: 82, placeholderSymbol: "briefcase.fill", tint: accent)
                .shadow(color: accent.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("企业微信液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("关闭旧外观回退，保留系统玻璃")).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                previewItem(GL("消息"), symbol: "bubble.left.fill", selected: true)
                previewItem(GL("邮件"), symbol: "envelope", selected: false)
                previewItem(GL("文档"), symbol: "doc", selected: false)
                previewItem(GL("工作台"), symbol: "square.grid.2x2", selected: false)
                previewItem(GL("我"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("企业微信液态玻璃底栏示意"))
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
    private var connectionSheet: some View {
        NavigationStack {
            Form {
                SandboxAccessSection()
                Section(GL("手动指定企业微信数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的企业微信容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                }
            }.navigationTitle(GL("企业微信连接")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
