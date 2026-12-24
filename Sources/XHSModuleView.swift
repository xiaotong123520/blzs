//
//  XHSModuleView.swift
//  玻璃助手 —— 小红书模块界面（开关 + 备份/还原 + 状态说明）
//
//  数据层移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later），
//  界面按基底 GlassAssistant（GPL-3.0）淘宝模块模式编写；图标按 Bundle ID 在线拉取（RemoteAppIcon，符号仅作占位回退）。
//  本文件按 GPL-3.0-or-later 发布。
//

import SwiftUI

struct XHSModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: XHSAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 1, green: 0.15, blue: 0.25)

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
                            Text(GL("液态玻璃")).font(.headline)
                            Text(model.container.isEmpty ? GL("等待识别小红书配置") : GL("当前安装的本地配置"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden()
                            .disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Picker(GL("模式"), selection: $model.mode) {
                        Text(GL("直板优化版")).tag(1)
                        Text(GL("全局版")).tag(0)
                    }.pickerStyle(.segmented)
                        .disabled(!model.canOperate)
                        .padding(.vertical, 4)
                    Text(GL("切换模式后重新打开开关即可按新模式写入。"))
                        .font(.caption).foregroundStyle(.secondary)
                    Divider().padding(.vertical, 3)
                    Text(GL("同时写入配置中心 JSON 与 MMKV：主开关 ios_liquid_glass_enable、折叠机型数组 ios_device_foldable_arr 与各页面适配键。文件保持可读写不锁定（锁定会导致小红书加载 MMKV 失败）。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    if !model.statusText.isEmpty {
                        Text(model.statusText)
                            .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    }
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复小红书原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("需要 iOS 27.1+"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("小红书底栏玻璃路径要求 iOS 27.1 且判定为折叠屏；本模块写入机型前缀让判定命中。直板优化版保留首页/底栏/消息/我的/直播玻璃，关闭笔记/搜索/视频等 Duo 布局；全局版打开全部已识别开关。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                GlassCard {
                    Label(GL("完全退出小红书后再操作"), systemImage: "info.circle")
                        .font(.subheadline.weight(.medium))
                    Text(GL("写入前请彻底退出小红书（后台也划掉），并先打开当前版本一次。服务端同步可能写回配置，若被冲掉可重新开启；建议断网写入。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前小红书 \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 GlassForSlabs · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("小红书")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("小红书操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测小红书"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("小红书日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            RemoteAppIcon(bundleID: "com.xingin.discover", size: 82, placeholderSymbol: "book.pages.fill", tint: accent)
                .shadow(color: accent.opacity(0.12), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("小红书液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("让笔记底栏轻盈悬浮")).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                previewItem(GL("首页"), symbol: "house.fill", selected: true)
                previewItem(GL("市集"), symbol: "bag", selected: false)
                previewItem(GL("发布"), symbol: "plus.circle", selected: false)
                previewItem(GL("消息"), symbol: "bubble.left", selected: false)
                previewItem(GL("我"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("小红书液态玻璃底栏示意"))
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
                Section(GL("手动指定小红书数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的小红书容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                }
            }.navigationTitle(GL("小红书连接")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
