import SwiftUI

struct WeiboModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var model: WeiboAppModel
    @State private var showLog = false
    @State private var showConnection = false
    private let accent = Color(red: 0.98, green: 0.35, blue: 0.12)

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
                            Text(GL("液态玻璃底栏")).font(.headline)
                            Text(model.container.isEmpty ? GL("等待识别微博实验") : GL("全局和 \(model.accounts) 个账号的实验缓存"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(GL("液态玻璃底栏"), isOn: Binding(get: { model.enabled }, set: { value in
                            Task { await model.setEnabled(value) }
                        })).labelsHidden().disabled(!model.canOperate)
                    }.padding(.vertical, 6)
                    Divider().padding(.vertical, 3)
                    Text(GL("写入底栏、详情搜索和详情高度三个实验，并锁住 AB 缓存，避免微博下次打开时写回去。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Button { Task { await model.restoreOriginal() } } label: {
                        Label(GL("恢复微博原始实验"), systemImage: "arrow.uturn.backward")
                            .font(.footnote).frame(maxWidth: .infinity)
                    }.buttonStyle(.borderless).disabled(!model.canOperate || !model.canRestore).padding(.top, 8)
                }
                GlassCard {
                    Label(GL("完全退出微博后再操作"), systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.medium))
                    Text(GL("设置完成后重新打开微博。关闭或恢复时会解开锁定。微博如果先清掉文件保护，锁定就挡不住。账号不在服务端灰度里时，本地实验不一定画出玻璃。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                VStack(spacing: 10) {
                    if !model.version.isEmpty { Text(GL("当前微博 \(model.version)")).font(.caption).foregroundStyle(.secondary) }
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("作者 QQ1828848182 · github.com/QQ1828848182/WBDuoGlass · GPL-3.0 · 作者 Tong · 微信 CintaLt"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: accent))
        .navigationTitle(GL("微博")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                DiagnosticExportButton(request: DiagnosticRequest(app: .weibo, operationLog: model.log + "\n" + (model.error ?? "")), disabled: model.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }.accessibilityLabel(GL("微博操作日志"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.busy).accessibilityLabel(GL("重新检测微博"))
            }
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("微博日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }
    private var hero: some View {
        VStack(spacing: 14) {
            NativeAppIcon(name: "WeiboNativeIcon", size: 82)
                .shadow(color: accent.opacity(0.15), radius: 18, y: 8)
            VStack(spacing: 6) {
                Text(GL("微博液态玻璃")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(GL("沿用熟悉的底栏，打开实验缓存")).font(.subheadline).foregroundStyle(.secondary)
            }
            Label(GL("作者 QQ1828848182 · WBDuoGlass"), systemImage: "info.circle")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7).background(.thinMaterial, in: Capsule())
            HStack(spacing: 0) {
                previewItem(GL("首页"), symbol: "house.fill", selected: true)
                previewItem(GL("视频"), symbol: "play.rectangle", selected: false)
                previewItem(GL("发现"), symbol: "safari", selected: false)
                previewItem(GL("消息"), symbol: "bubble.left", selected: false)
                previewItem(GL("我"), symbol: "person", selected: false)
            }.padding(6).frame(maxWidth: 310)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
                .shadow(color: accent.opacity(0.08), radius: 18, y: 8)
                .accessibilityLabel(GL("微博液态玻璃底栏示意"))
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
                Section(GL("手动指定微博数据目录")) {
                    TextField(GL("粘贴从 WQ Files 复制的微博容器路径"), text: $model.manualPath, axis: .vertical)
                        .font(.footnote).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(GL("使用这个目录")) { showConnection = false; Task { await model.refresh(useManualPath: true) } }
                        .disabled(model.busy || model.manualPath.isEmpty)
                    if !model.container.isEmpty { Text(model.container).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                }
                Section(GL("来源与备份")) {
                    Text(GL("实验键和文件位置来自作者 QQ1828848182 的仓库 https://github.com/QQ1828848182/WBDuoGlass ，许可证 GPL-3.0，提交 bf63d63。本工具只用已有的容器发现和授权接口。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(GL("开启后锁定 WBAB2 实验文件。恢复只还原这三个实验，保留其他配置的后续变化。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(WeiboGlassBackupRoot()).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }.navigationTitle(GL("微博连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}
