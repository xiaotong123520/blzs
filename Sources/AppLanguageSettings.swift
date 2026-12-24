import Foundation
import Combine

@MainActor
final class AppLanguageSettings: ObservableObject {
    static let shared = AppLanguageSettings()
    @Published private(set) var selection: String
    @Published private(set) var locale: Locale
    private var observer: NSObjectProtocol?

    private init() {
        let saved = UserDefaults.standard.string(forKey: GlassLocalization.preferenceKey) ?? "system"
        selection = GlassLocalization.supportedLanguages.contains(saved) ? saved : "system"
        locale = GlassLocalization.locale
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.synchronize() }
        }
    }

    func select(_ language: String) {
        guard language == "system" || GlassLocalization.supportedLanguages.contains(language) else { return }
        UserDefaults.standard.set(language, forKey: GlassLocalization.preferenceKey)
        synchronize()
    }

    func synchronize() {
        let saved = UserDefaults.standard.string(forKey: GlassLocalization.preferenceKey) ?? "system"
        let next = GlassLocalization.supportedLanguages.contains(saved) ? saved : "system"
        let nextLocale = GlassLocalization.locale
        if selection != next { selection = next }
        if locale != nextLocale { locale = nextLocale }
    }
}
