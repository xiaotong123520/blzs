import SwiftUI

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


/// 清理缓存：图标缓存 + 热更新配置缓存 + 网络缓存 + 临时文件。不动备份与设置。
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
        AppIconCache.shared.clear()
        URLCache.shared.removeAllCachedResponses()
        let fm = FileManager.default
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? fm.removeItem(at: caches.appendingPathComponent("remote-config.json"))
        }
        if let files = try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil) {
            files.forEach { try? fm.removeItem(at: $0) }
        }
        done = GL("缓存已清理")
        refreshSize()
    }
}
