import SwiftUI

struct JDModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: JDAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 0.91, green: 0.12, blue: 0.20)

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
                            Text(model.container.isEmpty ? GL("等待识别京东配置") : GL("当前京东安装的导航样式"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden()
                            .disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Divider().padding(.vertical, 3)
                    Text(GL("同时准备主题、玻璃灰度和启动配置，并锁住灰度文件，避免京东下次打开时写回去。此设置作用于当前京东安装，不区分登录账号。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复京东原始设置"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("完全退出京东后再操作"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.medium))
                    Text(GL("设置完成后重新打开京东。关闭或恢复原始设置时会解开锁定。京东如果先清掉文件保护再写入，锁定就挡不住。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前京东 \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("京东")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .jd, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("京东操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测京东"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("京东日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            NativeAppIcon(name: "JDNativeIcon", size: 82)
                .shadow(color: accent.opacity(0.15), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("京东液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("熟悉的入口，轻盈的悬浮底栏")).font(.subheadline).foregroundStyle(.secondary)
            }
            Label(GL("已在 SE2 · iOS 26.0.1 验收"), systemImage: "checkmark.seal")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7).background(.thinMaterial, in: Capsule())
            HStack(spacing: 0) {
                previewItem(GL("首页"), symbol: "house.fill", selected: true)
                previewItem(GL("逛"), symbol: "sparkle", selected: false)
                previewItem(GL("消息"), symbol: "bubble.left", selected: false)
                previewItem(GL("购物车"), symbol: "cart", selected: false)
                previewItem(GL("我的"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("京东液态玻璃底栏示意"))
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
                Section(GL("手动指定京东数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的京东容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                    if !model.container.isEmpty { Text(model.container).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                }
                Section(GL("原始设置与备份")) {
                    Text(GL("只修改导航与玻璃相关配置，写入前保存三份原文件。恢复时只还原目标字段，保留其他配置的后续变化。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(JDGlassBackupRoot()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
                Section(GL("适配说明")) {
                    Text(GL("已解除 App 版本限制。启动配置使用京东数据目录中的当前版本号，无需访问安装目录。开启后灰度文件和它所在目录会被标成不可改。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(GL("京东还检查系统是否达到 iOS 26，以及自身设备性能分档。SE2 的当前分档允许开启，其他设备仍由京东运行时判断。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle(GL("京东连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
