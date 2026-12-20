import SwiftUI
import VaultKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The colors a base or a tag can take, on Mac and iPhone: the eight
/// colors of the brand (BRAND.md), at the same values as the accents, and
/// Lagoon, a ninth color at their lightness, for labels only. They are
/// labels, not actions, so they stay apart from the accent chosen in
/// Settings.
///
/// The raw value is what is stored in `base.json` and `vault.json`: the
/// names of the system colors they replace, so a color picked in an earlier
/// version stays picked.
enum BaseColor: String, CaseIterable, Identifiable {
    case orange, red, pink, purple, blue, teal, green, yellow, gray

    var id: String { rawValue }

    /// The color's name, in menus and pickers.
    var label: String {
        switch self {
        case .orange: String(localized: "Apricot")
        case .red: String(localized: "Coral")
        case .pink: String(localized: "Rose")
        case .purple: String(localized: "Lilac")
        case .blue: String(localized: "Sky")
        case .teal: String(localized: "Lagoon")
        case .green: String(localized: "Mint")
        case .yellow: String(localized: "Honey")
        case .gray: String(localized: "Ash")
        }
    }

    /// The color as 0xRRGGBB, in sRGB: the accent's value for the eight
    /// colors of the brand.
    var hex: UInt32 {
        switch self {
        case .orange: 0xFF5A1F
        case .red: 0xEE412F
        case .pink: 0xE93D9A
        case .purple: 0x8B4CF6
        case .blue: 0x2F7BFF
        case .teal: 0x29A9AF
        case .green: 0x18A957
        case .yellow: 0xE0A100
        case .gray: 0xA88779
        }
    }

    /// The same color for what AppKit or UIKit draws: the Mac's table and
    /// list, the iPhone's menus.
    var platformColor: PlatformColor {
        let red = CGFloat(hex >> 16 & 0xFF) / 255
        let green = CGFloat(hex >> 8 & 0xFF) / 255
        let blue = CGFloat(hex & 0xFF) / 255
        #if os(macOS)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: 1)
        #endif
    }

    var color: Color {
        #if os(macOS)
        Color(nsColor: platformColor)
        #else
        Color(uiColor: platformColor)
        #endif
    }

    init(name: String?) {
        self = name.flatMap(BaseColor.init(rawValue:)) ?? .blue
    }

    /// A color that depends only on the text, so a tag keeps its color until
    /// one is chosen for it. The order must not change, or every tag would
    /// change color.
    static func stable(for text: String) -> BaseColor {
        let palette: [BaseColor] = [.orange, .blue, .purple, .green, .pink, .teal, .red, .yellow]
        let sum = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return palette[sum % palette.count]
    }

    /// The first palette color not used yet by a base, for new bases.
    static func next(after sidebar: [SidebarNode]) -> BaseColor {
        let used = Set(sidebar.flatMap(\.allBases).compactMap(\.config?.color))
        return [BaseColor.blue, .green, .yellow, .orange, .purple, .pink, .teal, .red]
            .first { !used.contains($0.rawValue) } ?? .blue
    }
}
