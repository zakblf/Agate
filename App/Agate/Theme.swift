import AppKit
import os
import QuartzCore
import SwiftUI

/// The rules every screen is built from. Agate follows macOS: the window,
/// the sidebar, the toolbar, menus and popovers are the system's own, so
/// they get Liquid Glass, the accent color and the user's settings for
/// free. The tokens below only cover what the system does not draw: the
/// table, the cards, the board and the checklist.
///
/// - Colors are the system's semantic colors, so light, dark, increased
///   contrast and the accent color all follow the user's settings.
/// - Type is the system's text styles; numbers use tabular figures.
/// - Motion is four named curves, below (`slide`, `motion`, `settle`,
///   `quick`).
///
/// Six rules, the same on the iPhone:
///
/// 1. Cards, groups and tiles are flat `card` gray: no border, no shadow,
///    no glass.
/// 2. Liquid Glass only on what floats: the toolbar, the tabs, the
///    selection bar, the "/" menu, ⌘K. One chosen
///    exception: Home's favorite folders (`FavoriteFolderArt`).
/// 3. The accent only to act or to choose: the default button, the
///    outline of a choice, a link, a switch, a checked box. Icons stay
///    gray, stars take the text's color.
/// 4. One way to show what is chosen per kind of element: a card or a
///    tile gets an outline of the accent (`choiceOutline`), a row of
///    content a light fill of it (`accentFill`), navigation a gray or glass pill,
///    a segmented choice a lighter capsule (`CapsulePicker`). The pointer
///    over anything: `hover`. Where a dragged note or file will land takes
///    the same light fill.
/// 5. Few corner radii, always continuous, and the capsule.
/// 6. Fields are gray without a border (`.gray`), the default button is
///    the system's, in the accent (`.borderedProminent`).
enum Theme {
    // MARK: Colors

    /// Where a note is written, and the background of cards: black in
    /// dark mode, as on the iPhone, tinted with the accent once Boring
    /// Mode is off (`PageTint`).
    @MainActor static var page: Color { Color(nsColor: Palette.shownPage) }
    /// What floats over everything without glass: the label that follows
    /// the pointer while a note is dragged.
    static let raised = Color(platform: Palette.raised)
    /// Secondary text and icons: the same gray as on the iPhone, darker
    /// than the system's (3.9:1 on white) so it reads at 5.3:1.
    static let secondaryText = Color(platform: Palette.secondaryText)
    /// The names in the toolbar and in the sidebar.
    static let barText = Color(platform: Palette.barText)
    /// Titles of groups, details at a row's end, placeholders, chevrons,
    /// what is disabled: never a sentence to be read.
    static let tertiaryText = Color(platform: Palette.tertiaryText)
    /// Lines between areas, rows and columns.
    static let border = Color(platform: Palette.border)
    /// Quiet fills: board columns, chips, the field to add an item. Stronger
    /// in Boring Mode, where the system's own barely shows on the plain page.
    static let fill = card
    /// Background of what is under the pointer: a row of the sidebar, of
    /// a view or of a panel, a button. The same gray everywhere.
    static let hover = card
    /// What is pressed, or chosen in a list over glass: the one gray
    /// darker than the rest.
    static let pressed = Color(platform: Palette.pressed)
    /// The accent color chosen in Settings, Ink unless picked.
    @MainActor static var accent: Color { Color(nsColor: AccentChoice.current.color) }
    /// Ink drawn on top of an accent-filled surface (buttons, arrows,
    /// checkmarks): white on the eight colors and Ink in light mode, black
    /// on Ink in dark mode.
    @MainActor static var onAccent: Color { Color(nsColor: AccentChoice.current.onAccentColor) }
    /// Tint for system switches whose knob is always white.
    @MainActor static var switchTint: Color { Color(nsColor: AccentChoice.current.switchTintColor) }
    /// The light accent of a row of content that is open, and of where a
    /// dragged note or file will land.
    @MainActor static var accentFill: Color { Color(nsColor: AccentChoice.current.fillColor) }
    /// The background of the content area: the table, the board, the list.
    /// Black in dark mode, as on the iPhone, and tinted as the page.
    @MainActor static var well: Color { page }
    /// Rating stars: the text's color, and a light gray for those not
    /// given.
    static let star = Color(nsColor: .labelColor)
    static let emptyStar = tertiaryText
    /// Cards, tiles, groups and panels: the same soft gray as the notes'
    /// cards in the List and Cards views.
    static let card = Color(platform: Palette.card)
    /// The chosen option of a `CapsulePicker`, as the tab in front.
    static let chosen = Color(platform: Palette.chosen)

    // MARK: Sizes

    /// Inside a cell: the "Open" chip, a cell's outline, a checkbox.
    static let cellRadius: CGFloat = 4
    /// The line around a note's card.
    static let lineWidth: CGFloat = 1
    /// Fields, icon wells, rows: under the pointer, open, or where a note
    /// is dropped.
    static let controlRadius: CGFloat = 12
    /// A line's highlight, under the pointer or chosen, and a small button's:
    /// a capsule on one line of text, as on the iPhone, and as round on more.
    static let rowRadius: CGFloat = 16
    static var rowShape: RoundedRectangle { RoundedRectangle(cornerRadius: rowRadius, style: .continuous) }
    /// Cards, tiles, choices, the groups of Settings.
    static let cardRadius: CGFloat = 14
    /// A picture on a line of a List or a Table, a sheet in a folder.
    static let coverRadius: CGFloat = cardRadius - 6
    /// Home's blocks, the welcome card, a column or a view a note or a
    /// file is dropped on.
    static let blockRadius: CGFloat = 16
    /// The glass panel of a floating window, as Import Notes or Turn On
    /// Encryption (`FloatingWindow`).
    static let panelRadius: CGFloat = 22
    static let smallControlHeight: CGFloat = 22
    static let controlHeight: CGFloat = 28
    /// The inner margin of views inside the content area.
    static let wellPadding: CGFloat = 16
    /// A checkbox in the views and a note's fields (`CheckBox`).
    static let boxSize: CGFloat = 14

    // MARK: Type

    static let title = Font.title3.weight(.semibold)
    static let body = Font.body
    static let bodyMedium = Font.body.weight(.medium)
    static let bodySemibold = Font.body.weight(.semibold)
    static let small = Font.subheadline
    static let smallMedium = Font.subheadline.weight(.medium)
    /// Above a group of rows (`SectionTitle`): small, semibold, in the
    /// faint gray, not in capitals.
    static let sectionTitle = Font.subheadline.weight(.semibold)
    /// Counters and numbers in tables.
    static let smallNumber = Font.subheadline.monospacedDigit()

    /// The chat and the menus of glass: what is read, then what is said
    /// beside it.
    static let chatSize: CGFloat = 13.5
    static let chat = Font.system(size: chatSize)
    static let chatSmall = Font.system(size: 12)
    /// On the chat's buttons, its pills and its effort.
    static let chatControl = Font.system(size: 13)

    // MARK: Icons

    /// The small thin icon of an empty, locked or missing page (`EmptyState`).
    static let stateIcon = Font.title2.weight(.light)

    /// Icons in lists and fields.
    static let icon = Font.body
    /// Small glyphs: chevrons, checkmarks.
    static let glyph = Font.caption.weight(.semibold)

    // MARK: Motion

    // Four motions, the same on the iPhone, and no other curve or duration
    // in a view: what slides in (a note) slides
    // on `slide`; what moves in place (a tab, a card under the pointer, a
    // card that glides and the note panel beside it) on `motion`; what comes
    // back to rest on `settle`; a hover, a check or a press on `quick`.
    // Home's folders keep their own spring, `FolderMetrics.spring`. With
    // Reduce Motion, nothing slides or moves: it changes at once, or fades
    // on `quick`.

    /// What moves in place: a tab, a card under the pointer or gliding to
    /// its place. Home's spring, soft, gliding without
    /// bouncing.
    static let motion = Animation.spring(response: motionResponse, dampingFraction: motionDamping)
    /// What comes back to rest: a card let go after a press, cards
    /// arriving as a view shows.
    static let settle = Animation.spring(response: settleResponse, dampingFraction: settleDamping)
    /// For small, quick changes like a hover, a check or a press.
    static let quick = Animation.easeOut(duration: quickDuration)
    /// What slides in from the side: a note opening over the page, a page
    /// of Options. Fast, then slowing to rest, without bouncing.
    static let slide = Animation.timingCurve(slideCurve, duration: slideDuration)
    /// The numbers behind them, for what AppKit draws with Core Animation
    /// (the cards, the toolbar's tabs) and for `NotePageTransition`.
    static let motionResponse: Double = 0.35
    static let motionDamping: Double = 0.85
    static let quickDuration: CFTimeInterval = 0.14
    static let settleResponse: Double = 0.30
    static let settleDamping: Double = 0.86
    static let slideDuration: Double = 0.22
    static let slideCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.27, y: 0.75), endControlPoint: UnitPoint(x: 0.22, y: 1))
    /// `slide` for Core Animation.
    static var slideTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.27, 0.75, 0.22, 1) }
    /// How far a note comes from as it slides in,
    /// and how far what it covers steps aside.
    static let slideDistance: CGFloat = 46
    static let slideAside: CGFloat = 22
    /// How much a card gives under a press (`PressableStyle`).
    static let pressScale: CGFloat = 0.97
    /// How a floating panel arrives and leaves, as in the Search app: from
    /// a little smaller, fading in, from its top. Shown on `Theme.settle`.
    @MainActor static var arrival: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
    }
}

/// The page and what stands over it, for AppKit: black in dark mode, as on
/// the iPhone.
extension Palette {
    /// The page as AppKit draws it, resolved each time it is drawn, so a
    /// view drawn again after Boring Mode or the accent changes takes the
    /// new page.
    static let page = NSColor.adaptive { isDark in
        mixedPage(isDark: isDark, tint: PageTint.drawn.isBoring ? nil : PageTint.drawn.accent)
    }

    /// The page as SwiftUI shows it: one color for each Boring Mode and
    /// accent, so a view drawn again sees a new color when either changes.
    @MainActor static var shownPage: NSColor {
        let tint = PageTint.isBoring ? nil : AccentChoice.current
        if let color = shownPages[tint] { return color }
        let color = NSColor.adaptive { mixedPage(isDark: $0, tint: tint) }
        shownPages[tint] = color
        return color
    }
    @MainActor private static var shownPages: [AccentChoice?: NSColor] = [:]

    /// White in light mode, a dark gray in dark mode, so what is dragged
    /// shows over the black page.
    static let raised = NSColor.adaptive(light: .white, dark: NSColor(white: 0.16, alpha: 1))

    /// White or black, with the accent mixed in out of Boring Mode; without
    /// it, the system's text background in light mode, which follows
    /// increased contrast.
    private static func mixedPage(isDark: Bool, tint: AccentChoice?) -> NSColor {
        guard let tint else { return isDark ? .black : .textBackgroundColor }
        // Kept: AppKit asks for the page each time it draws a cell, and a mix
        // converts and blends two colors (docs/perf/HOTSPOTS.md, H4). Asked
        // from any thread, hence the lock.
        let key = Tint(isDark: isDark, accent: tint)
        if let color = tints.withLockUnchecked({ $0[key] }) { return color }
        let color = PageTint.page(over: isDark ? .black : .white, dark: isDark, accent: tint)
        tints.withLockUnchecked { $0[key] = color }
        return color
    }

    private struct Tint: Hashable {
        let isDark: Bool
        let accent: AccentChoice
    }

    private static let tints = OSAllocatedUnfairLock(uncheckedState: [Tint: NSColor]())
}

extension EnvironmentValues {
    /// True inside a note opened in its own window.
    @Entry var isNoteWindow = false
    /// True inside the note panel, whose own view closes it on Esc, and
    /// whose card of glass stands for the page's color.
    @Entry var isNotePanel = false

    /// What an AppKit view of a note is drawn on: the page, or the glass.
    @MainActor var notePage: NSColor { isNotePanel ? .clear : Palette.shownPage }
}

/// What stands beside the page: the chat's card, and an open note's. A
/// card of Liquid Glass inset from the window's edges, whose edge and
/// shadow are the system's.
enum SideCard {
    /// From the window's edges, and from another card.
    static let margin: CGFloat = 10
    /// From the toolbar.
    static let top: CGFloat = 4
    static let radius: CGFloat = 24
    static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}
