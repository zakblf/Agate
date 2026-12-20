import AppKit
import SwiftUI
import VaultKit

// MARK: - Controller

/// One column per option of a Select field. Dragging a card to another
/// column changes the note's value. The board is AppKit's: each column is
/// a list where only the cards on screen exist, each drawn in one pass.
///
/// Lays the columns side by side in a board that scrolls sideways, and
/// changes the notes dropped on a column.
@MainActor
final class BoardController: NSObject {
    /// The field a board groups by: the view's, or the base's first Select
    /// field.
    static func groupField(for view: ViewConfig, config: BaseConfig?) -> FieldDefinition? {
        let selects = (config?.fields ?? []).filter { $0.type == .select }
        if let id = view.groupBy, let field = selects.first(where: { $0.id == id }) { return field }
        return selects.first
    }

    /// A card's width when the view keeps its own.
    static let defaultCardWidth: CGFloat = 228
    /// The widths the Cover Size slider steps through, its default among
    /// them.
    static let cardWidths: [Double] = [180, 228, 280, 340, 420, 520]
    /// Columns have no lane, so their own margins keep their cards apart.
    static let columnSpacing: CGFloat = 0
    /// Left and right of the columns: the page's margin, less a column's
    /// own, so the cards line up with the other views.
    static var sideMargin: CGFloat { Theme.wellPadding - BoardColumn.padding }
    /// Above and below the columns, as on the sides.
    static let margin = Theme.wellPadding

    /// What the board shows.
    struct Content: Equatable {
        var baseID: String
        var viewID: String
        var field: FieldDefinition
        var groups: [ItemGroup]
        var fields: [FieldDefinition]
        var tagColors: [String: String]
        /// The field the cards take their cover from, if they show one.
        var cover: String?
        /// The cover's height as a share of a card's width.
        var coverAspect: Double
        /// Whether covers show whole, each as tall as its picture.
        var showsWholeCovers: Bool
        var cardWidth: CGFloat
        /// Whether cards show the start of their text.
        var showsContent: Bool
        /// How cards show their fields.
        var fieldStyle: FieldStyle
    }

    let model: AppModel
    let window: WindowModel
    let scrollView: NSScrollView = OverlayScrollView()
    private let canvas = BoardCanvas()
    private var columns: [BoardColumn] = []
    /// The cards arrive in turn as the view shows, and glide to their
    /// new places as the notes change.
    let moves = CardMoves()
    private(set) var base: SidebarNode?
    private(set) var content: Content?
    private(set) var selectedItemID: String?
    let measures = CardMeasures()
    let images = ImageLoads()

    init(model: AppModel, window: WindowModel) {
        self.model = model
        self.window = window
        super.init()
        scrollView.documentView = canvas
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = CellDrawing.well
        scrollView.verticalScrollElasticity = .none
        scrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewResized(_:)), name: NSView.frameDidChangeNotification,
            object: scrollView.contentView)
        // A cover drawn once loaded, or its room given back if it failed;
        // one shown whole takes its own height.
        images.loaded = { [weak self] url in
            let refits = CoverCache.shared.hasFailed(url) || self?.content?.showsWholeCovers == true
            self?.columns.forEach { refits ? $0.refitRows() : $0.redrawRows() }
        }
    }

    func update(_ content: Content, base: SidebarNode, selectedItemID: String?) {
        let old = self.content
        let isNewPlace = content.baseID != old?.baseID || content.viewID != old?.viewID
        self.base = base
        let oldSelection = self.selectedItemID
        self.selectedItemID = selectedItemID
        if content != old {
            // The cards glide only when they move to another place: not as
            // a note's values change, which happens often.
            let reorders = !isNewPlace && old.map { Self.order(of: $0) != Self.order(of: content) || $0.cardWidth != content.cardWidth
                || $0.cover != content.cover || $0.coverAspect != content.coverAspect || $0.showsWholeCovers != content.showsWholeCovers
                || $0.fields != content.fields
                || $0.showsContent != content.showsContent || $0.fieldStyle != content.fieldStyle } == true
            // The cards glide to their new places; one moved to another
            // column, which clips it, fades in there.
            if reorders {
                moves.glide(from: shownCards(), farthest: old?.cardWidth == content.cardWidth ? columnWidth / 2 : .infinity)
            }
            self.content = content
            let looksChanged = content.field != old?.field || content.fields != old?.fields || content.tagColors != old?.tagColors
                || content.cover != old?.cover || content.coverAspect != old?.coverAspect
                || content.showsWholeCovers != old?.showsWholeCovers
                || content.cardWidth != old?.cardWidth || content.showsContent != old?.showsContent
                || content.fieldStyle != old?.fieldStyle
            var kept = Dictionary(columns.map { ($0.group.id, $0) }, uniquingKeysWith: { first, _ in first })
            columns = content.groups.map { group in
                let column = kept.removeValue(forKey: group.id) ?? BoardColumn(controller: self)
                column.show(group, reload: looksChanged)
                return column
            }
            canvas.subviews = columns
            layoutColumns()
        }
        if oldSelection != selectedItemID {
            for column in columns { column.redraw([oldSelection, selectedItemID]) }
        }
        if isNewPlace {
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            for column in columns { column.scrollToTop() }
        }
        if moves.isPending { for column in columns { column.table.needsLayout = true } }
    }

    /// The cards on screen, in every column, as laid out.
    private func shownCards() -> [CardView] {
        guard scrollView.window != nil else { return [] }
        return columns.flatMap { $0.shownCards() }
    }

    @objc private func clipViewResized(_ notification: Notification) {
        layoutColumns()
    }

    /// The columns side by side, from the board's top margin down to its
    /// bottom edge, under which their cards scroll.
    private func layoutColumns() {
        let clip = scrollView.contentView.bounds.size
        let count = CGFloat(columns.count)
        let columnWidth = self.columnWidth
        let width = Self.sideMargin * 2 + count * columnWidth + max(0, count - 1) * Self.columnSpacing
        canvas.setFrameSize(NSSize(width: max(width, clip.width), height: clip.height))
        for (index, column) in columns.enumerated() {
            let frame = NSRect(
                x: Self.sideMargin + CGFloat(index) * (columnWidth + Self.columnSpacing), y: Self.margin,
                width: columnWidth, height: max(0, clip.height - Self.margin))
            if column.frame != frame { column.frame = frame }
        }
    }

    /// A compact card, at the width of a column, with its cover on top
    /// when the view shows covers.
    func layout(of item: BaseItem) -> NoteCard.Layout {
        var cover: CGFloat = 0
        if let url = coverURL(of: item), !CoverCache.shared.hasFailed(url) {
            var aspect = content?.coverAspect ?? ViewConfig.defaultCoverRatio
            if content?.showsWholeCovers == true, let ratio = CoverCache.shared.originalRatio(of: url) { aspect = ratio }
            cover = NoteCard.coverRoom(aspect: aspect, width: cardWidth, compact: true)
        }
        return NoteCard.layout(
            item, fields: content?.fields ?? [], fieldStyle: content?.fieldStyle ?? .detailed, width: cardWidth,
            cover: cover, compact: true,
            showsContent: content?.showsContent ?? false, measures: measures)
    }

    /// Each column's notes, in order.
    private static func order(of content: Content) -> [[String]] {
        content.groups.map { [$0.id] + $0.items.map(\.id) }
    }

    /// A card's width: the view's, or its own.
    var cardWidth: CGFloat { content?.cardWidth ?? Self.defaultCardWidth }

    /// A column's width: its card's, and its margins.
    var columnWidth: CGFloat { cardWidth + BoardColumn.padding + BoardColumn.scrollerRoom + BoardColumn.shadowRoom }

    /// Where a card's cover comes from; only a view that shows covers has
    /// them.
    func coverURL(of item: BaseItem) -> URL? {
        guard let base, let content, content.cover != nil else { return nil }
        return CoverSource.url(for: item, field: content.cover, base: base, model: model)
    }

    /// Gives the notes dropped on a column its value.
    func move(_ ids: [String], to group: ItemGroup) -> Bool {
        guard let field = content?.field else { return false }
        let wanted = Set(ids)
        let moved = window.items.filter { wanted.contains($0.id) }
        for item in moved where ViewEngine.value(of: item, field: field.id)?.textValue != group.value {
            model.setValue(group.value.map { .text($0) }, field: field.id, for: item)
        }
        return !moved.isEmpty
    }

    /// Files from the Finder dropped on a column: copied into the base,
    /// with the column's value.
    func addFiles(in info: any NSDraggingInfo, to group: ItemGroup) -> Bool {
        guard let field = content?.field else { return false }
        let values = group.value.map { [Property(key: field.id, value: .text($0))] } ?? []
        return FileDrop.accept(info, model: model, base: base, properties: values)
    }

    /// "New" at the bottom of a column: a note with the column's value.
    func createNote(in group: ItemGroup) {
        guard let base, let field = content?.field else { return }
        model.createNote(in: base, properties: group.value.map { [Property(key: field.id, value: .text($0))] } ?? [])
    }
}

extension BoardController: NSDraggingSource {
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy, .generic] : .copy
    }
}

// MARK: - Views

/// A column's list, its scroller over the cards even when the system
/// shows scrollers always, so the cards keep their width.
///
/// A column's list also hands the board the swipes that go sideways, so
/// the board scrolls over the cards too.
private final class OverlayScrollView: NSScrollView {
    var passesSidewaysScrolls = false
    /// Whether the swipe under way goes sideways.
    private var isSideways = false

    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    override func scrollWheel(with event: NSEvent) {
        guard passesSidewaysScrolls else { return super.scrollWheel(with: event) }
        // A trackpad's swipe is judged as it starts, and its momentum
        // follows it; a mouse's wheel, step by step.
        if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
            isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        }
        if isSideways {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// What the board scrolls: the columns, from the top.
private final class BoardCanvas: NSView {
    override var isFlipped: Bool { true }
}

/// A column: its value and count on top, then its cards and "New" in a
/// list of its own. Notes dropped on it take its value.
@MainActor
final class BoardColumn: NSView, NSTableViewDataSource, NSTableViewDelegate {
    static let padding: CGFloat = 8
    static let headerHeight: CGFloat = 28
    static let cardSpacing: CGFloat = 12
    /// Left and right of each card, in its list, where it grows:
    /// the list reaches that far left of the column's padding, so the
    /// cards stay in line with the other views.
    static let shadowRoom: CGFloat = 6
    /// Right of the cards, in the column's list. With the next column's
    /// padding it keeps the columns' cards as far apart as a column's
    /// cards are; the scroller runs over the cards' edge.
    static let scrollerRoom: CGFloat = 4
    static let radius = Theme.blockRadius
    /// Where a dragged card will land, above "New".
    static let placeholderHeight: CGFloat = 44

    weak var controller: BoardController?
    private(set) var group = ItemGroup(value: nil, items: [])
    private let scrollView = OverlayScrollView()
    let table = BoardColumnTable()
    private var rowOfItem: [String: Int] = [:]
    private var hoveredRow: Int?
    private var isTargeted = false {
        didSet {
            guard isTargeted != oldValue else { return }
            needsDisplay = true
            table.noteHeightOfRows(withIndexesChanged: [group.items.count])
            table.rowView(atRow: group.items.count, makeIfNecessary: false)?.needsDisplay = true
        }
    }

    init(controller: BoardController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("cards"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.column = self
        table.dataSource = self
        table.delegate = self
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.gridStyleMask = []
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.selectionHighlightStyle = .none
        table.allowsTypeSelect = false
        table.focusRingType = .none
        table.rowSizeStyle = .custom

        scrollView.documentView = table
        scrollView.passesSidewaysScrolls = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.automaticallyAdjustsContentInsets = false
        // The last card clears the board's bottom edge.
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: BoardController.margin, right: 0)
        scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: BoardController.margin, right: 0)
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        addSubview(scrollView)
        registerForDraggedTypes([.string, .fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let top = Self.padding + Self.headerHeight + Self.padding
        // To the column's right edge, with the cards drawn `scrollerRoom`
        // short of it, and down to its bottom.
        scrollView.frame = NSRect(
            x: Self.padding - Self.shadowRoom, y: top, width: max(0, newSize.width - Self.padding + Self.shadowRoom),
            height: max(0, newSize.height - top))
    }

    /// Shows a group; its list is read again when its notes changed or
    /// when they look different.
    func show(_ group: ItemGroup, reload: Bool) {
        let old = self.group
        self.group = group
        needsDisplay = true
        guard reload || old.items != group.items else { return }
        rowOfItem = Dictionary(group.items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        hoveredRow = nil
        table.reloadData()
    }

    func redraw(_ ids: [String?]) {
        for id in Set(ids.compactMap { $0 }) {
            guard let row = rowOfItem[id] else { continue }
            cardView(row)?.face.needsDisplay = true
        }
    }

    func redrawRows() {
        table.enumerateAvailableRowViews { rowView, _ in
            rowView.needsDisplay = true
            (rowView as? BoardRowView)?.card.face.needsDisplay = true
        }
    }

    /// A row's card, if it is on screen.
    private func cardView(_ row: Int?) -> CardView? {
        guard let row, row < group.items.count,
              let rowView = table.rowView(atRow: row, makeIfNecessary: false) as? BoardRowView, !rowView.card.isHidden
        else { return nil }
        return rowView.card
    }

    /// The cards measured again, as a cover failed, and drawn.
    func refitRows() {
        if !group.items.isEmpty { table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<group.items.count)) }
        redrawRows()
    }

    func scrollToTop() {
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: Drawing

    /// The column has no lane of its own, only the light accent of a drop
    /// while a card or a file is held over it, and its header: the value
    /// in a chip of its color (gray without one), the count, and a plus.
    override func draw(_ dirtyRect: NSRect) {
        guard let controller, let field = controller.content?.field else { return }
        let dark = CellDrawing.isDark(self)
        if isTargeted {
            CellDrawing.accentFill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).fill()
        }
        let midY = Self.padding + Self.headerHeight / 2
        let x = Self.padding
        let plus = plusRect
        let isPlusHovered = isPointerOnPlus
        let end: CGFloat
        if field.type.hasOptions || group.value == nil {
            end = CellDrawing.chip(
                title(field: field), color: laneColor(field: field, model: controller.model), dark: dark,
                x: x, midY: midY, maxX: plus.minX - 30)
        } else {
            end = CellDrawing.text(title(field: field), font: CellDrawing.bodySemibold, color: .labelColor, x: x + 2, midY: midY, maxX: plus.minX - 30)
        }
        // The count as a group's, in the other views.
        CellDrawing.text("\(group.items.count)", font: CellDrawing.smallNumber, color: .tertiaryLabelColor, x: end + 8, midY: midY, maxX: plus.minX - 4)
        if isPlusHovered {
            CellDrawing.hover.setFill()
            NSBezierPath(roundedRect: plus, xRadius: Theme.controlRadius, yRadius: Theme.controlRadius).fill()
        }
        CellDrawing.drawSymbol(
            "plus", size: 12, weight: .medium, color: isPlusHovered ? .labelColor : .secondaryLabelColor,
            x: plus.midX - 6, midY: plus.midY)
    }

    /// The value, as the column's title.
    private func title(field: FieldDefinition) -> String {
        guard let value = group.value else { return String(localized: "No \(field.name.lowercased())") }
        switch field.type {
        case .checkbox: return value == "true" ? String(localized: "Checked") : String(localized: "Unchecked")
        default: return value
        }
    }

    /// An option's own color; gray for notes without a value.
    private func laneColor(field: FieldDefinition, model: AppModel) -> BaseColor {
        guard let value = group.value, field.type.hasOptions else { return .gray }
        return model.tagBaseColor(value)
    }

    /// The header's plus, which makes a note in the column.
    private var plusRect: NSRect {
        // Its right edge in line with the cards'.
        NSRect(x: bounds.width - Self.scrollerRoom - Self.shadowRoom - 24, y: Self.padding + (Self.headerHeight - 24) / 2, width: 24, height: 24)
    }

    private var isPointerOnPlus = false {
        didSet { if isPointerOnPlus != oldValue { setNeedsDisplay(plusRect) } }
    }

    private var headerTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let headerTracking { removeTrackingArea(headerTracking) }
        let area = NSTrackingArea(rect: plusRect, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self, userInfo: nil)
        addTrackingArea(area)
        headerTracking = area
    }

    override func mouseEntered(with event: NSEvent) { isPointerOnPlus = window?.isUnderFloatingWindow != true }
    override func mouseExited(with event: NSEvent) { isPointerOnPlus = false }

    override func mouseDown(with event: NSEvent) {
        guard plusRect.contains(convert(event.locationInWindow, from: nil)) else {
            super.mouseDown(with: event)
            return
        }
        controller?.createNote(in: group)
    }

    /// A note's card in its `CardView`.
    func drawCard(_ id: String, in rect: NSRect, view: NSView) {
        guard let controller, let row = rowOfItem[id], row < group.items.count else { return }
        let item = group.items[row]
        let card = controller.layout(of: item)
        let cover = card.cover > 0 ? controller.coverURL(of: item).flatMap { controller.images.image($0, maxPixel: 600) } : nil
        NoteCard.draw(
            item, layout: card, in: rect, view: view, model: controller.model,
            coverImage: cover, images: controller.images, isSelected: item.id == controller.selectedItemID)
    }

    /// "New" under the cards, short of the right edge kept for the
    /// scroller; a card's row draws nothing, its card draws itself.
    func draw(row: Int, in view: NSView) {
        guard row >= group.items.count else { return }
        let width = view.bounds.width - Self.scrollerRoom - Self.shadowRoom * 2
        var y: CGFloat = 0
        if isTargeted {
            // A card's shape, in the drop's light accent over the column's.
            let rect = NSRect(x: Self.shadowRoom, y: 0, width: width, height: Self.placeholderHeight)
            CellDrawing.accentFill.setFill()
            NoteCard.shape(in: rect).fill()
            y = Self.placeholderHeight + Self.cardSpacing
        }
        let rect = newRect(y: y, width: width)
        let isHovered = row == hoveredRow
        if isHovered {
            CellDrawing.hover.setFill()
            NSBezierPath(roundedRect: rect, xRadius: Theme.controlRadius, yRadius: Theme.controlRadius).fill()
        }
        let color: NSColor = isHovered ? .secondaryLabelColor : .tertiaryLabelColor
        let end = CellDrawing.drawSymbol("plus", size: 11, weight: .medium, color: color, x: rect.minX + 8, midY: rect.midY)
        CellDrawing.text(String(localized: "New"), font: CellDrawing.body, color: color, x: end + 8, midY: rect.midY, maxX: rect.maxX - 8)
    }

    private func newRect(y: CGFloat, width: CGFloat) -> NSRect {
        NSRect(x: Self.shadowRoom, y: y, width: width, height: Theme.controlHeight)
    }

    // MARK: Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        group.items.count + 1
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < group.items.count else {
            return (isTargeted ? Self.placeholderHeight + Self.cardSpacing : 0) + Theme.controlHeight + Self.padding
        }
        return (controller?.layout(of: group.items[row]).height ?? 40) + Self.cardSpacing
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: BoardRowView.identifier, owner: nil) as? BoardRowView ?? BoardRowView()
        rowView.identifier = BoardRowView.identifier
        rowView.column = self
        if row < group.items.count {
            let item = group.items[row]
            rowView.showCard(item.id, isLifted: row == hoveredRow)
        } else {
            rowView.hideCard()
        }
        rowView.speak(row < group.items.count ? group.items[row].spokenLabel : String(localized: "New Note"))
        rowView.needsDisplay = true
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        nil
    }

    // MARK: Pointer

    /// The row of the card or of "New" under a point of the list, outside
    /// the space between them.
    private func target(at point: NSPoint) -> Int? {
        let row = table.row(at: point)
        guard row >= 0 else { return nil }
        let rect = table.rect(ofRow: row)
        let y = point.y - rect.minY
        if row < group.items.count {
            return y < rect.height - Self.cardSpacing ? row : nil
        }
        let top = isTargeted ? Self.placeholderHeight + Self.cardSpacing : 0
        return newRect(y: top, width: rect.width - Self.scrollerRoom - Self.shadowRoom * 2).contains(NSPoint(x: point.x - rect.minX, y: y)) ? row : nil
    }

    @objc private func clipViewScrolled(_ notification: Notification) {
        guard let window = table.window else { return }
        let point = table.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover(at: table.visibleRect.contains(point) ? point : nil)
    }

    func hover(at point: NSPoint?) {
        let row = point.flatMap { target(at: $0) }
        guard row != hoveredRow else { return }
        let old = hoveredRow
        hoveredRow = row
        for index in [old, row].compactMap({ $0 }) where index >= group.items.count {
            table.rowView(atRow: index, makeIfNecessary: false)?.needsDisplay = true
        }
        // It grows; the one it left settles back.
        cardView(old)?.setLifted(false)
        cardView(row)?.setLifted(true)
        controller?.window.preload(hovered: row.flatMap { $0 < group.items.count ? group.items[$0] : nil })
    }

    /// A click opens the note, or the link clicked on its card, or makes a
    /// new one; a drag carries a card to another column or base.
    func click(_ event: NSEvent) {
        let point = table.convert(event.locationInWindow, from: nil)
        table.window?.makeFirstResponder(table)
        guard let controller, let row = target(at: point) else { return }
        guard row < group.items.count else {
            controller.createNote(in: group)
            return
        }
        let item = group.items[row]
        if let drag = DragSource.dragStart(after: event, in: table.window) {
            DragSource.drag(item, from: table, event: drag, source: controller)
            return
        }
        if let url = table.drawnLink(at: point) {
            NSWorkspace.shared.open(url)
            return
        }
        controller.model.open(item)
    }

    func cardMenu(for event: NSEvent) -> NSMenu? {
        guard let controller else { return nil }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        guard row >= 0, row < group.items.count else { return nil }
        return MenuBuilder.menu(controller.model.noteMenu(for: group.items[row]))
    }

    /// The title's menu changes the color of the column's value.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let controller, let value = group.value, controller.content?.field.type.hasOptions == true else { return nil }
        let model = controller.model
        return MenuBuilder.menu([model.colorMenu(selected: model.vaultConfig.tagColors[value], allowsAutomatic: true) { color in
            model.setTagColor(color, for: value)
        }])
    }

    // MARK: Dropping

    private func operation(for info: any NSDraggingInfo) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        if mask.contains(.move) { return .move }
        return mask.contains(.copy) ? .copy : .generic
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if !DragSource.itemIDs(in: sender).isEmpty {
            isTargeted = true
            return operation(for: sender)
        }
        // Files from the Finder are copied into the base, in this column.
        let copy = FileDrop.operation(for: sender, base: controller?.base)
        isTargeted = !copy.isEmpty
        return copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard isTargeted else { return [] }
        return DragSource.itemIDs(in: sender).isEmpty ? .copy : operation(for: sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isTargeted = false
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isTargeted = false
        guard let controller else { return false }
        let ids = DragSource.itemIDs(in: sender)
        return ids.isEmpty ? controller.addFiles(in: sender, to: group) : controller.move(ids, to: group)
    }
}

/// The list of a column: clicks, the menu and the pointer go to the column.
final class BoardColumnTable: NSTableView {
    weak var column: BoardColumn?
    private var tracking: NSTrackingArea?

    override func mouseDown(with event: NSEvent) {
        if let column {
            column.click(event)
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
        column?.cardMenu(for: event)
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
        // Under a floating window, nothing lights up.
        guard window?.isUnderFloatingWindow != true else {
            column?.hover(at: nil)
            updateLinkCursor(for: nil)
            return
        }
        column?.hover(at: convert(event.locationInWindow, from: nil))
        updateLinkCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        column?.hover(at: nil)
        updateLinkCursor(for: nil)
    }

    /// Its rows laid out, its cards move as asked, each from the row it
    /// is in now.
    override func layout() {
        super.layout()
        column?.didLayout()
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

/// A row of a column: its card, a `CardView`, or "New", which it draws.
final class BoardRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("BoardRowView")
    weak var column: BoardColumn?
    /// The card, which grows less under the pointer than the Cards
    /// view's, as a column leaves little room around it.
    let card = CardView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        // A card under the pointer grows past the row.
        clipsToBounds = false
        card.hoverScale = 1.02
        card.face.drawing = { [weak self] rect, face in
            guard let self else { return }
            self.column?.drawCard(self.card.id, in: rect, view: face)
        }
        addSubview(card)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func showCard(_ id: String, isLifted: Bool) {
        card.isHidden = false
        card.show(id, frame: cardFrame, isLifted: isLifted)
    }

    func hideCard() {
        card.isHidden = true
    }

    /// Short of the right edge kept for the scroller, and of the space
    /// under it.
    private var cardFrame: NSRect {
        NSRect(
            x: BoardColumn.shadowRoom, y: 0,
            width: max(0, bounds.width - BoardColumn.scrollerRoom - BoardColumn.shadowRoom * 2),
            height: max(0, bounds.height - BoardColumn.cardSpacing))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if !card.isHidden { card.show(card.id, frame: cardFrame, isLifted: card.isLifted) }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard let table = superview as? NSTableView else { return }
        let row = table.row(for: self)
        if row >= 0 { column?.draw(row: row, in: self) }
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

extension BoardController: CardsPage {
    func enterCards() {
        moves.arrive()
        for column in columns { column.table.needsLayout = true }
    }
}

extension BoardColumn {
    /// The column laid out its rows: its cards move as the board asked.
    func didLayout() {
        guard let controller, controller.moves.isPending, window != nil, !isHiddenOrHasHiddenAncestor else { return }
        controller.moves.apply(to: shownCards())
    }

    /// The column's cards on screen.
    func shownCards() -> [CardView] {
        guard !isHidden else { return [] }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return [] }
        return (visible.location..<(visible.location + visible.length)).compactMap { row in
            guard row < group.items.count, let rowView = table.rowView(atRow: row, makeIfNecessary: true) as? BoardRowView,
                  !rowView.card.isHidden
            else { return nil }
            return rowView.card
        }
    }
}

extension BoardController: NotesPage {
    func pageWillHide() {
        for column in columns { column.hover(at: nil) }
    }

    func openItemDidChange(_ id: String?) {
        let old = selectedItemID
        guard id != old else { return }
        selectedItemID = id
        for column in columns { column.redraw([old, id]) }
    }

    func baseDidMove(to id: String) {
        base?.id = id
        content?.baseID = id
    }
}
