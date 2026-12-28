import SwiftUI

/// The accent color, chosen in Settings: Ink, black and white like the
/// app's icon, unless another is picked. The eight colors are vivid: each color is
/// close to the most saturated its hue allows, at a lightness between 0.58
/// and 0.68 in OKLCH (3.1:1 to 4.7:1 on white, 4.5:1 to 6.9:1 on black),
/// so one value serves light and dark mode. Honey is a gold, lighter by
/// choice (2.3:1 on white, 9.3:1 on black), and Ash a rosy gray. Ink
/// adapts to the theme: black in light mode, white in dark mode.
///
/// Each takes the place of one of the system's colors and keeps its raw
/// value, so a color picked in an earlier version stays picked; Automatic,
/// which no longer exists, becomes Ink. Ink comes first, as the default.
enum AccentChoice: String, CaseIterable, Identifiable {
    case ink = "ink"
    case apricot = "orange"
    case coral = "red"
    case rose = "pink"
    case lilac = "purple"
    case sky = "blue"
    case mint = "green"
    case honey = "yellow"
    case ash = "graphite"

    var id: Self { self }

    /// Whether this accent is the adaptive monochrome ink (black in light
    /// mode, white in dark mode).
    var isMonochrome: Bool { self == .ink }

    var title: String {
        switch self {
        case .apricot: String(localized: "Apricot")
        case .coral: String(localized: "Coral")
        case .rose: String(localized: "Rose")
        case .lilac: String(localized: "Lilac")
        case .sky: String(localized: "Sky")
        case .mint: String(localized: "Mint")
        case .honey: String(localized: "Honey")
        case .ash: String(localized: "Ash")
        case .ink: String(localized: "Ink")
        }
    }

    /// The name its icons and pictures go by in the app's assets
    /// (`AppIcon-Coral`, `AppIcon-Apricot`, `Pebble-Coral`): never translated,
    /// unlike `title`.
    var assetName: String {
        switch self {
        case .apricot: "Apricot"
        case .coral: "Coral"
        case .rose: "Rose"
        case .lilac: "Lilac"
        case .sky: "Sky"
        case .mint: "Mint"
        case .honey: "Honey"
        case .ash: "Ash"
        case .ink: "Ink"
        }
    }

    /// The color as 0xRRGGBB in sRGB for light or dark mode.
    func hex(dark: Bool) -> UInt32 {
        switch self {
        case .apricot: 0xFF5A1F
        case .coral: 0xEE412F
        case .rose: 0xE93D9A
        case .lilac: 0x8B4CF6
        case .sky: 0x2F7BFF
        case .mint: 0x18A957
        case .honey: 0xE0A100
        case .ash: 0xA88779
        case .ink: dark ? 0xFFFFFF : 0x000000
        }
    }

    /// The color in light or dark mode.
    func color(dark: Bool) -> PlatformColor { .rgb(hex(dark: dark)) }

    /// The color, which follows the appearance for Ink.
    var color: PlatformColor { isMonochrome ? Self.inkColor : color(dark: false) }

    /// What is drawn on a surface filled with the accent (buttons, arrows,
    /// checkmarks), in light or dark mode: white, or black on Ink's white.
    func onAccentColor(dark: Bool) -> PlatformColor { .rgb(isMonochrome && dark ? 0x000000 : 0xFFFFFF) }

    var onAccentColor: PlatformColor { isMonochrome ? Self.onInk : onAccentColor(dark: false) }

    /// For the system's switches, whose knob is always white: a mid-gray
    /// for Ink in dark mode, so the knob stays clear.
    var switchTintColor: PlatformColor { isMonochrome ? Self.inkSwitch : color }

    /// A light fill of the accent (`Theme.accentFill`).
    var fillColor: PlatformColor { isMonochrome ? Self.inkFill : color.withAlphaComponent(0.15) }

    private static let inkColor = PlatformColor.adaptive { AccentChoice.ink.color(dark: $0) }
    private static let onInk = PlatformColor.adaptive { AccentChoice.ink.onAccentColor(dark: $0) }
    private static let inkSwitch = PlatformColor.adaptive(light: .rgb(0x000000), dark: .rgb(0x636366))
    private static let inkFill = PlatformColor.adaptive(light: .rgb(0x000000, alpha: 0.15), dark: .rgb(0xFFFFFF, alpha: 0.18))

    /// The choice saved in Settings; Ink for none.
    static var saved: AccentChoice {
        UserDefaults.standard.string(forKey: "accentColor").flatMap(AccentChoice.init(rawValue:)) ?? .ink
    }

    /// The choice in effect. A view that reads it is drawn again when it
    /// changes.
    @MainActor static var current: AccentChoice {
        get { AccentState.shared.choice }
        set {
            AccentState.shared.choice = newValue
            PageTint.drawn.accent = newValue
        }
    }
}

/// Where the accent in effect is kept, observed so the views follow it.
@MainActor @Observable
private final class AccentState {
    static let shared = AccentState()
    var choice: AccentChoice = .saved
}
