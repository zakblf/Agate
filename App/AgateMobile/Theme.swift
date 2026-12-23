import SwiftUI
import UIKit
import VaultKit

/// The colors, sizes and fonts of the iPhone app, under the same six
/// rules as the Mac app (see the Mac's `Theme`):
///
/// 1. Cards, groups and tiles are flat soft gray (`card`): no border, no
///    shadow, no glass.
/// 2. Liquid Glass only on what floats: the header's buttons, the view
///    tabs, menus, the conflict banner. One chosen exception: Home's
///    favorite folders (`FavoriteFolderArt`).
/// 3. The accent only to act or to choose: the default button, the
///    outline of a choice, a link, a checked box. Icons stay gray, stars
///    take the text's color.
/// 4. One way to show what is chosen per kind of element: a card or a
///    tile gets an outline of the accent (`choiceOutline`), a segmented choice a
///    lighter capsule (`CapsulePicker`, the view tabs), a pick in a list
///    a check on the right, as in iOS.
/// 5. Few corner radii, all continuous, and the capsule.
/// 6. Fields are gray without a border (`.gray`), the default button is
///    the system's, in the accent (`.borderedProminent`), a checkbox is square
///    (`CheckBox`), round only in the Checklist view.
enum Theme {
    /// The accent color chosen in Settings, Ink unless picked.
    @MainActor static var accent: Color { AccentChoice.current.tint }
    /// Ink drawn on top of an accent-filled surface (buttons, arrows,
    /// checkmarks): white on the eight colors and Ink in light mode, black
    /// on Ink in dark mode.
    @MainActor static var onAccent: Color { Color(uiColor: AccentChoice.current.onAccentColor) }
    /// Tint for system switches whose knob is always white.
    @MainActor static var switchTint: Color { Color(uiColor: AccentChoice.current.switchTintColor) }
    /// The light accent of where a dragged note or base will land, as on
    /// the Mac.
    @MainActor static var accentFill: Color { Color(uiColor: AccentChoice.current.fillColor) }
    /// The page background: white in light mode, black in dark mode,
    /// tinted with the accent once Boring Mode is off (`PageTint`).
    @MainActor static var page: Color { Color(uiColor: pageColor) }
    /// The page as UIKit draws it: one color for each Boring Mode and
    /// accent, so a view drawn again sees a new color when either changes.
    /// In Boring Mode, the system's own background, a sheet's dark gray
    /// included; out of it, the accent mixed into that background.
    @MainActor static var pageColor: UIColor {
        if PageTint.isBoring { return .systemBackground }
        let accent = AccentChoice.current
        if let color = tintedPages[accent] { return color }
        let color = UIColor { traits in
            PageTint.page(over: UIColor.systemBackground.resolvedColor(with: traits),
                          dark: traits.userInterfaceStyle == .dark, isBoring: false, accent: accent)
        }
        tintedPages[accent] = color
        return color
    }
    @MainActor private static var tintedPages: [AccentChoice: UIColor] = [:]
    /// Cards, groups and tiles: a soft gray over the page, darker than it
    /// in light mode, lighter in dark mode, as on the Mac.
    static let card = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.065) : UIColor(white: 0, alpha: 0.045)
    })
    /// Quiet fills: fields, wells of icons, small pills.
    static let fill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.10) : UIColor(white: 0, alpha: 0.06)
    })
    /// The option chosen in a segmented choice, and the open view's tab:
    /// white in light mode, a lighter gray in dark mode, as on the Mac; out
    /// of Boring Mode, a lighter tint than the page in light mode
    /// (`PageTint`).
    @MainActor static var chosen: Color {
        let isBoring = PageTint.isBoring, accent = AccentChoice.current
        let key = isBoring ? nil : accent
        if let color = chosenColors[key] { return Color(uiColor: color) }
        let color = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 1, alpha: 0.15) : PageTint.chosenWhite(isBoring: isBoring, accent: accent)
        }
        chosenColors[key] = color
        return Color(uiColor: color)
    }
    @MainActor private static var chosenColors: [AccentChoice?: UIColor] = [:]
    /// Lines between rows and columns, `hairline` thick.
    static let border = Color.primary.opacity(0.08)
    /// Behind ==highlighted== text in a note: a soft honey, as a marker
    /// pen, `#FFCC73`, as on the Mac.
    static let highlight = UIColor { traits in
        UIColor(red: 0xFF / 255, green: 0xCC / 255, blue: 0x73 / 255, alpha: 1)
            .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.32 : 0.38)
    }
    /// Secondary text and icons, the same gray as on the Mac: 5.3:1 on
    /// white.
    static let secondaryText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.60) : UIColor(white: 0, alpha: 0.58)
    })
    /// Titles of groups, details at a row's end, placeholders, chevrons,
    /// what is disabled: never a sentence to be read.
    static let tertiaryText = Color(uiColor: UIColor { traits in
        UIColor(white: traits.userInterfaceStyle == .dark ? 1 : 0, alpha: 0.40)
    })
    /// Rating stars: the text's color, and a light gray for those not
    /// given, as on the Mac.
    static let star = Color.primary
    static let emptyStar = tertiaryText

    /// A cover in a row, a cell of the icon picker, a token.
    static let smallRadius: CGFloat = 8
    /// Cards, tiles, choices and fields.
    static let cardRadius: CGFloat = 14
    /// A cover inside a card, as on the Mac: `cardRadius` less 6, so the
    /// gap around its corners, inset 8, looks even.
    static let coverRadius: CGFloat = cardRadius - 6
    /// A note's properties, the welcome screen's choices, Search's hints.
    static let blockRadius: CGFloat = 16
    /// Groups of rows: the bases.
    static let groupRadius: CGFloat = 20
    static let margin: CGFloat = 16
    static let hairline: CGFloat = 0.5
    /// Small pills: the sync line, the Properties switch.
    static let pillHeight: CGFloat = 28
    /// The round buttons of a page's header, the view tabs, fields.
    static let buttonSize: CGFloat = 44
    /// Where the system puts a toolbar's buttons: from the screen's edge,
    /// and from one another. Home's own buttons stand there too.
    static let barMargin: CGFloat = 16
    static let barSpacing: CGFloat = 12
    /// A checkbox in a note's properties and in the Table (`CheckBox`).
    static let boxSize: CGFloat = 18

    // Text follows the size picked in iOS: every font is a text style,
    // at about the size it had before at the default size. Only the round
    // glass buttons, the keyboard bar, the icon picker's grid and the large
    // illustrations keep a fixed size, as iOS keeps its bar buttons.
    static let pageTitle = Font.largeTitle.weight(.bold)
    /// 15 points at the default size.
    static let body = Font.subheadline
    static let bodyMedium = Font.subheadline.weight(.medium)
    static let small = Font.footnote
    /// The chat, as on the Mac: what is read, what is said beside it, and
    /// its buttons and pills.
    static let chat = Font.callout
    static let chatSmall = Font.footnote
    static let chatControl = Font.subheadline
    /// The small thin icon of an empty, locked or missing page (`EmptyState`).
    static let stateIcon = Font.title2.weight(.light)
    /// Above a group of rows, as on the Mac: small, semibold, in the
    /// faint gray, not in capitals.
    static let sectionTitle = Font.footnote.weight(.semibold)
    /// The largest text for controls whose parts share a fixed width, the
    /// view tabs and the layout chips: past it they keep that size, as
    /// iOS keeps its tab bar's.
    static let controlTypeLimit = DynamicTypeSize.xxxLarge
    /// The largest text for cards and cells of a fixed width, Jump back in
    /// and the Table: past it, a line would hold a few letters.
    static let cardTypeLimit = DynamicTypeSize.accessibility1

    // MARK: Motion

    // The Mac's four motions, the same numbers: `slide` for what slides in
    // from the side, `motion` for what moves in place, `settle` for what
    // comes back to rest, `quick` for a check or a press. No other curve or
    // duration in a view; with Reduce Motion, nothing slides or moves.

    /// What moves in place, as on the Mac: Home's spring, soft, gliding
    /// without bouncing. Also drawn by UIKit (`slideText`).
    static let spring = Spring(response: 0.35, dampingRatio: 0.85)
    static let motion = Animation.spring(spring)
    /// What comes back to rest: a card let go after a press.
    static let settle = Animation.spring(response: 0.30, dampingFraction: 0.86)
    /// For small, quick changes like a check or a press.
    static let quick = Animation.easeOut(duration: quickDuration)
    static let quickDuration: Double = 0.14
    /// What slides in from the side, as on the Mac: fast, then slowing to
    /// rest; `slideBack` is the same path backwards.
    static let slide = Animation.timingCurve(0.27, 0.75, 0.22, 1, duration: 0.22)
    static let slideBack = Animation.timingCurve(0.78, 0, 0.73, 0.25, duration: 0.22)
    /// How far a page of the Options panel comes in from, as on the Mac.
    static let slideDistance: CGFloat = 46
    /// How much a card gives under a press (`PressableStyle`).
    static let pressScale: CGFloat = 0.97
}

extension View {
    /// A name on one line, or on up to two, slightly smaller if need be,
    /// at the largest text sizes, where one line would keep a few letters.
    func nameLines() -> some View {
        modifier(NameLines())
    }
}

private struct NameLines: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let isLarge = typeSize.isAccessibilitySize
        content
            .lineLimit(isLarge ? 2 : 1)
            .minimumScaleFactor(isLarge ? 0.7 : 1)
    }
}

extension ViewType {
    var symbol: String {
        switch self {
        case .list: "doc.on.doc"
        case .table: "tablecells"
        case .cards: "square.grid.2x2"
        }
    }
}

extension ViewConfig {
    /// What the view is drawn with: the icon picked for it, or its
    /// layout's symbol.
    var iconChoice: IconChoice { IconChoice(icon) ?? .symbol(type.symbol) }
}

extension ItemKind {
    var symbol: String {
        switch self {
        case .note: "note.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .locked: "lock.fill"
        }
    }
}

extension Date {
    /// "Today 08:32" or "3 Dec 2025".
    var listLabel: String {
        if Calendar.current.isDateInToday(self) {
            return String(localized: "Today ") + formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        }
        return shortLabel
    }

    var shortLabel: String {
        formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// As Mail shows it: "08:32" today, "Yesterday", "4 Oct" this year,
    /// "3 Dec 2025" before.
    var compactLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) {
            return formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        }
        if calendar.isDateInYesterday(self) { return String(localized: "Yesterday") }
        if calendar.isDate(self, equalTo: Date(), toGranularity: .year) {
            return formatted(.dateTime.day().month(.abbreviated))
        }
        return shortLabel
    }
}
