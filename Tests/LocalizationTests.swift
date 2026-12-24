import Foundation

@main
struct LocalizationTests {
    @MainActor
    static func main() throws {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: GlassLocalization.preferenceKey)
        defer {
            if let previous { defaults.set(previous, forKey: GlassLocalization.preferenceKey) }
            else { defaults.removeObject(forKey: GlassLocalization.preferenceKey) }
        }
        defaults.removeObject(forKey: GlassLocalization.preferenceKey)
        let settings = AppLanguageSettings.shared
        precondition(settings.selection == "system")
        for code in GlassLocalization.supportedLanguages {
            settings.select(code)
            precondition(settings.selection == code)
            precondition(settings.locale.identifier == code)
            precondition(defaults.string(forKey: GlassLocalization.preferenceKey) == code)
        }
        settings.select("unsupported")
        precondition(settings.selection == "ko")
        settings.select("system")
        precondition(settings.selection == "system")
        precondition(settings.locale == GlassLocalization.locale)
        defaults.set("ja", forKey: GlassLocalization.preferenceKey)
        settings.synchronize()
        precondition(settings.selection == "ja" && settings.locale.identifier == "ja")
        print("默认跟随系统、手动选择、偏好保存与外部变更同步测试通过")
        let samples = [("zh-CN", "zh-Hans"), ("zh-SG", "zh-Hans"), ("zh-TW", "zh-Hant"),
                       ("zh-HK", "zh-Hant"), ("en-GB", "en"), ("ja-JP", "ja"), ("ko-KR", "ko"), ("fr-FR", "en")]
        for (preference, expected) in samples {
            precondition(GlassLocalization.resolvedLanguage(selection: "system", preferredLanguages: [preference]) == expected, preference)
            precondition(GlassLocalization.resolvedLanguage(selection: "ko", preferredLanguages: [preference]) == "ko")
        }
        precondition(GlassLocalization.resolvedLanguage(selection: "invalid", preferredLanguages: ["ja"]) == "ja")
        precondition(GlassLocalization.resolvedLanguage(selection: "system", preferredLanguages: ["fr", "ko"]) == "ko")
        let titles = ["zh-Hans": "设置", "zh-Hant": "設定", "en": "Settings", "ja": "設定", "ko": "설정"]
        let counts = ["zh-Hans": "12 个应用", "zh-Hant": "12 個 App", "en": "12 apps", "ja": "12個のアプリ", "ko": "앱 12개"]
        var originalKeys: Set<String>?
        for language in GlassLocalization.supportedLanguages {
            defaults.set(language, forKey: GlassLocalization.preferenceKey)
            precondition(GlassLocalization.languageCode == language)
            precondition(GL("设置") == titles[language])
            precondition(GL("\(12) 个应用") == counts[language])
            precondition(GL("Untranslated 100% \(7)") == "Untranslated 100% 7")
            precondition(GL("Untranslated \("50% %@")") == "Untranslated 50% %@")
            precondition(GLText("unknown.key") == "unknown.key")
            let path = GlassLocalization.bundle.path(forResource: "Localizable", ofType: "strings")!
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let table = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
            precondition(table["玻璃助手 %1$@ · 基于 WCDuoGlass"] != nil)
            precondition(GL("玻璃助手 \("2.0.0") · 基于 WCDuoGlass").contains("2.0.0"))
            let keys = Set(table.keys)
            if let originalKeys { precondition(keys == originalKeys) }
            else { originalKeys = keys }
            precondition(table.values.allSatisfy { !$0.isEmpty })
            print("\(language) · \(keys.count) 条资源，语言匹配、切换与插值测试通过")
        }
    }
}
