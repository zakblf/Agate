import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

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

    /// Concrete sRGB accent color resolved for `dark`.
    func color(dark: Bool) -> PlatformColor {
        Self.srgb(hex(dark: dark))
    }

    /// Dynamic accent color (resolves to black in light mode and white in
    /// dark mode for Ink; static sRGB for the eight colors).
    var color: PlatformColor {
        isMonochrome ? Self.inkAccentColor : Self.srgb(hex(dark: false))
    }

    /// Concrete sRGB ink drawn on top of an accent-filled surface (buttons,
    /// arrows, checkmarks): white on the eight colors and Ink in light mode,
    /// black on Ink in dark mode.
    func onAccentColor(dark: Bool) -> PlatformColor {
        (isMonochrome && dark) ? Self.srgb(0x000000) : Self.srgb(0xFFFFFF)
    }

    /// Dynamic ink drawn on top of an accent-filled surface.
    var onAccentColor: PlatformColor {
        guard isMonochrome else { return Self.srgb(0xFFFFFF) }
        return Self.inkOnAccentColor
    }

    /// Concrete sRGB tint for system switches whose thumb is always white:
    /// neutral mid-gray in dark mode for Ink so the white thumb stays clear.
    func switchTintColor(dark: Bool) -> PlatformColor {
        guard isMonochrome else { return Self.srgb(hex(dark: false)) }
        return Self.srgb(dark ? 0x636366 : 0x000000)
    }

    /// Dynamic tint for system switches (`Toggle(.switch)` / `UISwitch`).
    var switchTintColor: PlatformColor {
        guard isMonochrome else { return Self.srgb(hex(dark: false)) }
        return Self.inkSwitchTintColor
    }

    /// Light-fill opacity for open rows and drop targets (`Theme.accentFill`).
    func fillOpacity(dark: Bool) -> CGFloat {
        (isMonochrome && dark) ? 0.18 : 0.15
    }

    /// Dynamic light fill of this accent (`Theme.accentFill`).
    var fillColor: PlatformColor {
        guard isMonochrome else { return Self.srgb(hex(dark: false)).withAlphaComponent(0.15) }
        return Self.inkFillColor
    }

    private static func srgb(_ hex: UInt32, alpha: CGFloat = 1) -> PlatformColor {
        let red = CGFloat(hex >> 16 & 0xFF) / 255
        let green = CGFloat(hex >> 8 & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        #if os(macOS)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    #if os(macOS)
    private static let inkAccentColor = NSColor(name: "Agate.accent.ink") { appearance in
        srgb(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0xFFFFFF : 0x000000)
    }
    private static let inkOnAccentColor = NSColor(name: "Agate.onAccent.ink") { appearance in
        srgb(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0x000000 : 0xFFFFFF)
    }
    private static let inkSwitchTintColor = NSColor(name: "Agate.switchTint.ink") { appearance in
        srgb(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0x636366 : 0x000000)
    }
    private static let inkFillColor = NSColor(name: "Agate.accentFill.ink") { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return srgb(dark ? 0xFFFFFF : 0x000000, alpha: dark ? 0.18 : 0.15)
    }
    #else
    private static let inkAccentColor = UIColor { traits in
        srgb(traits.userInterfaceStyle == .dark ? 0xFFFFFF : 0x000000)
    }
    private static let inkOnAccentColor = UIColor { traits in
        srgb(traits.userInterfaceStyle == .dark ? 0x000000 : 0xFFFFFF)
    }
    private static let inkSwitchTintColor = UIColor { traits in
        srgb(traits.userInterfaceStyle == .dark ? 0x636366 : 0x000000)
    }
    private static let inkFillColor = UIColor { traits in
        let dark = traits.userInterfaceStyle == .dark
        return srgb(dark ? 0xFFFFFF : 0x000000, alpha: dark ? 0.18 : 0.15)
    }
    #endif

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
