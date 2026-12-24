import Foundation

/// One of the app's icons: the eight accent pebbles, the adaptive Ink icon
/// (used when Match Accent Color is on with Ink), and the two fixed monochrome
/// editions (White and Black).
enum AppIconOption: Hashable, Identifiable {
    case accent(AccentChoice)
    case white
    case black

    /// The ten icons shown in Settings' gallery (two rows of five): White and
    /// Black, first as Ink is among the accents, then the eight color pebbles.
    static var galleryCases: [AppIconOption] {
        [.white, .black] + AccentChoice.allCases.filter { !$0.isMonochrome }.map(Self.accent)
    }

    var id: String { rawValue }

    /// Saved in `UserDefaults` under `"appIcon"`: accent options keep
    /// `AccentChoice`'s raw value so earlier picks stay picked.
    var rawValue: String {
        switch self {
        case .accent(let accent): accent.rawValue
        case .white: "white"
        case .black: "black"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "white": self = .white
        case "black": self = .black
        default:
            guard let accent = AccentChoice(rawValue: rawValue) else { return nil }
            self = .accent(accent)
        }
    }

    var title: String {
        switch self {
        case .accent(let accent): accent.title
        case .white: String(localized: "White")
        case .black: String(localized: "Black")
        }
    }

    /// The name its icons and pictures go by in the app's assets
    /// (`AppIcon-Coral`, `AppIcon-Apricot`, `AppIcon-White`, `Pebble-Black`):
    /// never translated, unlike `title`.
    var assetName: String {
        switch self {
        case .accent(let accent): accent.assetName
        case .white: "White"
        case .black: "Black"
        }
    }

    /// Whether this option uses the bundle's primary `AppIcon`: adaptive
    /// Ink, black on white in light mode and white on obsidian in dark mode.
    var isDefaultAppIcon: Bool {
        self == .accent(.ink)
    }

    /// The gallery tile corresponding to this option for a given color scheme:
    /// adaptive Ink maps to White in light mode and Black in dark mode.
    func galleryTile(dark: Bool) -> AppIconOption {
        self == .accent(.ink) ? (dark ? .black : .white) : self
    }
}

/// The app's icon, chosen in Settings: the pebble of the accent color,
/// which follows it, unless one icon is picked.
enum AppIconChoice: Hashable {
    case matchingAccent
    case pebble(AppIconOption)

    /// Goes up by one each time the icons' pictures change, so cached
    /// alternate and Finder icons redraw.
    static let artwork = 9

    /// The icon shown with this accent color.
    func icon(for accent: AccentChoice) -> AppIconOption {
        switch self {
        case .matchingAccent: .accent(accent)
        case .pebble(let option): option
        }
    }

    /// The choice saved in Settings; following the accent for none.
    static var saved: AppIconChoice {
        UserDefaults.standard.string(forKey: "appIcon")
            .flatMap(AppIconOption.init(rawValue:))
            .map(AppIconChoice.pebble) ?? .matchingAccent
    }

    func save() {
        switch self {
        case .matchingAccent: UserDefaults.standard.removeObject(forKey: "appIcon")
        case .pebble(let option): UserDefaults.standard.set(option.rawValue, forKey: "appIcon")
        }
    }
}
