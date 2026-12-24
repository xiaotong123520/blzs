import SwiftUI
import UIKit

// 圣诞主题应用图标：酒红底戴帽备用图标，可切换；自动模式节日窗口（默认 12-24 至 12-26）内自动换上，12-26 后自动换回默认。
enum ChristmasAppIcon {
    static let alternateName = "AppIconChristmas"
    static let modeKey = "christmasIconMode" // auto / default / christmas
    static func apply(ui: RemoteConfig.UIConfig?) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let mode = UserDefaults.standard.string(forKey: modeKey) ?? "auto"
        let wantChristmas: Bool
        switch mode {
        case "christmas": wantChristmas = true
        case "default": wantChristmas = false
        default: wantChristmas = FestivalWindow.isActive(ui)
        }
        let target: String? = wantChristmas ? alternateName : nil
        guard UIApplication.shared.alternateIconName != target else { return }
        UIApplication.shared.setAlternateIconName(target) { _ in }
    }
}

struct ChristmasIconSection: View {
    @AppStorage(ChristmasAppIcon.modeKey) private var mode = "auto"
    var body: some View {
        Section(GL("应用图标")) {
            HStack(spacing: 14) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(LinearGradient(colors: [Color(red: 0.58, green: 0.06, blue: 0.13),
                                                      Color(red: 0.30, green: 0.02, blue: 0.07)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 58, height: 58)
                    ChristmasHatView(size: 34).offset(x: 8, y: -10)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(GL("圣诞主题图标")).font(.subheadline.weight(.semibold))
                    Text(GL("酒红底戴圣诞帽。自动模式在节日窗口内换上，12 月 26 日后自动换回默认。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Picker(GL("图标模式"), selection: $mode) {
                Text(GL("跟随节日（自动）")).tag("auto")
                Text(GL("圣诞主题")).tag("christmas")
                Text(GL("默认图标")).tag("default")
            }
            .pickerStyle(.inline)
            .onChange(of: mode) { _, _ in ChristmasAppIcon.apply(ui: HotUpdateStore.shared.ui) }
        }
    }
}

struct LanguageSettingsView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @Environment(\.dismiss) private var dismiss
    private let choices = ["system", "zh-Hans", "zh-Hant", "en", "ja", "ko"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(GL("语言"), selection: Binding(get: { languageSettings.selection }, set: { languageSettings.select($0) })) {
                        ForEach(choices, id: \.self) { code in
                            if code == "system" {
                                Text("跟随系统").tag(code)
                            } else {
                                Text(verbatim: title(for: code)).tag(code)
                            }
                        }.id(languageSettings.locale.identifier)
                    }
                    .pickerStyle(.inline)
                    .accessibilityIdentifier("appLanguagePicker")
                } footer: {
                    Text(GL("默认跟随系统语言。手动选择后立即生效，并在下次启动时保留。"))
                }
                ChristmasIconSection()
                ClearCacheSection()
                Section {
                    NavigationLink {
                        DiagnosticAppPicker()
                    } label: {
                        Label(GL("导出诊断文件"), systemImage: "doc.zipper")
                    }
                    .accessibilityIdentifier("allAppDiagnostics")
                    LabeledContent(GL("关于"), value: GL("玻璃助手"))
                }
            }
            .navigationTitle(GL("设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { dismiss() } }
            }
        }
        .environment(\.locale, languageSettings.locale)
    }

    private func title(for code: String) -> String {
        switch code {
        case "zh-Hans": return "简体中文"
        case "zh-Hant": return "繁體中文"
        case "en": return "English"
        case "ja": return "日本語"
        case "ko": return "한국어"
        default: return GL("跟随系统")
        }
    }
}


/// 清理缓存：图标缓存（内存+磁盘+已显示）+ 热更新配置缓存（内存+磁盘）
/// + 网络缓存 + 临时文件。不动 Documents/Backups 备份与设置。
struct ClearCacheSection: View {
    @State private var sizeText = ""
    @State private var confirm = false
    @State private var done = ""
    var body: some View {
        Section(GL("缓存")) {
            LabeledContent(GL("图标缓存"), value: sizeText)
            Button(role: .destructive) { confirm = true } label: {
                Label(GL("清理缓存"), systemImage: "trash")
            }
            if !done.isEmpty { Text(done).font(.footnote).foregroundStyle(.secondary) }
            Text(GL("清理真实图标缓存、热更新配置缓存与临时文件；备份和设置不删。图标下次打开自动重新加载。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { refreshSize() }
        .confirmationDialog(GL("清理缓存？"), isPresented: $confirm, titleVisibility: .visible) {
            Button(GL("清理"), role: .destructive) { clear() }
            Button(GL("取消"), role: .cancel) {}
        }
    }
    private func refreshSize() {
        sizeText = ByteCountFormatter.string(fromByteCount: AppIconCache.shared.cacheBytes, countStyle: .file)
    }
    private func clear() {
        // 内存配置先清（config=nil 立即回退默认），再清图标内存/磁盘/已显示；
        // 两者在途请求均以代次作废，不会回填。备份（Documents/Backups）不碰。
        HotUpdateStore.shared.clearCachedConfig()
        AppIconCache.shared.clear()
        URLCache.shared.removeAllCachedResponses()
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) {
            files.forEach { try? fm.removeItem(at: $0) }
        }
        done = GL("缓存已清理")
        refreshSize()
    }
}
