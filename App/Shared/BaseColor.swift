import SwiftUI

/// The colors a tag, a choice or a base's folder can take, on Mac and iPhone: the eight
/// colors of the brand (BRAND.md), at the same values as the accents; Ink,
/// black in light mode and white in the dark, for folders only; and Lagoon,
/// a color at the others' lightness, for labels only. They are
/// labels, not actions, so they stay apart from the accent chosen in
/// Settings.
///
/// The raw value is what is stored in `vault.json`: the
/// names of the system colors they replace, so a color picked in an earlier
/// version stays picked.
enum BaseColor: String, CaseIterable, Identifiable {
    case ink, orange, red, pink, purple, blue, teal, green, yellow, gray

    var id: String { rawValue }

    /// The color of the brand it is; nil for Lagoon.
    var accent: AccentChoice? { AccentChoice(rawValue: self == .gray ? AccentChoice.ash.rawValue : rawValue) }

    /// Those a base's folder can be drawn in: Ink and the brand's, whose
    /// deep and light tones are known.
    static let ofFolders = allCases.filter { $0.accent != nil }
    /// Those a tag or a choice can take.
    static let ofLabels = allCases.filter { $0 != .ink }

    /// The color's name, in menus and pickers.
    var label: String { accent?.title ?? String(localized: "Lagoon") }

    /// For what AppKit or UIKit draws: the Mac's table and list, the
    /// iPhone's menus.
    var platformColor: PlatformColor { accent?.color ?? .rgb(0x29A9AF) }

    var color: Color { Color(platform: platformColor) }

    /// A color that depends only on the text, so a tag keeps its color until
    /// one is chosen for it. The order must not change, or every tag would
    /// change color.
    static func stable(for text: String) -> BaseColor {
        let palette: [BaseColor] = [.orange, .blue, .purple, .green, .pink, .teal, .red, .yellow]
        let sum = text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return palette[sum % palette.count]
    }
}
