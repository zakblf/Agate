import Foundation

/// The language Agate shows, chosen in Settings: the system's, or one of
/// those the app is translated into. It is kept as the app's own
/// `AppleLanguages`, which Foundation reads at launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = ""
    case english = "en"
    case french = "fr"
    case spanish = "es"
    case german = "de"
    case portuguese = "pt-BR"
    case japanese = "ja"
    case chinese = "zh-Hans"

    var id: Self { self }

    /// Each language in itself, so it is found whatever the app shows now.
    var name: String {
        switch self {
        case .system: String(localized: "System Language")
        case .english: "English"
        case .french: "Français"
        case .spanish: "Español"
        case .german: "Deutsch"
        case .portuguese: "Português (Brasil)"
        case .japanese: "日本語"
        case .chinese: "简体中文"
        }
    }

    /// The language the app shows now.
    static var shown: AppLanguage {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return AppLanguage(rawValue: code) ?? .english
    }

    private static let key = "AppleLanguages"

    /// The one chosen: only the app's own preferences, not the system's
    /// list that the same key also returns.
    static var saved: AppLanguage {
        guard let domain = Bundle.main.bundleIdentifier,
              let codes = UserDefaults.standard.persistentDomain(forName: domain)?[key] as? [String],
              let code = codes.first
        else { return .system }
        return AppLanguage(rawValue: code) ?? .system
    }

    /// Takes effect at the next launch.
    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: Self.key)
        } else {
            UserDefaults.standard.set([rawValue], forKey: Self.key)
        }
    }
}
