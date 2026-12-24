import SwiftUI

struct TaobaoModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: TaobaoAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 1, green: 0.31, blue: 0)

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
                            Text(GL("系统底栏")).font(.headline)
                            Text(model.container.isEmpty ? GL("等待识别淘宝配置") : GL("当前安装的界面灰度"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("系统底栏"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden()
                            .disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Divider().padding(.vertical, 3)
                    Text(GL("写入界面配置和启动缓存里的同一组字符串。此设置作用于当前淘宝安装，不区分登录账号。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复淘宝原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("画出玻璃底栏需要 iOS 27"), systemImage: "iphone")
                        .font(.subheadline.weight(.medium))
                    Text(GL("已解除 App 版本限制，文件格式检查保持开启。文件只决定是否使用系统底栏；实际样式仍取决于淘宝与系统的适配。助手本身继续支持 iOS 26。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                GlassCard {
                    Label(GL("完全退出淘宝后再操作"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.medium))
                    Text(GL("设置完成后重新打开淘宝。淘宝如果用服务器配置覆盖这两份文件，本地改动会被冲掉。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前淘宝 \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("淘宝")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .taobao, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("淘宝操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测淘宝"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("淘宝日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            NativeAppIcon(name: "TaobaoNativeIcon", size: 82)
                .shadow(color: accent.opacity(0.15), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("淘宝液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("改用系统底栏，而不是自绘底栏")).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                previewItem(GL("首页"), symbol: "house.fill", selected: true)
                previewItem(GL("视频"), symbol: "play.rectangle", selected: false)
                previewItem(GL("消息"), symbol: "bubble.left", selected: false)
                previewItem(GL("购物车"), symbol: "cart", selected: false)
                previewItem(GL("我的"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("淘宝液态玻璃底栏示意"))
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
                Section(GL("手动指定淘宝数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的淘宝容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                }
            }.navigationTitle(GL("淘宝连接")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
