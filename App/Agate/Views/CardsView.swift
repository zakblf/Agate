import AppKit
import SwiftUI
import VaultKit

// MARK: - Card

/// A note drawn as a card, as Home's and the iPhone's: a thin line around
/// it, its cover across the top from edge to edge, and under it the title on
/// up to two lines and the view's fields, in its style (`CardFields`), the
/// start of the text among them, on two lines with covers and four without.
/// A note without a cover has the start of its text in its place
/// (`NoteFace`), so every card is laid out alike; compact cards, on the
/// board, keep none and have smaller margins, and neither do cards whose
/// covers are shown whole. As a line of a List, a card is on gray under the pointer, and on
/// the accent's light fill while its note is open, its line then in the
/// accent.
@MainActor
enum NoteCard {
    /// Between the title and the fields.
    static let gap: CGFloat = 8
    /// The title, as large as on Home's cards; a little smaller on the
    /// board's.
    static func titleFont(compact: Bool) -> NSFont {
        .systemFont(ofSize: compact ? 14 : 15, weight: .semibold)
    }
    /// Room under a paragraph's last line: text drawing adds line spacing
    /// the measured height leaves out, and drops a line that does not fit.
    static let textSlack: CGFloat = 4

    /// Around the words: across, then above and below.
    static func padding(compact: Bool) -> NSSize {
        compact ? NSSize(width: 11, height: 9) : NSSize(width: 14, height: 12)
    }
    static let radius = Theme.cardRadius

    static func shape(in rect: NSRect, radius: CGFloat = Theme.cardRadius) -> NSBezierPath {
        NSBezierPath(cgPath: RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath)
    }

    /// The room a cover takes at the top of a card of `width`: as tall as
    /// `aspect` of it.
    static func coverRoom(aspect: Double, width: CGFloat) -> CGFloat { (width * aspect).rounded() }

    /// What a card shows, measured for its width.
    @MainActor
    struct Layout {
        var cover: CGFloat
        var titleLines: Int
        /// The lines the start of the text takes, among the fields.
        var textLines: Int
        /// The fields the card shows, and how.
        var fields: [FieldDefinition]
        var fieldStyle: FieldStyle
        var fieldsHeight: CGFloat
        var compact: Bool

        var height: CGFloat {
            var height = cover + NoteCard.padding(compact: compact).height * 2
            height += CGFloat(titleLines) * CellDrawing.lineHeight(NoteCard.titleFont(compact: compact))
            if !fields.isEmpty {
                height += NoteCard.gap + fieldsHeight
            }
            return height
        }
    }

    /// The card of a note at a width; `cover` is the room kept for a cover
    /// (`coverRoom`), 0 for none. The `fields` show in `fieldStyle`.
    static func layout(
        _ item: BaseItem, fields: [FieldDefinition], fieldStyle: FieldStyle, width: CGFloat, cover: CGFloat, compact: Bool,
        measures: CardMeasures
    ) -> Layout {
        let textWidth = width - padding(compact: compact).width * 2
        let hasText = fields.contains { CardFields.isText($0) }
        let lines = measures.lines(
            of: item, width: textWidth, compact: compact, textLimit: hasText ? (cover > 0 ? 2 : 4) : 0)
        let shown = CardFields.shown(item, fields, textLines: lines.text)
        return Layout(
            cover: cover, titleLines: lines.title, textLines: lines.text, fields: shown, fieldStyle: fieldStyle,
            fieldsHeight: CardFields.height(
                item, fields: shown, textLines: lines.text, style: fieldStyle, width: textWidth),
            compact: compact)
    }

    /// Draws a card in `rect`, in a flipped view. The place of a cover is
    /// gray until `coverImage` is read; without one, it shows `face`.
    static func draw(
        _ item: BaseItem, layout: Layout, in rect: NSRect, view: NSView, model: AppModel,
        coverImage: NSImage?, face: NoteFace? = nil, isSelected: Bool, isHovered: Bool
    ) {
        let dark = view.effectiveAppearance.isDark
        let links = (view as? any DrawsLinks)?.links

        // The page's own color, so a card that passes over another as it
        // glides hides it, then what says it is open or under the pointer.
        let ground = shape(in: rect)
        Palette.page.setFill()
        ground.fill()
        if isSelected || isHovered {
            (isSelected ? CellDrawing.accentFill : CellDrawing.hover).setFill()
            ground.fill()
        }

        let coverRect = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: layout.cover)
        if layout.cover > 0 {
            NSGraphicsContext.saveGraphicsState()
            ground.addClip()
            NSBezierPath(rect: coverRect).addClip()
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
                if let face, let context = NSGraphicsContext.current?.cgContext {
                    NoteFaceCache.draw(face, in: coverRect, context: context, isDark: dark)
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        edge(rect, isSelected: isSelected)

        let inset = padding(compact: layout.compact)
        let x = rect.minX + inset.width
        let width = rect.width - inset.width * 2
        var y = rect.minY + layout.cover + inset.height
        let titleFont = titleFont(compact: layout.compact)
        let titleHeight = CGFloat(layout.titleLines) * CellDrawing.lineHeight(titleFont)
        // Its padlock, or its kind, after its title, as in the Table: right after a title on one line, at the end of the
        // first line of a longer one, which makes room for it.
        let mark = CellDrawing.kindMarkWidth(item)
        let titleWidth = CellDrawing.width(of: item.title, font: titleFont)
        let fitsOnOneLine = titleWidth <= width - mark
        CellDrawing.paragraph(
            item.title, font: titleFont, color: .labelColor,
            in: NSRect(x: x, y: y, width: fitsOnOneLine ? width : width - mark, height: titleHeight + textSlack))
        if mark > 0 {
            let firstLine = y + CellDrawing.lineHeight(titleFont) / 2
            CellDrawing.kindMark(
                item, color: Palette.secondaryText, x: fitsOnOneLine ? x + titleWidth : x + width - mark, midY: firstLine)
        }
        y += titleHeight
        if !layout.fields.isEmpty {
            y += gap
            CardFields.draw(
                item, fields: layout.fields, textLines: layout.textLines, style: layout.fieldStyle, x: x, y: y, width: width,
                model: model, dark: dark, links: links)
        }
    }

    /// The thin line of a card, inside its edge, over its cover's too; in
    /// the accent, a little thicker, while its note is open.
    private static func edge(_ rect: NSRect, isSelected: Bool) {
        let width = isSelected ? 1.5 : Theme.lineWidth
        let line = shape(in: rect.insetBy(dx: width / 2, dy: width / 2), radius: radius - width / 2)
        line.lineWidth = width
        (isSelected ? CellDrawing.accent : Palette.border).setStroke()
        line.stroke()
    }
}

/// How many lines the titles and texts of cards take, measured once per
/// width.
@MainActor
final class CardMeasures {
    /// What the lines were counted for.
    private struct Subject: Equatable {
        let title: String
        let excerpt: String
        let width: CGFloat
        let isCompact: Bool
        /// The room its padlock takes at the end of the title.
        let mark: CGFloat
    }

    private struct Entry {
        let subject: Subject
        let titleLines: Int
        var textLines: Int?
    }

    private var entries: [String: Entry] = [:]

    func lines(of item: BaseItem, width: CGFloat, compact: Bool, textLimit: Int) -> (title: Int, text: Int) {
        let subject = Subject(
            title: item.title, excerpt: item.excerpt, width: width, isCompact: compact,
            mark: CellDrawing.kindMarkWidth(item))
        var known = entries[item.id].flatMap { $0.subject == subject ? $0 : nil } ?? Entry(
            subject: subject, titleLines: max(1, CellDrawing.lines(
                of: item.title, font: NoteCard.titleFont(compact: compact), width: width - subject.mark, limit: 2)))
        var text = 0
        if textLimit > 0, !item.excerpt.isEmpty {
            if known.textLines == nil {
                known.textLines = CellDrawing.lines(of: item.plainExcerpt, font: CardFields.textFont, width: width, limit: 4)
            }
            text = min(known.textLines ?? 0, textLimit)
        }
        // Those of the bases shown before are let go.
        if entries.count > 5000 { entries = [:] }
        entries[item.id] = known
        return (known.titleLines, text)
    }
}

// MARK: - Controller

/// A grid of cards, each with an optional cover on top, the title and a
/// few fields. It is AppKit's table with a line per row of cards: only the
/// rows on screen exist, and each draws its cards in one pass.
///
/// Feeds the grid: splits the notes into rows of the view's number of
/// columns, cards stretched to the width, and turns clicks into opening
/// notes. Grouped, they show on a board instead (`BoardController`).
@MainActor
final class CardsController: NSObject, NoteTablePointer, NSTableViewDataSource, NSTableViewDelegate {
    /// The narrowest a card gets: a narrow window shows fewer columns
    /// than picked rather than cards too thin to read.
    static let minCardWidth: CGFloat = 150
    static let spacing: CGFloat = 16
    /// Above the first line and below the last, as on the sides.
    static let margin = Theme.wellPadding

    /// What the grid shows.
    struct Content: Equatable {
        var baseID: String
        var view: ViewConfig
        var items: [BaseItem]
        var fields: [FieldDefinition]
        var tagColors: [String: String]
    }

    /// A row of cards, and the space above and below it.
    struct Line {
        var items: [BaseItem]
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
    /// The table's width when its cards were last laid out for one.
    private var laidWidth: CGFloat = 0
    private var selectedItemID: String?
    private var hoveredItemID: String?
    private let measures = CardMeasures()
    private let images = ImageLoads()
    private var isRefreshPending = false
    /// Whether a cover failed since the cards were last measured.
    private var needsRefit = false
    private var itemByID: [String: BaseItem] = [:]
    /// Cached card frames in masonry mode (row 0), parallel to `lines[0].items`.
    private var masonryFrames: [NSRect] = []
    /// Column assigned to each masonry item, parallel to `masonryFrames`.
    private var masonryColumns: [Int] = []
    /// Total height of the masonry cards inside row 0, between its margins.
    private var masonryCardsHeight: CGFloat = 0
    /// Last measured words height (card height minus cover), reused off-screen during live resize.
    private var masonryWordHeights: [String: CGFloat] = [:]
    /// Highest item index shown on screen since the last full masonry layout.
    private var masonryLockedThrough = -1
    /// Card IDs currently placed in row 0 in masonry, so scroll updates only on change.
    private var masonryVisibleIDs: [String] = []
    private var masonryNeedsFullMeasure = false
    private var isUpdatingHeights = false
    private var isAdjustingScroll = false

    init(model: AppModel, window: WindowModel) {
        self.model = model
        self.window = window
        super.init()
        table.useOneColumn()
        table.controller = self
        table.pointer = self
        table.dataSource = self
        table.delegate = self
        table.fill(scrollView, background: CellDrawing.well)
        table.registerForDraggedTypes([.fileURL])
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        // A cover shown whole takes its own height once decoded; one that
        // failed gives its room back.
        images.loaded = { [weak self] url in
            self?.imagesLoaded(refits: CoverCache.shared.hasFailed(url) || self?.content?.view.coverFormat == .original)
        }
        images.webImagesChanged = { [weak self] in self?.imagesLoaded(refits: true) }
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
            let reorders = !isNewPlace && old.map { $0.view != content.view || $0.items.map(\.id) != content.items.map(\.id) } == true
            if reorders { moves.glide(from: shownCards()) }
            self.content = content
            masonryWordHeights = [:]
            if isNewPlace {
                isAdjustingScroll = true
                scrollView.scrollToTop()
                isAdjustingScroll = false
            }
            if isNewPlace || reorders { hoveredItemID = nil }
            rebuild()
        } else if oldSelection != selectedItemID {
            redraw([oldSelection, selectedItemID])
        }
        if isNewPlace {
            isAdjustingScroll = true
            scrollView.scrollToTop()
            isAdjustingScroll = false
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
        heightsTask?.cancel()
        needsRebuild = table.bounds.width == 0
        columnCount = columns(for: availableWidth)
        masonryFrames = []
        masonryColumns = []
        masonryCardsHeight = 0
        masonryLockedThrough = -1
        masonryVisibleIDs = []
        masonryNeedsFullMeasure = false
        var lines: [Line] = []
        // Nothing to measure yet without a width: the cards come with it.
        if !needsRebuild, !content.items.isEmpty {
            if isMasonry {
                // One row holds all cards so columns run continuously without
                // block boundaries; only cards near the screen exist.
                lines = [Line(items: content.items, top: Self.margin, bottom: Self.margin)]
            } else {
                for start in stride(from: 0, to: content.items.count, by: columnCount) {
                    // The space between lines is shared above and below, so a card
                    // grown under the pointer has room.
                    lines.append(Line(
                        items: Array(content.items[start..<min(start + columnCount, content.items.count)]),
                        top: Self.spacing / 2, bottom: Self.spacing / 2))
                }
                lines[0].top = Self.margin
                lines[lines.count - 1].bottom = Self.margin
            }
        }
        self.lines = lines
        laidWidth = table.bounds.width
        lineOfItem = [:]
        itemByID = [:]
        itemByID.reserveCapacity(content.items.count)
        for (index, line) in lines.enumerated() {
            for item in line.items {
                lineOfItem[item.id] = index
                itemByID[item.id] = item
            }
        }
        isUpdatingHeights = true
        table.reloadData()
        isUpdatingHeights = false
        if table.bounds.width != laidWidth { table.needsLayout = true }
    }

    /// Lays the cards out again when the table no longer has the width they
    /// were laid out for, however it came by its new one.
    func fitWidth() {
        guard !isUpdatingHeights else { return }
        if table.bounds.width != laidWidth { widthChanged() }
    }

    /// The table took a new width: more or fewer cards fit in a row, or
    /// their titles wrap differently.
    func widthChanged() {
        guard content != nil else { return }
        // Noted first: the heights asked for below may resize the table,
        // which comes back here.
        let oldWidth = laidWidth
        laidWidth = table.bounds.width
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
            // once, the others once the width settles. They glide as the
            // note panel opens or closes, not as its edge is dragged.
            if !table.inLiveResize, abs(laidWidth - oldWidth) > 100 { moves.glide(from: shownCards()) }
            noteVisibleHeights()
            if !table.inLiveResize { scheduleHeights() }
            if !isMasonry { placeCards() }
            // Laid out again as they glide, they set off again.
            if moves.isPending { table.needsLayout = true }
        }
    }

    /// Live resize ended: measures every card at the final width.
    func endLiveResize() {
        guard content != nil else { return }
        if table.bounds.width != laidWidth { widthChanged() }
        heightsTask?.cancel()
        if isMasonry {
            if masonryNeedsFullMeasure {
                refitMasonry(keepColumns: false, fastOffscreen: false)
            }
        } else if !lines.isEmpty {
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<lines.count))
            placeCards()
        }
    }

    /// The lines on screen measured again: few, so it keeps up with a
    /// window being resized.
    private func noteVisibleHeights() {
        if isMasonry {
            refitMasonry(keepColumns: false, fastOffscreen: true)
            return
        }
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
            if self.isMasonry {
                self.refitMasonry(keepColumns: false, fastOffscreen: false)
            } else {
                self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<self.lines.count))
                self.placeCards()
            }
        }
    }

    /// The cards of the lines on screen, at their places again.
    private func placeCards() {
        table.enumerateAvailableRowViews { rowView, row in
            guard let cardRow = rowView as? CardRowView else { return }
            let places = self.cards(ofRow: row)
            cardRow.showCards(places, redraw: true)
            if self.isMasonry, row == 0 {
                self.masonryVisibleIDs = places.map(\.id)
                self.speakMasonry(cardRow, places: places)
            }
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
    private var pressedItemID: String?

    private func press(_ item: BaseItem) {
        release(animated: false)
        pressedItemID = item.id
        pressedCard = cardView(item.id)
        pressedCard?.setPressed(true)
    }

    /// The card comes back to its size on `Theme.settle`; at once when it
    /// is dragged away.
    private func release(animated: Bool) {
        if let card = pressedCard, card.id == pressedItemID {
            card.setPressed(false, animated: animated)
        } else if let id = pressedItemID {
            cardView(id)?.setPressed(false, animated: animated)
        }
        pressedCard = nil
        pressedItemID = nil
    }

    /// Covers and pictures arrived: the rows on screen draw them, and a
    /// cover that could not be read leaves its place empty.
    private func imagesLoaded(refits: Bool) {
        if refits { needsRefit = true }
        guard !isRefreshPending else { return }
        isRefreshPending = true
        Task { [weak self] in
            guard let self else { return }
            self.isRefreshPending = false
            // A cover drawn takes the room kept for it: only one shown
            // whole, or a file's that failed in a view without covers,
            // changes a card's height.
            let refits = self.needsRefit
            self.needsRefit = false
            if refits, !self.lines.isEmpty {
                if self.isMasonry {
                    self.refitMasonry(keepColumns: true, fastOffscreen: self.table.inLiveResize)
                } else {
                    self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<self.lines.count))
                    self.placeCards()
                }
            }
            self.redrawCards()
        }
    }

    // MARK: Cards

    private func shownCover(of item: BaseItem) -> URL? {
        guard let base, let view = content?.view else { return nil }
        return CoverSource.shown(for: item, field: view.cover, base: base, model: model)
    }

    /// A card with the fields of the view, and the room of a cover: in a view that shows them, for a note without
    /// one too, unless they are shown whole, each at its own height.
    private func layout(of item: BaseItem) -> NoteCard.Layout {
        let cover = coverHeight(of: item)
        return NoteCard.layout(
            item, fields: content?.fields ?? [], fieldStyle: content?.view.shownFieldStyle ?? .detailed, width: cardWidth,
            cover: cover, compact: false, measures: measures)
    }

    /// A cover's height for each point of its width: the view's format's,
    /// or, shown whole, the picture's own once it is decoded.
    private func coverAspect(_ url: URL?) -> Double {
        guard let view = content?.view else { return ViewConfig.defaultCoverRatio }
        if view.coverFormat == .original, let url, let ratio = CoverCache.shared.originalRatio(of: url) { return ratio }
        return view.coverAspect
    }

    private func coverHeight(of item: BaseItem) -> CGFloat {
        let url = shownCover(of: item)
        guard url != nil || content?.view.cover != nil && !isMasonry else { return 0 }
        return NoteCard.coverRoom(aspect: coverAspect(url), width: cardWidth)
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

    /// Computes and caches the frame of every card in masonry mode (row 0).
    /// When `keepColumns` is true, cards up through `masonryLockedThrough` keep
    /// their column so decoded covers never make seen cards jump sideways. When
    /// `fastOffscreen` is true, off-screen cards reuse their last measured text
    /// height plus the cover at the new width.
    private func computeMasonryFrames(keepColumns: Bool, fastOffscreen: Bool) {
        guard isMasonry, let line = lines.first else {
            masonryFrames = []
            masonryColumns = []
            masonryCardsHeight = 0
            masonryNeedsFullMeasure = false
            return
        }
        let columns = max(1, columnCount)
        let oldFrames = masonryFrames
        let oldColumns = masonryColumns
        let visible = fastOffscreen ? table.visibleRect : .null
        var bottoms = Array(repeating: line.top, count: columns)
        var frames: [NSRect] = []
        var cols: [Int] = []
        frames.reserveCapacity(line.items.count)
        cols.reserveCapacity(line.items.count)
        var usedEstimate = false
        for (index, item) in line.items.enumerated() {
            let column: Int
            if keepColumns, index <= masonryLockedThrough, index < oldColumns.count, oldColumns[index] < columns {
                column = oldColumns[index]
            } else {
                column = bottoms.indices.min { bottoms[$0] < bottoms[$1] } ?? 0
            }
            let top = bottoms[column]
            let height: CGFloat
            if fastOffscreen, let words = masonryWordHeights[item.id] {
                let estimated = coverHeight(of: item) + words
                let candidate = cardRect(column, height: estimated, top: top)
                let wasVisible = index < oldFrames.count && oldFrames[index].intersects(visible)
                if candidate.intersects(visible) || wasVisible {
                    let measured = layout(of: item)
                    masonryWordHeights[item.id] = measured.height - measured.cover
                    height = measured.height
                } else {
                    height = estimated
                    usedEstimate = true
                }
            } else {
                let measured = layout(of: item)
                masonryWordHeights[item.id] = measured.height - measured.cover
                height = measured.height
            }
            let rect = cardRect(column, height: height, top: top)
            frames.append(rect)
            cols.append(column)
            bottoms[column] = rect.maxY + Self.spacing
        }
        masonryFrames = frames
        masonryColumns = cols
        let lowest = frames.map(\.maxY).max() ?? line.top
        masonryCardsHeight = max(0, lowest - line.top)
        masonryNeedsFullMeasure = usedEstimate
    }

    private func ensureMasonryFrames(fastOffscreen: Bool = false) {
        guard isMasonry, let line = lines.first, masonryFrames.count != line.items.count else { return }
        computeMasonryFrames(keepColumns: false, fastOffscreen: fastOffscreen)
    }

    /// First visible masonry card to keep stationary when cards above change
    /// height; nil at the top of the page.
    private func masonryAnchor() -> (index: Int, minY: CGFloat)? {
        let topOffset = -scrollView.contentInsets.top
        guard scrollView.contentView.bounds.minY > topOffset + 0.5, !masonryFrames.isEmpty else { return nil }
        let visible = table.visibleRect
        guard !visible.isEmpty else { return nil }
        let top = max(visible.minY, scrollView.contentView.bounds.minY + scrollView.contentInsets.top)
        let area = visible.maxY > top ? NSRect(x: visible.minX, y: top, width: visible.width, height: visible.maxY - top) : visible
        var best: (index: Int, frame: NSRect)?
        for index in masonryFrames.indices {
            let frame = masonryFrames[index]
            guard frame.maxY > area.minY, frame.minY < area.maxY else { continue }
            if let current = best {
                if frame.minY < current.frame.minY || (frame.minY == current.frame.minY && frame.minX < current.frame.minX) {
                    best = (index, frame)
                }
            } else {
                best = (index, frame)
            }
        }
        return best.map { ($0.index, $0.frame.minY) }
    }

    private func refitMasonry(keepColumns: Bool, fastOffscreen: Bool) {
        guard isMasonry, !lines.isEmpty else { return }
        let anchor = masonryAnchor()
        let oldFrames = masonryFrames
        let oldHeight = masonryCardsHeight
        computeMasonryFrames(keepColumns: keepColumns, fastOffscreen: fastOffscreen)
        guard masonryFrames != oldFrames || masonryCardsHeight != oldHeight else { return }
        if masonryCardsHeight != oldHeight {
            isUpdatingHeights = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: 0))
            }
            isUpdatingHeights = false
            if table.bounds.width != laidWidth { table.needsLayout = true }
        }
        if let anchor, anchor.index < masonryFrames.count {
            let delta = masonryFrames[anchor.index].minY - anchor.minY
            if abs(delta) > 0.5 {
                let clip = scrollView.contentView
                let topOffset = -scrollView.contentInsets.top
                let maxY = max(topOffset, table.bounds.height - clip.bounds.height + scrollView.contentInsets.bottom)
                let nextY = min(max(clip.bounds.minY + delta, topOffset), maxY)
                if abs(nextY - clip.bounds.minY) > 0.5 {
                    isAdjustingScroll = true
                    clip.scroll(to: NSPoint(x: clip.bounds.minX, y: nextY))
                    scrollView.reflectScrolledClipView(clip)
                    isAdjustingScroll = false
                }
            }
        }
        placeCards()
    }

    /// Visible rect expanded by one screen height above and below, for masonry
    /// card virtualization.
    private var masonryWindow: NSRect {
        var visible = table.visibleRect
        if visible.isEmpty {
            let clip = scrollView.contentView.bounds
            visible = NSRect(x: 0, y: max(0, clip.minY), width: max(table.bounds.width, clip.width), height: clip.height)
        }
        guard visible.height > 0 else { return .zero }
        return visible.insetBy(dx: 0, dy: -visible.height)
    }

    private func updateMasonryCards(redraw: Bool) {
        guard isMasonry, !lines.isEmpty,
              let rowView = table.rowView(atRow: 0, makeIfNecessary: false) as? CardRowView
        else { return }
        let places = cards(ofRow: 0)
        let ids = places.map(\.id)
        guard redraw || ids != masonryVisibleIDs else { return }
        masonryVisibleIDs = ids
        rowView.showCards(places, redraw: redraw)
        speakMasonry(rowView, places: places)
    }

    private func speakMasonry(_ rowView: CardRowView, places: [(id: String, frame: NSRect)]) {
        let label = places.compactMap { itemByID[$0.id]?.spokenLabel }.joined(separator: "; ")
        rowView.speak(label, role: .row)
    }

    /// The height a line's cards take.
    private func linesHeight(_ items: [BaseItem]) -> CGFloat {
        guard isMasonry else { return cardsHeight(items) }
        ensureMasonryFrames(fastOffscreen: table.inLiveResize)
        return masonryCardsHeight
    }

    private func cardRect(_ index: Int, height: CGFloat, top: CGFloat) -> NSRect {
        NSRect(
            x: Theme.wellPadding + CGFloat(index) * (cardWidth + Self.spacing), y: top,
            width: cardWidth, height: height)
    }

    /// The cards of a line, where they are in its row.
    private func cards(ofRow row: Int) -> [(id: String, frame: NSRect)] {
        guard row < lines.count else { return [] }
        let line = lines[row]
        guard isMasonry else {
            let height = cardsHeight(line.items)
            return line.items.enumerated().map { index, item in (item.id, cardRect(index, height: height, top: line.top)) }
        }
        ensureMasonryFrames(fastOffscreen: table.inLiveResize)
        let window = masonryWindow
        guard !window.isEmpty else { return [] }
        let visible = table.visibleRect
        var result: [(id: String, frame: NSRect)] = []
        for index in masonryFrames.indices {
            let frame = masonryFrames[index]
            if frame.maxY > window.minY, frame.minY < window.maxY {
                result.append((line.items[index].id, frame))
                if !visible.isEmpty, frame.maxY > visible.minY, frame.minY < visible.maxY, index > masonryLockedThrough {
                    masonryLockedThrough = index
                }
            }
        }
        return result
    }

    /// A note's card in its `CardView`.
    func drawCard(_ id: String, in rect: NSRect, view: NSView) {
        guard let item = itemByID[id] else { return }
        let card = layout(of: item)
        let cover = shownCover(of: item)
        NoteCard.draw(
            item, layout: card, in: rect, view: view, model: model,
            coverImage: cover.flatMap { images.image($0, maxPixel: coverPixels) },
            face: cover == nil && card.cover > 0 ? NoteFace(item, icon: base?.config?.icon ?? base?.lock?.icon) : nil,
            isSelected: item.id == selectedItemID,
            isHovered: item.id == hoveredItemID)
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
        let rect = table.visibleRect
        let visible = table.rows(in: rect)
        guard visible.length > 0 else { return [] }
        var cards: [CardView] = []
        for row in visible.location..<(visible.location + visible.length) where row < lines.count {
            guard let rowView = table.rowView(atRow: row, makeIfNecessary: true) as? CardRowView else { continue }
            if isMasonry {
                let local = rowView.convert(rect, from: table)
                cards += rowView.cards.filter { $0.frame.intersects(local) }
            } else {
                cards += rowView.cards
            }
        }
        return cards
    }

    /// The note whose card is under a point of the table.
    private func item(at point: NSPoint) -> BaseItem? {
        let row = table.row(at: point)
        guard row >= 0, row < lines.count, let rowView = table.rowView(atRow: row, makeIfNecessary: false) as? CardRowView,
              let card = rowView.card(at: rowView.convert(point, from: table))
        else { return nil }
        return itemByID[card.id]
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
        table.answerFiles(info, base: base)
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        table.hideDropHighlight()
        return FileDrop.accept(info, model: model, base: base)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        let line = lines[row]
        return max(1, line.top + linesHeight(line.items) + line.bottom)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: CardRowView.identifier, owner: nil) as? CardRowView ?? CardRowView()
        rowView.identifier = CardRowView.identifier
        rowView.controller = self
        let places = cards(ofRow: row)
        rowView.showCards(places, redraw: true)
        if isMasonry {
            masonryVisibleIDs = places.map(\.id)
            speakMasonry(rowView, places: places)
        } else if row < lines.count {
            rowView.speak(lines[row].items.map(\.spokenLabel).joined(separator: "; "), role: .row)
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        nil
    }

    // MARK: Pointer

    @objc private func clipViewScrolled(_ notification: Notification) {
        if isMasonry, !isUpdatingHeights, !isAdjustingScroll {
            updateMasonryCards(redraw: false)
        }
        table.hoverUnderPointer()
    }

    func hover(at point: NSPoint?) {
        let hovered = point.flatMap { item(at: $0) }
        guard hovered?.id != hoveredItemID else { return }
        let old = hoveredItemID
        hoveredItemID = hovered?.id
        for id in [old, hoveredItemID].compactMap(\.self) { cardView(id)?.face.needsDisplay = true }
        window.preload(hovered: hovered)
    }

    /// A click opens the note, or the link clicked on its card; a double
    /// click opens it in its own window, and a drag carries it to another
    /// base or view.
    func click(_ event: NSEvent) {
        let point = table.convert(event.locationInWindow, from: nil)
        table.window?.makeFirstResponder(table)
        guard let item = self.item(at: point) else { return }
        if event.clickCount == 1, let url = table.drawnLink(at: point) {
            if let drag = DragSource.dragStart(after: event, in: table.window) {
                DragSource.drag(item, from: table, event: drag)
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
            DragSource.drag(item, from: table, event: drag)
            return
        }
        release(animated: true)
        model.open(item)
    }

    func rowMenu(for event: NSEvent) -> NSMenu? {
        let point = table.convert(event.locationInWindow, from: nil)
        return item(at: point).map { MenuBuilder.menu(model.noteMenu(for: $0)) }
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
    static func drag(_ item: BaseItem, from view: NSView, event: NSEvent) {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(DragPayload.item(item.id).text, forType: .string)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let image = DragImage.make(title: item.title, systemImage: item.kind.symbol)
        let point = view.convert(event.locationInWindow, from: nil)
        draggingItem.setDraggingFrame(
            NSRect(origin: NSPoint(x: point.x - 14 - DragImage.margin, y: point.y - image.size.height / 2), size: image.size), contents: image)
        _ = view.beginDraggingSession(with: [draggingItem], event: event, source: source)
    }

    /// Moved within Agate, copied elsewhere.
    private final class Source: NSObject, NSDraggingSource {
        nonisolated func draggingSession(
            _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            context == .withinApplication ? [.move, .copy, .generic] : .copy
        }
    }

    private static let source = Source()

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

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        controller?.fitWidth()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        controller?.endLiveResize()
    }

    override func layout() {
        super.layout()
        controller?.fitWidth()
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
}

/// A line of the grid: its cards, each a `CardView`.
final class CardRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("CardRowView")
    weak var controller: CardsController?
    private(set) var cards: [CardView] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // The color behind a card goes past the line.
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    // A masonry row can be 100,000 points tall: its background is a layer's
    // color, kept by AppKit, and never a backing store.
    override var wantsUpdateLayer: Bool { true }

    /// The line's cards, at their places in the row.
    func showCards(_ places: [(id: String, frame: NSRect)], redraw: Bool = true) {
        var byID: [String: CardView] = [:]
        byID.reserveCapacity(cards.count)
        var pool: [CardView] = []
        for card in cards {
            if !card.id.isEmpty, byID[card.id] == nil {
                byID[card.id] = card
            } else {
                pool.append(card)
            }
        }
        var kept: [CardView?] = Array(repeating: nil, count: places.count)
        var missing: [Int] = []
        for (index, place) in places.enumerated() {
            if let card = byID.removeValue(forKey: place.id) {
                card.show(place.id, frame: place.frame, redraw: redraw)
                kept[index] = card
            } else {
                missing.append(index)
            }
        }
        pool += byID.values
        for index in missing {
            let place = places[index]
            let card: CardView
            if let reused = pool.popLast() {
                card = reused
            } else {
                card = CardView()
                card.face.drawing = { [weak self, weak card] rect, face in
                    guard let self, let card else { return }
                    self.controller?.drawCard(card.id, in: rect, view: face)
                }
                addSubview(card)
            }
            card.show(place.id, frame: place.frame, redraw: true)
            kept[index] = card
        }
        for unused in pool {
            unused.layer?.removeAllAnimations()
            unused.removeFromSuperview()
        }
        cards = kept.compactMap { $0 }
    }

    func card(at point: NSPoint) -> CardView? { cards.first { $0.frame.contains(point) } }

    func redrawCards() {
        for card in cards { card.face.needsDisplay = true }
    }

    /// Nothing under the cards: each draws its own color.
    override func drawBackground(in dirtyRect: NSRect) {}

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
        if isMasonry, !isUpdatingHeights, !isAdjustingScroll {
            updateMasonryCards(redraw: false)
        }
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
