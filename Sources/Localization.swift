import Foundation

/// SwiftUI 和后台任务共用同一份语言选择，缺少资源时回退到原始文案。
enum GlassLocalization {
    static let preferenceKey = "GlassAppLanguage"
    static let supportedLanguages = ["zh-Hans", "zh-Hant", "en", "ja", "ko"]
    private static let bundles: [String: Bundle] = Dictionary(uniqueKeysWithValues: supportedLanguages.compactMap { code in
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"), let bundle = Bundle(path: path) else { return nil }
        return (code, bundle)
    })

    static func resolvedLanguage(selection: String, preferredLanguages: [String]) -> String {
        if supportedLanguages.contains(selection) { return selection }
        return Bundle.preferredLocalizations(from: supportedLanguages, forPreferences: preferredLanguages + ["en"]).first ?? "en"
    }

    static var languageCode: String {
        resolvedLanguage(selection: UserDefaults.standard.string(forKey: preferenceKey) ?? "system",
                         preferredLanguages: Locale.preferredLanguages)
    }
    static var locale: Locale { Locale(identifier: languageCode) }
    static var bundle: Bundle { bundles[languageCode] ?? Bundle.main }

    static func text(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }
}

/// 为插值生成带位置的格式参数，译文可调整参数顺序。
struct GlassLocalizedString: ExpressibleByStringLiteral, ExpressibleByStringInterpolation {
    let key: String
    let arguments: [String]
    init(stringLiteral value: String) {
        key = value.replacingOccurrences(of: "%", with: "%%")
        arguments = []
    }
    init(stringInterpolation: StringInterpolation) {
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }
    struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var arguments: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity)
            arguments.reserveCapacity(interpolationCount)
        }
        mutating func appendLiteral(_ literal: String) {
            key += literal.replacingOccurrences(of: "%", with: "%%")
        }
        mutating func appendInterpolation<T>(_ value: T) {
            arguments.append(String(describing: value))
            key += "%\(arguments.count)$@"
        }
    }
}

func GL(_ message: GlassLocalizedString) -> String {
    String(format: GlassLocalization.text(message.key), locale: GlassLocalization.locale,
           arguments: message.arguments.map { $0 as NSString })
}

/// 用于注册表等保存原始标题的模型，显示时再按当前语言解析。
func GLText(_ key: String) -> String { GlassLocalization.text(key) }
