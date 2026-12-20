import AppKit
import SwiftUI
import VaultKit

// MARK: - Card

/// A note drawn as a card, as Home's: a soft gray surface on the page,
/// no shadow, its title large. A cover at the top, rounded and set inside
/// the card's edge, the title on up to two lines, the start of its text
/// on up to three when there is no cover and the view shows it, then the
/// fields that have a value, in the view's style (`CardFields`). Compact
/// cards, on the board, have a smaller margin, and show their text only
/// when the view asks for it. In the grid, a note without a cover keeps
/// its room, empty, so the cards of a view with covers line up; on the
/// board, it keeps none.
@MainActor
enum NoteCard {
    /// Between the title, the text and the fields.
    static let gap: CGFloat = 8
    static let excerptLineSpacing: CGFloat = 3
    /// The title, as large as on Home's cards; a little smaller on the
    /// board's.
    static func titleFont(compact: Bool) -> NSFont {
        .systemFont(ofSize: compact ? 14 : 15, weight: .semibold)
    }
    /// The start of the text, at the size of a field's value.
    static let excerptFont = CellDrawing.body
    /// Room under a paragraph's last line: text drawing adds line spacing
    /// the measured height leaves out, and drops a line that does not fit.
    static let textSlack: CGFloat = 4

    /// Inside the card, across and down.
    static func padding(compact: Bool) -> (x: CGFloat, y: CGFloat) { compact ? (11, 9) : (14, 12) }
    static let radius = Theme.cardRadius
    /// Around a cover, inside the card: the picture sits in the card,
    /// rounded, rather than cut at its edges.
    static func coverInset(compact: Bool) -> CGFloat { compact ? 7 : 8 }
    /// A cover's corners: between the card's and the card's less the
    /// inset around the cover, so the gap around the cover's corners looks
    /// as even as along its sides (`Theme.coverRadius`).
    static let coverRadius = Theme.coverRadius

    static func shape(in rect: NSRect, radius: CGFloat = Theme.cardRadius) -> NSBezierPath {
        NSBezierPath(cgPath: RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath)
    }

    /// The room a cover takes at the top of a card of `width`: the inset
    /// above it, then the picture, as tall as `aspect` of its width.
    static func coverRoom(aspect: Double, width: CGFloat, compact: Bool) -> CGFloat {
        let inset = coverInset(compact: compact)
        return inset + ((width - inset * 2) * aspect).rounded()
    }

    /// The card's own surface: a soft gray over the page, darker than it
    /// in light mode, lighter in dark mode.
    static let fill = Palette.card

    /// What a card shows, measured for its width.
    @MainActor
    struct Layout {
        var cover: CGFloat
        var titleLines: Int
        var excerptLines: Int
        /// The fields the note has a value for, and how they show.
        var fields: [FieldDefinition]
        var fieldStyle: FieldStyle
        var fieldsHeight: CGFloat
        var compact: Bool

        var height: CGFloat {
            var height = cover + NoteCard.padding(compact: compact).y * 2
            height += CGFloat(titleLines) * CellDrawing.lineHeight(NoteCard.titleFont(compact: compact))
            if excerptLines > 0 {
                height += NoteCard.gap + NoteCard.excerptHeight(excerptLines)
            }
            if !fields.isEmpty {
                height += NoteCard.gap + fieldsHeight
            }
            return height
        }
    }

    static func excerptHeight(_ lines: Int) -> CGFloat {
        CGFloat(lines) * CellDrawing.lineHeight(excerptFont) + excerptLineSpacing * CGFloat(max(0, lines - 1))
    }

    /// The card of a note at a width; `cover` is the room kept for its
    /// cover (`coverRoom`), 0 when it has none. Its text shows when
    /// `showsContent` and there is no cover. Only the fields the note has
    /// a value for show, in `fieldStyle`.
    static func layout(
        _ item: BaseItem, fields: [FieldDefinition], fieldStyle: FieldStyle, width: CGFloat, cover: CGFloat, compact: Bool,
        showsContent: Bool, measures: CardMeasures
    ) -> Layout {
        let textWidth = width - padding(compact: compact).x * 2
        let lines = measures.lines(of: item, width: textWidth, compact: compact, withExcerpt: showsContent && cover == 0)
        let present = CardFields.present(item, fields)
        return Layout(
            cover: cover, titleLines: lines.title, excerptLines: lines.excerpt,
            fields: present, fieldStyle: fieldStyle,
            fieldsHeight: CardFields.height(item, fields: present, style: fieldStyle, width: textWidth),
            compact: compact)
    }

    /// Draws a card in `rect`, in a flipped view.
    static func draw(
        _ item: BaseItem, layout: Layout, in rect: NSRect, view: NSView, model: AppModel, coverImage: NSImage?,
        images: ImageLoads, isSelected: Bool
    ) {
        let card = shape(in: rect)
        let dark = CellDrawing.isDark(view)
        let links = (view as? any DrawsLinks)?.links

        // The page under the card's translucent gray, so a card that
        // passes over another as it glides hides it.
        Palette.page.setFill()
        card.fill()
        fill.setFill()
        card.fill()

        if layout.cover > 0 {
            let edge = coverInset(compact: layout.compact)
            let coverRect = NSRect(
                x: rect.minX + edge, y: rect.minY + edge, width: rect.width - edge * 2, height: layout.cover - edge)
            NSGraphicsContext.saveGraphicsState()
            shape(in: coverRect, radius: coverRadius).addClip()
            if let coverImage {
                let size = coverImage.size
                let scale = max(coverRect.width / max(size.width, 1), coverRect.height / max(size.height, 1))
                let drawn = NSSize(width: size.width * scale, height: size.height * scale)
                // A PDF's page shows from its top, where its title is;
                // a picture from its middle.
                let top = item.kind == .pdf ? coverRect.minY : coverRect.midY - drawn.height / 2
                coverImage.draw(
                    in: NSRect(x: coverRect.midX - drawn.width / 2, y: top, width: drawn.width, height: drawn.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                CellDrawing.fill(coverRect, CellDrawing.quietFill)
            }
            NSGraphicsContext.restoreGraphicsState()
        }

        let inset = padding(compact: layout.compact)
        let x = rect.minX + inset.x
        let width = rect.width - inset.x * 2
        var y = rect.minY + layout.cover + inset.y
        let titleFont = titleFont(compact: layout.compact)
        let titleHeight = CGFloat(layout.titleLines) * CellDrawing.lineHeight(titleFont)
        // A note locked on its own carries its padlock after its title, as
        // in the Table: right after a title on one line, at the end of the
        // first line of a longer one, which makes room for it.
        let mark = item.isLocked ? CellDrawing.kindMarkWidth(item) : 0
        let titleWidth = CellDrawing.width(of: item.title, font: titleFont)
        let fitsOnOneLine = titleWidth <= width - mark
        CellDrawing.paragraph(
            item.title, font: titleFont, color: .labelColor,
            in: NSRect(x: x, y: y, width: fitsOnOneLine ? width : width - mark, height: titleHeight + textSlack))
        if item.isLocked {
            let firstLine = y + CellDrawing.lineHeight(titleFont) / 2
            CellDrawing.kindMark(
                item, color: .secondaryLabelColor, x: fitsOnOneLine ? x + titleWidth : x + width - mark, midY: firstLine)
        }
        y += titleHeight
        if layout.excerptLines > 0 {
            y += gap
            let height = excerptHeight(layout.excerptLines)
            CellDrawing.paragraph(
                item.excerpt, font: excerptFont, color: .secondaryLabelColor,
                in: NSRect(x: x, y: y, width: width, height: height + textSlack), lineSpacing: excerptLineSpacing)
            y += height
        }
        if !layout.fields.isEmpty {
            y += gap
            CardFields.draw(
                item, fields: layout.fields, style: layout.fieldStyle, x: x, y: y, width: width,
                model: model, images: images, dark: dark, links: links)
        }

        if isSelected { outline(rect) }
    }

    /// The accent outline of the open note's card, inside its edge, as
    /// `choiceOutline` draws it.
    static func outline(_ rect: NSRect) {
        let outline = shape(in: rect.insetBy(dx: 1, dy: 1), radius: radius - 1)
        outline.lineWidth = 2
        CellDrawing.accent.setStroke()
        outline.stroke()
    }
}

/// How many lines the titles and texts of cards take, measured once per
/// width.
@MainActor
final class CardMeasures {
    private struct Entry {
        var title: String
        var excerpt: String
        var width: CGFloat
        var titleLines: Int
        var excerptLines: Int?
    }

    private var entries: [String: Entry] = [:]

    func lines(of item: BaseItem, width: CGFloat, compact: Bool, withExcerpt: Bool) -> (title: Int, excerpt: Int) {
        var entry = entries[item.id]
        if entry == nil || entry?.title != item.title || entry?.excerpt != item.excerpt || entry?.width != width {
            entry = Entry(
                title: item.title, excerpt: item.excerpt, width: width,
                titleLines: max(1, CellDrawing.lines(of: item.title, font: NoteCard.titleFont(compact: compact), width: width, limit: 2)))
        }
        guard var known = entry else { return (1, 0) }
        var excerpt = 0
        if withExcerpt, !item.excerpt.isEmpty {
            if known.excerptLines == nil {
                known.excerptLines = CellDrawing.lines(of: item.excerpt, font: NoteCard.excerptFont, width: width, limit: 4)
            }
            excerpt = known.excerptLines ?? 0
        }
        entries[item.id] = known
        return (known.titleLines, excerpt)
    }
}

// MARK: - Controller

/// A grid of cards, each with an optional cover on top, the title and a
/// few fields. It is AppKit's table with a line per row of cards: only the
/// rows on screen exist, and each draws its cards in one pass.
///
/// Feeds the grid: splits the notes into rows of the view's number of
/// columns, cards stretched to the width, in groups when the view groups
/// them, and turns clicks into opening notes.
@MainActor
final class CardsController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The narrowest a card gets: a narrow window shows fewer columns
    /// than picked rather than cards too thin to read.
    static let minCardWidth: CGFloat = 150
    static let spacing: CGFloat = 16
    static let groupSpacing: CGFloat = 28
    static let headerHeight: CGFloat = 22
    /// Above the first line and below the last, as on the sides.
    static let margin = Theme.wellPadding

    /// What the grid shows.
    struct Content: Equatable {
        var baseID: String
        var view: ViewConfig
        var items: [BaseItem]
        var groups: [ItemGroup]?
        var fields: [FieldDefinition]
        var tagColors: [String: String]
    }

    /// A line of the grid: a group's title or a row of cards, and the space
    /// above and below it.
    struct Line {
        enum Kind {
            case header(value: String?, count: Int)
            case cards([BaseItem])
        }

        var kind: Kind
        var top: CGFloat = 0
        var bottom: CGFloat = 0
    }

    let model: AppModel
    let window: WindowModel
    let scrollView: NSScrollView = PageScrollView()
    let table = CardTableView()
    private var base: SidebarNode?
    private var content: Content?
    private var lines: [Line] = []
    private var lineOfItem: [String: Int] = [:]
    /// The cards arrive in turn as the view shows, and glide to their
    /// new places as the notes change.
    private let moves = CardMoves()
    private var columnCount = 1
    /// Set while the table has no width yet to lay cards out in.
    private var needsRebuild = false
    private var selectedItemID: String?
    private var hoveredItemID: String?
    private let measures = CardMeasures()
    private let images = ImageLoads()
    private var isRefreshPending = false
    /// Whether a cover failed since the cards were last measured.
    private var needsRefit = false

    init(model: AppModel, window: WindowModel) {
        self.model = model
        self.window = window
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("cards"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.controller = self
        table.dataSource = self
        table.delegate = self
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = CellDrawing.well
        table.gridStyleMask = []
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.selectionHighlightStyle = .none
        table.allowsTypeSelect = false
        table.focusRingType = .none
        table.rowSizeStyle = .custom
        table.registerForDraggedTypes([.fileURL])

        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = CellDrawing.well
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        // A cover shown whole takes its own height once decoded; one that
        // failed gives its room back.
        images.loaded = { [weak self] url in
            self?.imagesLoaded(refits: CoverCache.shared.hasFailed(url) || self?.content?.view.coverFormat == .original)
        }
    }

    // MARK: Updates

    func update(_ content: Content, base: SidebarNode, selectedItemID: String?) {
        let isNewPlace = content.baseID != self.content?.baseID || content.view.id != self.content?.view.id
        self.base = base
        let oldSelection = self.selectedItemID
        self.selectedItemID = selectedItemID
        if content != self.content {
            // The cards glide only when the view sorts, filters, groups or
            // lays them out otherwise, or notes come or go: not as a note's
            // values change, which happens often and moves nothing much.
            let old = self.content
            let reorders = !isNewPlace && old.map { $0.view != content.view || Self.order(of: $0) != Self.order(of: content) } == true
            if reorders { moves.glide(from: shownCards()) }
            self.content = content
            if isNewPlace || reorders { hoveredItemID = nil }
            rebuild()
        } else if oldSelection != selectedItemID {
            redraw([oldSelection, selectedItemID])
        }
        if isNewPlace {
            scrollView.scrollToTop()
        }
        if moves.isPending { table.needsLayout = true }
    }

    /// The width cards are laid out in, between the margins.
    private var availableWidth: CGFloat {
        max(0, table.bounds.width - Theme.wellPadding * 2)
    }

    /// The cards share the width between the margins: each line's fill
    /// it, whatever the room. Whole points, so they draw sharp.
    private var cardWidth: CGFloat {
        let columns = CGFloat(max(1, columnCount))
        return max(1, ((availableWidth - Self.spacing * (columns - 1)) / columns).rounded(.down))
    }

    /// The columns the view picked, fewer when the room would make the
    /// cards narrower than `minCardWidth`.
    private func columns(for width: CGFloat) -> Int {
        let picked = content?.view.columnCount ?? ViewConfig.defaultColumnCount
        let fit = Int((width + Self.spacing) / (Self.minCardWidth + Self.spacing))
        return max(1, min(picked, fit))
    }

    /// Splits the notes into lines of cards.
    private func rebuild() {
        guard let content else { return }
        needsRebuild = table.bounds.width == 0
        columnCount = columns(for: availableWidth)
        var lines: [Line] = []
        func addCards(_ items: [BaseItem], after gap: CGFloat) {
            var start = 0
            while start < items.count {
                // Cards shown whole stack in columns, a few lines' worth at a
                // time, so the table still makes only the rows on screen.
                let perLine = isMasonry ? columnCount * Self.masonryRows : columnCount
                let end = min(start + perLine, items.count)
                // The space between lines is shared above and below, so
                // a card grown under the pointer has room.
                lines.append(Line(
                    kind: .cards(Array(items[start..<end])), top: Self.spacing / 2,
                    bottom: end == items.count ? max(gap, Self.spacing / 2) : Self.spacing / 2))
                start = end
            }
        }
        if needsRebuild {
            // Nothing to measure yet: the cards come with the width.
        } else if let groups = content.groups {
            for group in groups {
                lines.append(Line(kind: .header(value: group.value, count: group.items.count), bottom: Self.spacing))
                addCards(group.items, after: Self.groupSpacing)
            }
        } else {
            addCards(content.items, after: 0)
        }
        if !lines.isEmpty {
            lines[0].top = Self.margin
            lines[lines.count - 1].bottom = Self.margin
        }
        self.lines = lines
        lineOfItem = [:]
        for (index, line) in lines.enumerated() {
            if case .cards(let items) = line.kind {
                for item in items { lineOfItem[item.id] = index }
            }
        }
        table.reloadData()
    }

    /// The table took a new width: more or fewer cards fit in a row, or
    /// their titles wrap differently.
    func widthChanged() {
        guard content != nil else { return }
        if needsRebuild || columns(for: availableWidth) != columnCount {
            // More or fewer cards fit in a line, as the note panel opens or
            // closes: they glide to their new places, but not while the
            // window is resized.
            if !needsRebuild, !table.inLiveResize { moves.glide(from: shownCards()) }
            rebuild()
            if moves.isPending { table.needsLayout = true }
        } else {
            // The cards widen with the line, and their covers and titles
            // with them: the lines on screen take their new heights at
            // once, the others once the width settles.
            noteVisibleHeights()
            if !table.inLiveResize { scheduleHeights() }
            placeCards()
            // Laid out again as they glide, they set off again.
            if moves.isPending { table.needsLayout = true }
        }
    }

    /// The lines on screen measured again: few, so it keeps up with a
    /// window being resized.
    private func noteVisibleHeights() {
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        let rows = visible.location..<min(lines.count, visible.location + visible.length)
        guard !rows.isEmpty else { return }
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: rows))
    }

    private var heightsTask: Task<Void, Never>?

    /// Every line measured again once the width has stopped changing for
    /// a moment, as the note panel slides open: once, not at each step.
    private func scheduleHeights() {
        heightsTask?.cancel()
        heightsTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled, !self.table.inLiveResize, !self.lines.isEmpty else { return }
            self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<self.lines.count))
            self.placeCards()
        }
    }

    /// The cards of the lines on screen, at their places again.
    private func placeCards() {
        table.enumerateAvailableRowViews { rowView, row in
            (rowView as? CardRowView)?.showCards(self.cards(ofRow: row), liftedID: self.hoveredItemID)
        }
    }

    /// Draws the cards of these notes again.
    private func redraw(_ ids: [String?]) {
        for id in Set(ids.compactMap { $0 }) {
            cardView(id)?.face.needsDisplay = true
        }
    }

    private func redrawCards() {
        table.enumerateAvailableRowViews { rowView, _ in (rowView as? CardRowView)?.redrawCards() }
    }

    // MARK: Press

    /// The card under the button, which gives a little, as Home's do.
    private weak var pressedCard: CardView?

    private func press(_ item: BaseItem) {
        release(animated: false)
        pressedCard = cardView(item.id)
        pressedCard?.setPressed(true)
    }

    /// The card comes back to its size on `Theme.settle`; at once when it
    /// is dragged away.
    private func release(animated: Bool) {
        pressedCard?.setPressed(false, animated: animated)
        pressedCard = nil
    }

    /// Covers and pictures arrived: the rows on screen draw them, and a
    /// cover that could not be read gives its room back.
    private func imagesLoaded(refits: Bool) {
        if refits { needsRefit = true }
        guard !isRefreshPending else { return }
        isRefreshPending = true
        Task { [weak self] in
            guard let self else { return }
            self.isRefreshPending = false
            // A cover drawn takes the room kept for it: only one that
            // failed, or one shown whole, changes a card's height.
            let refits = self.needsRefit
            self.needsRefit = false
            if refits, !self.lines.isEmpty {
                self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<self.lines.count))
                self.placeCards()
            }
            self.redrawCards()
        }
    }

    // MARK: Cards

    private func coverURL(of item: BaseItem) -> URL? {
        guard let base, let view = content?.view else { return nil }
        return CoverSource.url(for: item, field: view.cover, base: base, model: model)
    }

    /// The note's cover, unless it could not be read.
    private func shownCover(of item: BaseItem) -> URL? {
        coverURL(of: item).flatMap { CoverCache.shared.hasFailed($0) ? nil : $0 }
    }

    /// A card with the fields of the view the note has a value for, and
    /// the room of its cover when the view shows covers, empty when it has
    /// none, so the cards line up.
    private func layout(of item: BaseItem) -> NoteCard.Layout {
        var cover: CGFloat = 0
        if let url = shownCover(of: item) {
            cover = NoteCard.coverRoom(aspect: coverAspect(url), width: cardWidth, compact: false)
        } else if let view = content?.view, view.cover != nil {
            cover = NoteCard.coverRoom(aspect: view.coverAspect, width: cardWidth, compact: false)
        }
        return NoteCard.layout(
            item, fields: content?.fields ?? [], fieldStyle: content?.view.shownFieldStyle ?? .detailed, width: cardWidth,
            cover: cover, compact: false, showsContent: content?.view.isContentShown ?? true, measures: measures)
    }

    /// A cover's height for each point of its width: the view's format's,
    /// or, shown whole, the picture's own once it is decoded.
    private func coverAspect(_ url: URL) -> Double {
        guard let view = content?.view else { return ViewConfig.defaultCoverRatio }
        if view.coverFormat == .original, let ratio = CoverCache.shared.originalRatio(of: url) { return ratio }
        return view.coverAspect
    }

    /// The height of the tallest card of a line, which each of its cards
    /// takes.
    private func cardsHeight(_ items: [BaseItem]) -> CGFloat {
        items.map { layout(of: $0).height }.max() ?? 0
    }

    /// Whether the cards keep their own heights, as Home's do: with covers
    /// shown whole, each card goes under the shortest column, and none
    /// grows to the tallest of its line.
    private var isMasonry: Bool {
        guard let view = content?.view else { return false }
        return view.cover != nil && view.coverFormat == .original
    }

    /// How many lines of cards one row of the table holds, stacked.
    private static let masonryRows = 6

    /// Where the cards of a line go, below `top`: side by side at the
    /// tallest one's height, or stacked in columns at their own.
    private func frames(of items: [BaseItem], top: CGFloat) -> [NSRect] {
        guard isMasonry else {
            let height = cardsHeight(items)
            return items.indices.map { cardRect($0, height: height, top: top) }
        }
        var bottoms = Array(repeating: top, count: max(1, columnCount))
        return items.map { item in
            let column = bottoms.indices.min { bottoms[$0] < bottoms[$1] } ?? 0
            let rect = cardRect(column, height: layout(of: item).height, top: bottoms[column])
            bottoms[column] = rect.maxY + Self.spacing
            return rect
        }
    }

    /// The height a line's cards take.
    private func linesHeight(_ items: [BaseItem]) -> CGFloat {
        guard isMasonry else { return cardsHeight(items) }
        return frames(of: items, top: 0).map(\.maxY).max() ?? 0
    }

    private func cardRect(_ index: Int, height: CGFloat, top: CGFloat) -> NSRect {
        NSRect(
            x: Theme.wellPadding + CGFloat(index) * (cardWidth + Self.spacing), y: top,
            width: cardWidth, height: height)
    }

    /// Draws a group's title in its row; cards draw themselves.
    func drawHeader(row: Int, in view: NSView) {
        guard row < lines.count, case .header(let value, let count) = lines[row].kind,
              let groupBy = content?.view.groupBy
        else { return }
        CellDrawing.groupTitle(
            value, field: ViewEngine.field(groupBy, in: base?.config), count: count, model: model,
            dark: CellDrawing.isDark(view), x: Theme.wellPadding, midY: lines[row].top + Self.headerHeight / 2,
            maxX: view.bounds.width - Theme.wellPadding)
    }

    /// The cards of a line, where they are in its row.
    private func cards(ofRow row: Int) -> [(id: String, frame: NSRect)] {
        guard row < lines.count, case .cards(let items) = lines[row].kind else { return [] }
        return zip(items, frames(of: items, top: lines[row].top)).map { item, frame in (item.id, frame) }
    }

    /// A note's card in its `CardView`.
    func drawCard(_ id: String, in rect: NSRect, view: NSView) {
        guard let row = lineOfItem[id], row < lines.count, case .cards(let items) = lines[row].kind,
              let item = items.first(where: { $0.id == id })
        else { return }
        let card = layout(of: item)
        let cover = card.cover > 0 ? shownCover(of: item).flatMap { images.image($0, maxPixel: coverPixels) } : nil
        NoteCard.draw(
            item, layout: card, in: rect, view: view, model: model,
            coverImage: cover, images: images, isSelected: item.id == selectedItemID)
    }

    /// The pixels a cover is decoded at: enough for a wide card on a Retina
    /// screen, in steps, so a resize does not decode them again each time.
    private var coverPixels: Int {
        cardWidth <= 350 ? 700 : cardWidth <= 700 ? 1400 : 2100
    }

    /// A note's card, if its line is on screen.
    private func cardView(_ id: String) -> CardView? {
        guard let row = lineOfItem[id], let rowView = table.rowView(atRow: row, makeIfNecessary: false) as? CardRowView
        else { return nil }
        return rowView.cards.first { $0.id == id }
    }

    /// The cards on screen, as laid out.
    private func shownCards() -> [CardView] {
        guard table.window != nil, !lines.isEmpty else { return [] }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return [] }
        var cards: [CardView] = []
        for row in visible.location..<(visible.location + visible.length) where row < lines.count {
            if let rowView = table.rowView(atRow: row, makeIfNecessary: true) as? CardRowView { cards += rowView.cards }
        }
        return cards
    }

    /// The note whose card is under a point of the table.
    private func item(at point: NSPoint) -> BaseItem? {
        let row = table.row(at: point)
        guard row >= 0, row < lines.count, case .cards(let items) = lines[row].kind else { return nil }
        let origin = table.rect(ofRow: row).origin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        for (item, frame) in zip(items, frames(of: items, top: lines[row].top)) where frame.contains(local) {
            return item
        }
        return nil
    }

    // MARK: Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        lines.count
    }

    /// Files from the Finder held over the view: the whole view lights,
    /// and they are copied into the base.
    func tableView(
        _ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        let operation = FileDrop.operation(for: info, base: base)
        if operation.isEmpty {
            table.hideDropHighlight()
        } else {
            tableView.setDropRow(-1, dropOperation: .on)
            table.showDropHighlight()
        }
        return operation
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        table.hideDropHighlight()
        return FileDrop.accept(info, model: model, base: base)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        let line = lines[row]
        switch line.kind {
        case .header:
            return line.top + Self.headerHeight + line.bottom
        case .cards(let items):
            return max(1, line.top + linesHeight(items) + line.bottom)
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: CardRowView.identifier, owner: nil) as? CardRowView ?? CardRowView()
        rowView.identifier = CardRowView.identifier
        rowView.controller = self
        rowView.showCards(cards(ofRow: row), liftedID: hoveredItemID)
        if row < lines.count {
            switch lines[row].kind {
            case .header(let value, let count):
                rowView.speak("\(value ?? String(localized: "None")), \(Counts.notes(count))", role: .row)
            case .cards(let items):
                rowView.speak(items.map(\.spokenLabel).joined(separator: "; "), role: .row)
            }
        }
        rowView.needsDisplay = true
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        nil
    }

    // MARK: Pointer

    @objc private func clipViewScrolled(_ notification: Notification) {
        updateHoverFromMouse()
    }

    func hover(at point: NSPoint?) {
        let hovered = point.flatMap { item(at: $0) }
        guard hovered?.id != hoveredItemID else { return }
        let old = hoveredItemID
        hoveredItemID = hovered?.id
        // It grows; the one it left settles back.
        old.flatMap { cardView($0) }?.setLifted(false)
        hovered.flatMap { cardView($0.id) }?.setLifted(true)
        window.preload(hovered: hovered)
    }

    /// The notes in the order the grid shows them.
    private static func order(of content: Content) -> [String] {
        content.groups.map { $0.flatMap { $0.items.map(\.id) } } ?? content.items.map(\.id)
    }

    private func updateHoverFromMouse() {
        guard let window = table.window else { return }
        let point = table.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover(at: table.visibleRect.contains(point) ? point : nil)
    }

    /// A click opens the note, or the link clicked on its card; a double
    /// click opens it in its own window, and a drag carries it to another
    /// base or view.
    func mouseDown(_ event: NSEvent) {
        let point = table.convert(event.locationInWindow, from: nil)
        table.window?.makeFirstResponder(table)
        guard let item = self.item(at: point) else { return }
        if event.clickCount == 1, let url = table.drawnLink(at: point) {
            if let drag = DragSource.dragStart(after: event, in: table.window) {
                DragSource.drag(item, from: table, event: drag, source: self)
            } else {
                NSWorkspace.shared.open(url)
            }
            return
        }
        if event.clickCount == 2 {
            if item.kind != .locked { model.openInNewWindow(item) }
            return
        }
        press(item)
        if let drag = DragSource.dragStart(after: event, in: table.window) {
            release(animated: false)
            DragSource.drag(item, from: table, event: drag, source: self)
            return
        }
        release(animated: true)
        model.open(item)
    }

    func menu(for event: NSEvent) -> NSMenu? {
        let point = table.convert(event.locationInWindow, from: nil)
        if let item = self.item(at: point) {
            return MenuBuilder.menu(model.noteMenu(for: item))
        }
        let row = table.row(at: point)
        guard row >= 0, row < lines.count, case .header(let value?, _) = lines[row].kind,
              let groupBy = content?.view.groupBy, ViewEngine.field(groupBy, in: base?.config).type.hasOptions
        else { return nil }
        return MenuBuilder.menu([model.colorMenu(selected: model.vaultConfig.tagColors[value], allowsAutomatic: true) { [weak self] color in
            self?.model.setTagColor(color, for: value)
        }])
    }
}

extension CardsController: NSDraggingSource {
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy, .generic] : .copy
    }
}

/// Dragging a note out of an AppKit view, as the table does.
@MainActor
enum DragSource {
    /// Waits for the button to come up; returns the drag event if the
    /// pointer moved enough to drag instead.
    static func dragStart(after down: NSEvent, in window: NSWindow?) -> NSEvent? {
        guard let window else { return nil }
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp { return nil }
            let dx = next.locationInWindow.x - down.locationInWindow.x
            let dy = next.locationInWindow.y - down.locationInWindow.y
            if dx * dx + dy * dy > 16 { return next }
        }
        return nil
    }

    /// Starts dragging a note, shown as its icon and title.
    static func drag(_ item: BaseItem, from view: NSView, event: NSEvent, source: any NSDraggingSource) {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(DragPayload.item(item.id).text, forType: .string)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let image = DragImage.make(title: item.title, systemImage: item.kind.symbol)
        let point = view.convert(event.locationInWindow, from: nil)
        draggingItem.setDraggingFrame(
            NSRect(origin: NSPoint(x: point.x - 14 - DragImage.margin, y: point.y - image.size.height / 2), size: image.size), contents: image)
        _ = view.beginDraggingSession(with: [draggingItem], event: event, source: source)
    }

    /// The notes dragged in, from Agate or as Agate wrote them.
    static func itemIDs(in info: any NSDraggingInfo) -> [String] {
        (info.draggingPasteboard.pasteboardItems ?? []).compactMap { pasteboardItem in
            guard let text = pasteboardItem.string(forType: .string), let payload = try? DragPayload(text: text),
                  payload.kind == .item
            else { return nil }
            return payload.id
        }
    }
}

// MARK: - Views

/// The table of the grid: clicks, the menu and the pointer go to the
/// controller.
final class CardTableView: DropTableView {
    weak var controller: CardsController?
    private var tracking: NSTrackingArea?

    override func setFrameSize(_ newSize: NSSize) {
        let isWider = newSize.width != frame.width
        super.setFrameSize(newSize)
        if isWider { controller?.widthChanged() }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        controller?.widthChanged()
    }

    override func layout() {
        super.layout()
        controller?.didLayout()
    }

    /// Shown again, back from Home, its cards arrive if they were to.
    override func viewDidUnhide() {
        super.viewDidUnhide()
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    override func mouseDown(with event: NSEvent) {
        if let controller {
            controller.mouseDown(event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.menu(for: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self,
            userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        controller?.hover(at: convert(event.locationInWindow, from: nil))
        updateLinkCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        controller?.hover(at: nil)
        updateLinkCursor(for: nil)
    }
}

/// A line of the grid: its group's title, which it draws, or its cards,
/// each a `CardView`.
final class CardRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("CardRowView")
    weak var controller: CardsController?
    private(set) var cards: [CardView] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        // A card under the pointer grows past the line.
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// The line's cards, at their places in the row.
    func showCards(_ places: [(id: String, frame: NSRect)], liftedID: String?) {
        while cards.count < places.count {
            let card = CardView()
            card.face.drawing = { [weak self, weak card] rect, face in
                guard let self, let card else { return }
                self.controller?.drawCard(card.id, in: rect, view: face)
            }
            addSubview(card)
            cards.append(card)
        }
        while cards.count > places.count { cards.removeLast().removeFromSuperview() }
        for (card, place) in zip(cards, places) {
            card.show(place.id, frame: place.frame, isLifted: place.id == liftedID)
        }
    }

    func redrawCards() {
        for card in cards { card.face.needsDisplay = true }
    }

    /// Nothing under the cards, so one grown under the pointer shows
    /// over the next line.
    override func drawBackground(in dirtyRect: NSRect) {
        guard let table = superview as? NSTableView else { return }
        let row = table.row(for: self)
        if row >= 0 { controller?.drawHeader(row: row, in: self) }
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

extension CardsController: CardsPage {
    func enterCards() {
        moves.arrive()
        table.needsLayout = true
    }

    /// The table laid out its rows: the cards move as asked, each from
    /// the row it is in now.
    func didLayout() {
        guard moves.isPending, !needsRebuild, table.window != nil, !scrollView.isHiddenOrHasHiddenAncestor else { return }
        moves.apply(to: shownCards())
    }
}

extension CardsController: NotesPage {
    func pageWillHide() {
        hover(at: nil)
        release(animated: false)
    }

    func openItemDidChange(_ id: String?) {
        let old = selectedItemID
        guard id != old else { return }
        selectedItemID = id
        redraw([old, id])
    }

    func baseDidMove(to id: String) {
        base?.id = id
        content?.baseID = id
    }
}
