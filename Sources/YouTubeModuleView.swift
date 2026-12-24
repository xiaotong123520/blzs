//
//  YouTubeModuleView.swift
//  玻璃助手 —— YouTube模块界面（开关 + 备份/还原 + 状态说明）
//
//  数据层移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later），
//  界面按基底 GlassAssistant（GPL-3.0）淘宝模块模式编写；图标按 Bundle ID 在线拉取（RemoteAppIcon，符号仅作占位回退）。
//  本文件按 GPL-3.0-or-later 发布。
//

import SwiftUI

struct YouTubeModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: YouTubeAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 1, green: 0.05, blue: 0.05)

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
                            Text(GL("液态玻璃效果")).font(.headline)
                            Text(model.container.isEmpty ? GL("等待识别YouTube配置") : GL("当前安装的本地配置"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃效果"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden()
                            .disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Divider().padding(.vertical, 3)
                    Text(GL("改写冷配置 [coldConfigGroup]data（Library/Application Support/com.youtube.AppScoped.BlobStore/）中 experimentFlags 的两个实验标志：0x2ba0165 enableLiquidGlassEffect 与 0x2ba0166 liquidGlassEffectStyle（开启写 true + clear 风格 2，关闭写 false + 0）。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    if !model.statusText.isEmpty {
                        Text(model.statusText)
                            .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    }
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复YouTube原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("生效范围"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("作用于播放器控制栏、迷你播放器等毛玻璃组件；首页底部导航是自绘模糊，不读取这两个标志。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                GlassCard {
                    Label(GL("完全退出 YouTube 后再操作"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("请先打开 YouTube 一次生成冷配置，再完全退出后开启。服务端下发新冷配置时可能覆盖本地改动，可重新开启。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前YouTube \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 GlassForSlabs · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("YouTube")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("YouTube操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测YouTube"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("YouTube日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            RemoteAppIcon(bundleID: "com.google.ios.youtube", size: 82, placeholderSymbol: "play.rectangle.fill", tint: accent)
                .shadow(color: accent.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("YouTube液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("为播放器组件开启玻璃效果")).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                previewItem(GL("首页"), symbol: "house.fill", selected: true)
                previewItem(GL("Shorts"), symbol: "play.square", selected: false)
                previewItem(GL("订阅"), symbol: "rectangle.stack", selected: false)
                previewItem(GL("媒体库"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("YouTube液态玻璃底栏示意"))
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
                Section(GL("手动指定YouTube数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的YouTube容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                }
            }.navigationTitle(GL("YouTube连接")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
