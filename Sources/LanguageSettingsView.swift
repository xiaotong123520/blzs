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
