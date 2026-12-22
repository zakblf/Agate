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
///    selection bar, the "/" menu, ⌘K, the vault bar. One chosen
///    exception: Home's favorite folders (`FavoriteFolderArt`).
/// 3. The accent only to act or to choose: the default button, the
///    outline of a choice, a link, a switch, a checked box. Icons stay
///    gray, stars take the text's color.
/// 4. One way to show what is chosen per kind of element: a card or a
///    tile gets an outline of the accent (`choiceOutline`), a row of
///    content a light fill of it (`accentFill`), navigation a glass pill,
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
    /// A field or a list set into a card of glass, as the chat's: the page
    /// in light mode, a light veil in dark mode, where the page's black
    /// would be a hole in the glass.
    @MainActor static var inset: Color { Color(nsColor: Palette.shownInset) }
    /// What floats over everything without glass: the label that follows
    /// the pointer while a note is dragged.
    @MainActor static var raised: Color { Color(nsColor: Palette.shownRaised) }
    /// Secondary text and icons: the same gray as on the iPhone, darker
    /// than the system's (3.9:1 on white) so it reads at 5.3:1.
    static let secondaryText = Color(nsColor: Palette.secondaryText)
    /// Placeholders, chevrons, what is disabled: never text to be read.
    static let tertiaryText = Color(nsColor: Palette.tertiaryText)
    /// Lines between areas, rows and columns.
    static let border = Color(nsColor: .separatorColor)
    /// Quiet fills: board columns, chips, the field to add an item. Stronger
    /// in Boring Mode, where the system's own barely shows on the plain page.
    static let fill = Color(nsColor: Palette.quiet)
    /// Background of what is under the pointer: a row of the sidebar, of
    /// a view or of a panel, a button. The same gray everywhere.
    static let hover = Color(nsColor: Palette.hover)
    /// The lines between table cells, clear on white and on black.
    static let gridLine = Color(nsColor: NSColor(name: "Agate.gridLine") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.12)
    })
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
    static let emptyStar = Color(nsColor: .tertiaryLabelColor)
    /// Cards, tiles, groups and panels: the same soft gray as the notes'
    /// cards in the List and Cards views.
    static let card = Color(nsColor: Palette.card)
    /// The chosen option of a `CapsulePicker`, as the tab in front: a
    /// lighter tint than the page out of Boring Mode.
    @MainActor static var chosen: Color { Color(nsColor: Palette.shownChosen) }
    /// Behind ==highlighted== text in a note: a soft honey, as a marker
    /// pen, `#FFCC73`.
    static let highlight = NSColor(name: "Agate.highlight") { appearance in
        NSColor(srgbRed: 0xFF / 255, green: 0xCC / 255, blue: 0x73 / 255, alpha: 1)
            .withAlphaComponent(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.32 : 0.38)
    }

    // MARK: Sizes

    /// Inside a cell: the "Open" chip, a cell's outline, a checkbox.
    static let cellRadius: CGFloat = 4
    /// Fields, icon wells, rows: under the pointer, open, or where a note
    /// is dropped.
    static let controlRadius: CGFloat = 8
    /// A row's highlight: selected, under the pointer, dragged or lit by
    /// a drop, at `controlRadius`; near the corners of what holds it, a
    /// popover or a window, concentric to them.
    static var rowShape: ConcentricRectangle {
        ConcentricRectangle(corners: .concentric(minimum: .fixed(controlRadius)), isUniform: false)
    }
    /// Cards, tiles, choices, the groups of Settings.
    static let cardRadius: CGFloat = 14
    /// A cover inside a card, `cardRadius` less 6: inset 8 from the card's
    /// edge, a concentric corner would be 6, which reads too sharp at this
    /// size; 8 keeps the gap at the corners even to the eye.
    static let coverRadius: CGFloat = cardRadius - 6
    /// Home's blocks, the welcome card, a column or a view a note or a
    /// file is dropped on.
    static let blockRadius: CGFloat = 16
    /// The glass panel of a floating window, as Import Notes or Turn On
    /// Encryption (`FloatingWindow`).
    static let panelRadius: CGFloat = 22
    /// The Options panel and the views' menu: their width, and the height
    /// of a line in them.
    static let panelWidth: CGFloat = 320
    static let panelLineHeight: CGFloat = 30
    static let smallControlHeight: CGFloat = 22
    static let controlHeight: CGFloat = 28
    /// The vault bar's capsule, inside its rim, at the bottom of the
    /// sidebar.
    static let barHeight: CGFloat = 32
    /// The width of Home's column, at most: the day, the New Note bar,
    /// the favorites, the cards and the recent notes.
    static let homeWidth: CGFloat = 880
    /// The inner margin of views inside the content area.
    static let wellPadding: CGFloat = 16
    /// A checkbox in the views and a note's fields (`CheckBox`).
    static let boxSize: CGFloat = 14

    // MARK: Type

    /// The app's name on the welcome screen.
    static let pageTitle = Font.largeTitle.weight(.bold)
    static let title = Font.title3.weight(.semibold)
    static let body = Font.body
    static let bodyMedium = Font.body.weight(.medium)
    static let bodySemibold = Font.body.weight(.semibold)
    static let small = Font.subheadline
    static let smallMedium = Font.subheadline.weight(.medium)
    /// Above a group of rows, as the sidebar's sections: small, semibold,
    /// gray, not in capitals.
    static let sectionTitle = Font.subheadline.weight(.semibold)
    /// Counters and numbers in tables.
    static let smallNumber = Font.subheadline.monospacedDigit()

    // MARK: Icons

    /// The small thin icon of an empty, locked or missing page (`EmptyState`).
    static let stateIcon = Font.title2.weight(.light)

    /// Icons in lists and fields.
    static let icon = Font.body
    /// Small glyphs: chevrons, checkmarks.
    static let glyph = Font.caption.weight(.semibold)

    // MARK: Motion

    // Four motions, the same on the iPhone, and no other curve or duration
    // in a view: what slides in (a note, the note panel, a page of
    // Options) slides on `slide`; what moves in place (a tab, a card under
    // the pointer, a card that glides, Home's wall) on `motion`; what comes
    // back to rest on `settle`; a hover, a check or a press on `quick`.
    // Home's folders keep their own spring, `FolderMetrics.spring`. With
    // Reduce Motion, nothing slides or moves: it changes at once, or fades
    // on `quick`.

    /// What moves in place: a tab, a card under the pointer or gliding to
    /// its place, Home's wall. Home's spring, soft, gliding without
    /// bouncing.
    static let motion = Animation.spring(response: motionResponse, dampingFraction: motionDamping)
    /// What comes back to rest: a card let go after a press, cards
    /// arriving as a view shows.
    static let settle = Animation.spring(response: settleResponse, dampingFraction: settleDamping)
    /// For small, quick changes like a hover, a check or a press.
    static let quick = Animation.easeOut(duration: quickDuration)
    /// What slides in from the side: a note opening over the page or in
    /// the panel beside it, a page of Options. Fast, then slowing to rest,
    /// without bouncing; it leaves on `slideBack`, the same path played
    /// backwards.
    static let slide = Animation.timingCurve(slideCurve, duration: slideDuration)
    /// What slides away, back where it came from: `slide` backwards.
    static let slideBack = Animation.timingCurve(slideBackCurve, duration: slideDuration)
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
    static let slideBackCurve = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.78, y: 0), endControlPoint: UnitPoint(x: 0.73, y: 0.25))
    /// `slide` for Core Animation.
    static var slideTiming: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.27, 0.75, 0.22, 1) }
    /// How far a note or a page of Options comes from as it slides in,
    /// and how far what it covers steps aside.
    static let slideDistance: CGFloat = 46
    static let slideAside: CGFloat = 22
    /// How much a card gives under a press (`PressableStyle`).
    static let pressScale: CGFloat = 0.97
    /// A page of Options: one opened slides in from the right on
    /// `Theme.slide`, fading in, as a note does; one gone back to, from the
    /// left. The page it replaces fades out on `quick`.
    @MainActor static func pageSlide(back: Bool) -> AnyTransition {
        .asymmetric(
            insertion: .offset(x: back ? -slideDistance : slideDistance).combined(with: .opacity),
            removal: .opacity.animation(quick))
    }
    /// How a floating panel arrives and leaves, as in the Search app: from
    /// a little smaller, fading in, from its top. Shown on `Theme.settle`.
    @MainActor static var arrival: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
    }
}

/// The app's backgrounds as AppKit colors. In dark mode the page and the
/// content area are black, as on the iPhone, the surfaces on them dark
/// grays; in light mode they are the system's own.
enum Palette {
    /// The page as AppKit draws it, resolved each time it is drawn, so a
    /// view drawn again after Boring Mode or the accent changes takes the
    /// new page.
    static let page = drawn("Agate.page", resolvedPage)

    /// White in light mode, a dark gray in dark mode, so what is dragged
    /// shows over the black page; out of Boring Mode, a lighter tint than
    /// the page in light mode, as the chosen option.
    static let raised = drawn("Agate.raised", resolvedRaised)
    /// The notes' cards in the List and Cards views, and Home's: a soft
    /// gray over the page, darker than it in light mode, lighter in dark
    /// mode.
    static let card = NSColor(name: "Agate.cardFill") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.065) : NSColor(white: 0, alpha: 0.045)
    }
    /// The chosen option of a segmented choice: white in light mode, a
    /// lighter gray in dark mode, as the tab in front; out of Boring Mode,
    /// a lighter tint than the page in light mode (`PageTint`).
    static let chosen = drawn("Agate.chosen", resolvedChosen)
    /// Quiet fills (`Theme.fill`), the same in and out of Boring Mode and
    /// on the iPhone.
    static let quiet = NSColor(name: "Agate.quiet") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.10) : NSColor(white: 0, alpha: 0.06)
    }
    /// Under the pointer: a step darker than a quiet fill.
    static let hover = NSColor(name: "Agate.hover") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.12) : NSColor(white: 0, alpha: 0.08)
    }
    /// Secondary and tertiary text, the same values as on the iPhone.
    static let secondaryText = NSColor(name: "Agate.secondaryText") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.60) : NSColor(white: 0, alpha: 0.58)
    }
    static let tertiaryText = NSColor(name: "Agate.tertiaryText") { appearance in
        NSColor(white: appearance.isDark ? 1 : 0, alpha: 0.40)
    }

    /// The page, the chosen option and what is raised as SwiftUI shows
    /// them: one color for each Boring Mode and accent, so a view drawn
    /// again sees a new color when either changes.
    @MainActor static var shownPage: NSColor { shown("Agate.page", resolvedPage) }
    @MainActor static var shownChosen: NSColor { shown("Agate.chosen", resolvedChosen) }
    @MainActor static var shownRaised: NSColor { shown("Agate.raised", resolvedRaised) }
    @MainActor static var shownInset: NSColor { shown("Agate.inset", resolvedInset) }

    private typealias Resolve = @Sendable (NSAppearance, Bool, AccentChoice) -> NSColor

    /// A color resolved as AppKit draws it, with Boring Mode and the
    /// accent in effect then.
    private static func drawn(_ name: String, _ resolve: @escaping Resolve) -> NSColor {
        NSColor(name: name) { appearance in
            let drawn = PageTint.drawn
            return resolve(appearance, drawn.isBoring, drawn.accent)
        }
    }

    @MainActor private static func shown(_ name: String, _ resolve: @escaping Resolve) -> NSColor {
        let isBoring = PageTint.isBoring, accent = AccentChoice.current
        let key = "\(name).\(isBoring ? "boring" : accent.rawValue)"
        if let color = shownColors[key] { return color }
        let color = NSColor(name: key) { appearance in resolve(appearance, isBoring, accent) }
        shownColors[key] = color
        return color
    }
    @MainActor private static var shownColors: [String: NSColor] = [:]

    /// White or black, or in light mode the system's text background, which
    /// follows increased contrast; the accent mixed in out of Boring Mode.
    private static let resolvedPage: Resolve = kept { appearance, isBoring, accent in
        if isBoring { return appearance.isDark ? .black : .textBackgroundColor }
        return PageTint.page(over: appearance.isDark ? .black : .white, dark: appearance.isDark,
                             isBoring: false, accent: accent)
    }
    private static let resolvedInset: Resolve = kept { appearance, isBoring, accent in
        appearance.isDark ? NSColor(white: 1, alpha: 0.08) : resolvedPage(appearance, isBoring, accent)
    }
    private static let resolvedRaised: Resolve = kept { appearance, isBoring, accent in
        if appearance.isDark { return NSColor(white: 0.16, alpha: 1) }
        return isBoring ? .textBackgroundColor : PageTint.chosenWhite(isBoring: false, accent: accent)
    }
    private static let resolvedChosen: Resolve = kept { appearance, isBoring, accent in
        appearance.isDark ? NSColor(white: 1, alpha: 0.15) : PageTint.chosenWhite(isBoring: isBoring, accent: accent)
    }

    /// `resolve` worked out once for each appearance, Boring Mode and
    /// accent: AppKit resolves these colors each time it draws a cell or a
    /// row, and the accent's mix converts and blends two colors each time
    /// (5 to 9% of a view change, docs/perf/HOTSPOTS.md, H4). Read from
    /// any thread, hence the lock.
    private static func kept(_ resolve: @escaping Resolve) -> Resolve {
        let colors = OSAllocatedUnfairLock(uncheckedState: [String: NSColor]())
        return { appearance, isBoring, accent in
            let key = "\(appearance.name.rawValue).\(isBoring).\(accent.rawValue)"
            if let color = colors.withLockUnchecked({ $0[key] }) { return color }
            let color = resolve(appearance, isBoring, accent)
            colors.withLockUnchecked { $0[key] = color }
            return color
        }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension EnvironmentValues {
    /// True inside a note opened in its own window.
    @Entry var isNoteWindow = false
    /// True inside the note panel, whose own view closes it on Esc.
    @Entry var isNotePanel = false
}
