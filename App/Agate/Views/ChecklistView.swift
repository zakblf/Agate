import AppKit
import SwiftUI
import VaultKit

// MARK: - Controller

/// The List view: a note after the other, as on iPhone, at the view's row
/// size. Large: its picture, its title, its texts and dates on a gray line,
/// then its other values, wrapping. Compact: one line, the values at its
/// end. With a checkbox field, each starts with a round box; checked notes
/// move to the bottom, under "Done", or disappear if the view hides them.
/// It is AppKit's list: only the lines on screen exist, each drawn in one
/// pass.
///
/// Feeds the list: the notes (to do, then the checked ones under
/// "Done"), or the view's groups.
@MainActor
final class ChecklistController: NSObject, NoteTablePointer, NSTableViewDataSource, NSTableViewDelegate {
    /// Left and right of the lines, as the other views' cards and rows;
    /// each line leaves its own margin inside.
    static let inset = Theme.wellPadding
    /// Above the first line, and below the last.
    static let margin = Theme.wellPadding
    /// A compact line's.
    static let rowHeight: CGFloat = 34
    static let spacing: CGFloat = 2
    static let boxSize: CGFloat = 18
    /// A compact line's.
    static let pictureSize: CGFloat = 24
    /// A large row's: its picture, the room around what it shows, and
    /// between its picture, its text and its values.
    private static let largePicture = NSSize(width: 56, height: 74)
    private static let largeRadius: CGFloat = 10
    private static let largeInset: CGFloat = 10
    private static let largeGap: CGFloat = 14
    private static let textGap: CGFloat = 4
    private static let pillsGap: CGFloat = 8
    private static let largeTitle = NSFont.systemFont(ofSize: 14, weight: .semibold)
    private static let largeText = NSFont.systemFont(ofSize: 12)

    /// What the checklist shows.
    struct Content: Equatable {
        var baseID: String
        var view: ViewConfig
        var config: BaseConfig?
        var items: [BaseItem]
        var fields: [FieldDefinition]
        var tagColors: [String: String]
        /// The checkbox field each line starts with; nil for none.
        var checkbox: String?
    }

    enum Line: Equatable {
        /// The room above the first line.
        case top
        case header(value: String?, count: Int)
        case item(BaseItem, isChecked: Bool)
        case done(count: Int, hasOpen: Bool)
        case message(String)
    }

    let model: AppModel
    let window: WindowModel
    let scrollView: NSScrollView = PageScrollView()
    let table = ChecklistTableView()
    private var base: SidebarNode?
    private var content: Content?
    private var lines: [Line] = []
    private var rowOfItem: [String: Int] = [:]
    private var selectedItemID: String?
    private var hoveredRow: Int?
    private var showsDone = true
    private let images = ImageLoads()

    /// What a large row shows, read once a change.
    private struct LargeRow {
        var picture: URL?
        /// The texts and dates, on one line.
        var text: String
        /// The fields shown under it.
        var pills: [FieldDefinition]
        /// How wide and tall they are on one line.
        var pillsSize: NSSize
    }

    private var largeRows: [String: LargeRow] = [:]
    /// The width the large rows' heights were worked out for.
    private var measuredWidth: CGFloat = 0

    init(model: AppModel, window: WindowModel) {
        self.model = model
        self.window = window
        super.init()
        table.useOneColumn()
        table.pointer = self
        table.dataSource = self
        table.delegate = self
        table.fill(scrollView, background: CellDrawing.well)
        table.registerForDraggedTypes([.fileURL])
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(tableResized(_:)), name: NSView.frameDidChangeNotification, object: table)
        images.loaded = { [weak self] url in
            guard let self else { return }
            // One that failed gives its room back.
            if CoverCache.shared.hasFailed(url) {
                self.largeRows = [:]
                if self.isLarge { self.measureRows() }
            }
            self.redrawRows()
        }
    }

    // MARK: Updates

    func update(_ content: Content, base: SidebarNode, selectedItemID: String?) {
        let isNewPlace = content.baseID != self.content?.baseID || content.view.id != self.content?.view.id
        let looksChanged = content.fields != self.content?.fields || content.tagColors != self.content?.tagColors
            || content.checkbox != self.content?.checkbox || content.view.rowSize != self.content?.view.rowSize
            || content.view.coverField(in: content.config) != self.content.flatMap { $0.view.coverField(in: $0.config) }
        self.base = base
        let oldSelection = self.selectedItemID
        self.selectedItemID = selectedItemID
        guard isNewPlace || content != self.content else {
            if oldSelection != selectedItemID { redraw([oldSelection, selectedItemID]) }
            return
        }
        self.content = content
        largeRows = [:]
        if isNewPlace {
            showsDone = true
            lines = makeLines()
            indexLines()
            hoveredRow = nil
            table.reloadData()
            scrollView.scrollToTop()
        } else {
            apply(makeLines(), redrawAll: looksChanged)
            if oldSelection != selectedItemID { redraw([oldSelection, selectedItemID]) }
        }
    }

    /// The checkbox field each line starts with; nil for none.
    private var checkField: String? { content?.checkbox }

    /// Whether the note is checked, in the view's checkbox field.
    private func isChecked(_ item: BaseItem) -> Bool {
        guard let field = checkField else { return false }
        return ViewEngine.value(of: item, field: field)?.boolValue == true
    }

    private func makeLines() -> [Line] {
        guard let content else { return [] }
        var open: [BaseItem] = []
        var done: [BaseItem] = []
        for item in content.items {
            if isChecked(item) {
                done.append(item)
            } else {
                open.append(item)
            }
        }
        let shownDone = content.view.hideChecked == true ? [] : done
        let items = open + shownDone
        var lines: [Line] = [.top]
        if let groupBy = content.view.groupBy {
            for group in ViewEngine.groups(items, by: groupBy, config: content.config, includeEmptyOptions: false) {
                lines.append(.header(value: group.value, count: group.items.count))
                lines += group.items.map { .item($0, isChecked: isChecked($0)) }
            }
        } else {
            lines += open.map { .item($0, isChecked: false) }
            if !shownDone.isEmpty {
                lines.append(.done(count: shownDone.count, hasOpen: !open.isEmpty))
                if showsDone { lines += shownDone.map { .item($0, isChecked: true) } }
            }
        }
        // Every item is checked and hidden; with none at all, the page
        // shows the views' empty state instead.
        if items.isEmpty {
            lines.append(.message(String(localized: "All done.")))
        }
        return lines
    }

    private func indexLines() {
        rowOfItem = [:]
        for (index, line) in lines.enumerated() {
            if case .item(let item, _) = line { rowOfItem[item.id] = index }
        }
    }

    /// Shows new lines, the room at the top kept.
    private func apply(_ newLines: [Line], redrawAll: Bool) {
        let old = lines
        guard newLines != old else {
            if redrawAll {
                measureRows()
                redrawRows()
            }
            return
        }
        lines = newLines
        indexLines()
        hoveredRow = nil
        guard old.first == .top, newLines.first == .top, table.numberOfRows == old.count else {
            table.reloadData()
            return
        }
        table.beginUpdates()
        if old.count > 1 { table.removeRows(at: IndexSet(integersIn: 1..<old.count), withAnimation: []) }
        if newLines.count > 1 { table.insertRows(at: IndexSet(integersIn: 1..<newLines.count), withAnimation: []) }
        table.endUpdates()
    }

    private func redraw(_ ids: [String?]) {
        for id in Set(ids.compactMap { $0 }) {
            guard let row = rowOfItem[id] else { continue }
            table.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
        }
    }

    private func redrawRows() {
        table.enumerateAvailableRowViews { rowView, _ in rowView.needsDisplay = true }
    }

    // MARK: Large rows

    private var isLarge: Bool { (content?.view.rowSize ?? .large) == .large }

    private func largeRow(_ item: BaseItem) -> LargeRow {
        if let known = largeRows[item.id] { return known }
        let present = CardFields.present(item, content?.fields ?? [])
        let pills = present.filter { !CardFields.isPlain($0.type) && CardFields.saysSomething(item, $0) }
        let row = LargeRow(
            picture: coverURL(of: item),
            text: present.filter { CardFields.isPlain($0.type) }.map { CardFields.plainText(item, $0) }
                .filter { !$0.isEmpty }.joined(separator: " · "),
            pills: pills, pillsSize: CardFields.lineSize(item, fields: pills))
        largeRows[item.id] = row
        return row
    }

    /// Where a large row's text starts, from the line's left edge.
    private func largeTextStart(_ row: LargeRow) -> CGFloat {
        let start = checkField == nil ? Self.largeInset : Self.titleOffset(hasBox: true)
        if row.picture != nil { return start + Self.largePicture.width + Self.largeGap }
        return checkField == nil ? Self.titleOffset(hasBox: false) : start
    }

    /// How tall the values under the text are, wrapped in the line's width.
    private func pillsHeight(_ item: BaseItem, _ row: LargeRow, lineWidth: CGFloat) -> CGFloat {
        let width = lineWidth - largeTextStart(row) - Self.titleOffset(hasBox: false)
        guard row.pillsSize.width > width, width > 0 else { return row.pillsSize.height }
        return CardFields.height(item, fields: row.pills, style: .compact, width: width)
    }

    private func textHeight(_ item: BaseItem, _ row: LargeRow, lineWidth: CGFloat) -> CGFloat {
        var height = CellDrawing.lineHeight(Self.largeTitle)
        if !row.text.isEmpty { height += Self.textGap + CellDrawing.lineHeight(Self.largeText) }
        if !row.pills.isEmpty { height += Self.pillsGap + pillsHeight(item, row, lineWidth: lineWidth) }
        return height
    }

    private func itemHeight(_ item: BaseItem) -> CGFloat {
        guard isLarge else { return Self.rowHeight }
        let row = largeRow(item)
        let text = textHeight(item, row, lineWidth: Self.contentFrame(width: table.bounds.width).width)
        return max(text, row.picture == nil ? 0 : Self.largePicture.height) + Self.largeInset * 2
    }

    /// Values wrap in a narrower page: the rows take their new heights.
    @objc private func tableResized(_ notification: Notification) {
        guard isLarge, table.bounds.width != measuredWidth else { return }
        measureRows()
    }

    private func measureRows() {
        measuredWidth = table.bounds.width
        guard table.numberOfRows == lines.count, !lines.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<lines.count))
        }
    }

    // MARK: Geometry

    /// Where the lines are, across a row: the page's whole width, between
    /// its margins.
    static func contentFrame(width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        (inset, max(0, width - inset * 2))
    }

    /// The space above a line's content, and its height.
    private func metrics(_ line: Line) -> (top: CGFloat, height: CGFloat, bottom: CGFloat) {
        switch line {
        case .top: return (0, Self.margin - Self.spacing, 0)
        case .header: return (16, Theme.smallControlHeight, 4)
        case .item(let item, _): return (0, itemHeight(item), 0)
        case .done(_, let hasOpen): return (hasOpen ? 16 : 0, Theme.controlHeight, 0)
        case .message: return (12, 16, 0)
        }
    }

    /// Where a line's title starts, after its box when it has one, from
    /// the line's left edge.
    static func titleOffset(hasBox: Bool) -> CGFloat {
        hasBox ? 12 + boxSize + 12 : 16
    }

    /// The round box of an item's line, in its row.
    private func boxRect(rowWidth: CGFloat, height: CGFloat) -> NSRect {
        let content = Self.contentFrame(width: rowWidth)
        return NSRect(x: content.x + 12, y: (height - Self.boxSize) / 2, width: Self.boxSize, height: Self.boxSize)
    }

    // MARK: Drawing

    func draw(row: Int, in view: NSView) {
        guard row < lines.count else { return }
        let line = lines[row]
        let shape = metrics(line)
        let content = Self.contentFrame(width: view.bounds.width)
        let rect = NSRect(x: content.x, y: shape.top, width: content.width, height: shape.height)
        switch line {
        case .top:
            break
        case .header(let value, let count):
            guard let groupBy = self.content?.view.groupBy else { return }
            CellDrawing.groupTitle(
                value, field: ViewEngine.field(groupBy, in: self.content?.config), count: count, model: model,
                dark: CellDrawing.isDark(view), x: rect.minX + 12, midY: rect.midY, maxX: rect.maxX - 12)
        case .item(let item, let isChecked):
            drawItem(item, isChecked: isChecked, isHovered: row == hoveredRow, in: rect, view: view)
        case .done(let count, _):
            let symbol = showsDone ? "chevron.down" : "chevron.right"
            let width = CellDrawing.symbol(symbol, size: 10, weight: .semibold)?.size.width ?? 8
            CellDrawing.drawSymbol(
                symbol, size: 10, weight: .semibold, color: .secondaryLabelColor, x: rect.minX + 12 + (Self.boxSize - width) / 2,
                midY: rect.midY)
            let end = CellDrawing.text(
                String(localized: "checklist.done", defaultValue: "Done", comment: "The group of checked items in a checklist"), font: CellDrawing.smallMedium, color: .secondaryLabelColor, x: rect.minX + 12 + Self.boxSize + 8,
                midY: rect.midY, maxX: rect.maxX - 12)
            CellDrawing.text("\(count)", font: CellDrawing.smallNumber, color: .tertiaryLabelColor, x: end + 8, midY: rect.midY, maxX: rect.maxX - 12)
        case .message(let text):
            CellDrawing.text(text, font: CellDrawing.body, color: .secondaryLabelColor, x: rect.minX + 12, midY: rect.midY, maxX: rect.maxX - 12)
        }
    }

    private func drawItem(_ item: BaseItem, isChecked: Bool, isHovered: Bool, in rect: NSRect, view: NSView) {
        let isSelected = item.id == selectedItemID
        if isSelected || isHovered {
            (isSelected ? CellDrawing.accentFill : Palette.card).setFill()
            NSBezierPath(roundedRect: rect, xRadius: Theme.controlRadius, yRadius: Theme.controlRadius).fill()
        }
        let midY = rect.midY
        if checkField != nil {
            let box = isChecked ? "checkmark.circle.fill" : "circle"
            let boxColor: NSColor = isChecked ? CellDrawing.accent : .tertiaryLabelColor
            let boxWidth = CellDrawing.symbol(box, size: 15, weight: .light)?.size.width ?? 15
            CellDrawing.drawSymbol(
                box, size: 15, weight: .light, color: boxColor, x: rect.minX + 12 + (Self.boxSize - boxWidth) / 2, midY: midY)
        }

        if isLarge { return drawLarge(item, isChecked: isChecked, in: rect, view: view) }

        var titleStart = rect.minX + Self.titleOffset(hasBox: checkField != nil)
        if let picture = picture(of: item) {
            let side = Self.pictureSize
            // As far from the line's left edge as from its top, or after its box.
            let x = checkField == nil ? rect.minX + (rect.height - side) / 2 : titleStart
            CellDrawing.thumbnail(picture, failed: false, in: NSRect(x: x, y: midY - side / 2, width: side, height: side), radius: 6)
            titleStart = x + side + 9
        }
        let end = rect.maxX - 16
        let fieldsWidth = max(0, (end - titleStart) * 0.6 - 12)
        let fieldsStart = CardFields.drawList(
            item, fields: content?.fields ?? [], end: end, maxWidth: fieldsWidth, midY: midY,
            model: model, images: images, dark: CellDrawing.isDark(view), links: (view as? any DrawsLinks)?.links)
        let titleEnd = fieldsStart == end ? end : fieldsStart - 12
        // A note locked on its own carries its padlock after its title, as
        // in the Table; one of a locked base does not need it.
        let mark = item.isLocked ? CellDrawing.kindMarkWidth(item) : 0
        let shownEnd = CellDrawing.text(
            item.title, font: CellDrawing.body, color: isChecked ? .secondaryLabelColor : .labelColor,
            x: titleStart, midY: midY, maxX: titleEnd - mark, struckThrough: isChecked)
        if item.isLocked {
            CellDrawing.kindMark(item, color: .secondaryLabelColor, x: shownEnd, midY: midY)
        }
    }

    /// A large row: the picture on the left, then the title, the gray line
    /// and the values, together in the middle of its height.
    private func drawLarge(_ item: BaseItem, isChecked: Bool, in rect: NSRect, view: NSView) {
        let row = largeRow(item)
        let x = rect.minX + largeTextStart(row)
        let end = rect.maxX - Self.titleOffset(hasBox: false)
        if let url = row.picture {
            let size = Self.largePicture
            CellDrawing.thumbnail(
                images.image(url, maxPixel: 300), failed: false,
                in: NSRect(x: x - Self.largeGap - size.width, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                radius: Self.largeRadius)
        }
        var y = rect.midY - textHeight(item, row, lineWidth: rect.width) / 2
        let titleHeight = CellDrawing.lineHeight(Self.largeTitle)
        let mark = item.isLocked ? CellDrawing.kindMarkWidth(item) : 0
        let titleEnd = CellDrawing.text(
            item.title, font: Self.largeTitle, color: isChecked ? .secondaryLabelColor : .labelColor,
            x: x, midY: y + titleHeight / 2, maxX: end - mark, struckThrough: isChecked)
        if item.isLocked {
            CellDrawing.kindMark(item, color: .secondaryLabelColor, x: titleEnd, midY: y + titleHeight / 2)
        }
        y += titleHeight
        if !row.text.isEmpty {
            let height = CellDrawing.lineHeight(Self.largeText)
            CellDrawing.text(
                row.text, font: Self.largeText, color: Palette.secondaryText, x: x, midY: y + Self.textGap + height / 2, maxX: end)
            y += Self.textGap + height
        }
        if !row.pills.isEmpty {
            CardFields.draw(
                item, fields: row.pills, style: .compact, x: x, y: y + Self.pillsGap, width: end - x,
                model: model, images: images, dark: CellDrawing.isDark(view), links: (view as? any DrawsLinks)?.links)
        }
    }

    /// Where the note's picture is; none for one that could not be read, or
    /// on the web while web images are off: they would only show an empty
    /// square.
    private func coverURL(of item: BaseItem) -> URL? {
        guard let base, let content, let field = content.view.coverField(in: content.config),
              let url = CoverSource.url(for: item, field: field, base: base, model: model)
        else { return nil }
        guard !CoverCache.shared.hasFailed(url) else { return nil }
        return url.isFileURL || WebImageStore.isEnabled ? url : nil
    }

    /// The note's picture on a compact line, once it is decoded.
    private func picture(of item: BaseItem) -> NSImage? {
        coverURL(of: item).flatMap { images.image($0, maxPixel: 200) }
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
        let shape = metrics(lines[row])
        let below = row == lines.count - 1 ? Self.margin : Self.spacing
        return shape.top + shape.height + shape.bottom + below
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: ChecklistRowView.identifier, owner: nil) as? ChecklistRowView ?? ChecklistRowView()
        rowView.identifier = ChecklistRowView.identifier
        rowView.controller = self
        switch lines[row] {
        case .item(let item, let isChecked):
            if checkField == nil {
                rowView.speak(item.spokenLabel, role: .row)
            } else {
                rowView.speak(item.spokenLabel, role: .checkBox)
                rowView.setAccessibilityValue(isChecked)
            }
        case .header(let value, let count):
            rowView.speak("\(value ?? String(localized: "None")), \(Counts.notes(count))", role: .row)
        case .done(let count, _):
            rowView.speak(Counts.notes(count), role: .row)
        case .message(let text):
            rowView.speak(text, role: .row)
        case .top:
            break
        }
        rowView.needsDisplay = true
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        nil
    }

    // MARK: Actions

    @objc private func clipViewScrolled(_ notification: Notification) {
        table.hoverUnderPointer()
    }

    /// The item's line under a point of the table.
    private func itemRow(at point: NSPoint) -> Int? {
        let row = table.row(at: point)
        guard row >= 0, row < lines.count, case .item = lines[row] else { return nil }
        let rect = table.rect(ofRow: row)
        let content = Self.contentFrame(width: rect.width)
        let x = point.x - rect.minX
        return point.y - rect.minY < metrics(lines[row]).height && x >= content.x && x <= content.x + content.width ? row : nil
    }

    func hover(at point: NSPoint?) {
        let row = point.flatMap { itemRow(at: $0) }
        guard row != hoveredRow else { return }
        let old = hoveredRow
        hoveredRow = row
        for index in [old, row].compactMap({ $0 }) {
            table.rowView(atRow: index, makeIfNecessary: false)?.needsDisplay = true
        }
        if let row, case .item(let item, _) = lines[row] {
            window.preload(hovered: item)
        } else {
            window.preload(hovered: nil)
        }
    }

    /// The box checks the item, a link opens in the browser, the rest of
    /// its line opens it, a drag carries it; "Done" folds the checked
    /// items.
    func click(_ event: NSEvent) {
        let point = table.convert(event.locationInWindow, from: nil)
        table.window?.makeFirstResponder(table)
        let row = table.row(at: point)
        guard row >= 0, row < lines.count else { return }
        if case .done = lines[row] {
            showsDone.toggle()
            apply(makeLines(), redrawAll: false)
            table.rowView(atRow: row, makeIfNecessary: false)?.needsDisplay = true
            return
        }
        guard let index = itemRow(at: point), case .item(let item, let isChecked) = lines[index] else { return }
        let rect = table.rect(ofRow: index)
        let local = NSPoint(x: point.x - rect.minX, y: point.y - rect.minY)
        if let checkField, boxRect(rowWidth: rect.width, height: itemHeight(item)).insetBy(dx: -4, dy: -4).contains(local) {
            model.setValue(.bool(!isChecked), field: checkField, for: item)
            return
        }
        if let drag = DragSource.dragStart(after: event, in: table.window) {
            DragSource.drag(item, from: table, event: drag, source: self)
            return
        }
        if let url = table.drawnLink(at: point) {
            NSWorkspace.shared.open(url)
            return
        }
        model.open(item)
    }

    func rowMenu(for event: NSEvent) -> NSMenu? {
        let point = table.convert(event.locationInWindow, from: nil)
        if let row = itemRow(at: point), case .item(let item, _) = lines[row] {
            return MenuBuilder.menu(model.noteMenu(for: item))
        }
        let row = table.row(at: point)
        guard row >= 0, row < lines.count, case .header(let value?, _) = lines[row],
              let groupBy = content?.view.groupBy, ViewEngine.field(groupBy, in: content?.config).type.hasOptions
        else { return nil }
        return MenuBuilder.menu([model.colorMenu(selected: model.vaultConfig.tagColors[value], allowsAutomatic: true) { [weak self] color in
            self?.model.setTagColor(color, for: value)
        }])
    }
}

extension ChecklistController: NSDraggingSource {
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy, .generic] : .copy
    }
}

// MARK: - Views

/// The list's table: clicks, the menu and the pointer go to the
/// controller.
final class ChecklistTableView: DropTableView {
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        true
    }
}

/// A line of the checklist, which the controller draws.
final class ChecklistRowView: NSTableRowView, DrawsLinks {
    static let identifier = NSUserInterfaceItemIdentifier("ChecklistRowView")
    weak var controller: ChecklistController?
    let links = LinkTargets()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewWillDraw() {
        super.viewWillDraw()
        keepsDrawingInEightBits()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        CellDrawing.fill(dirtyRect, CellDrawing.well)
        links.removeAll()
        guard let table = superview as? NSTableView else { return }
        let row = table.row(for: self)
        if row >= 0 { controller?.draw(row: row, in: self) }
    }

    override func drawSelection(in dirtyRect: NSRect) {}
}

extension ChecklistController: NotesPage {
    func pageWillHide() {
        hover(at: nil)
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

extension ChecklistController: CardsPage {
    /// The lines arrive as the List shows, as the Cards view's cards do:
    /// together, from a little lower, fading in, on `Theme.settle`.
    func enterCards() {
        guard !CardMotion.reducesMotion else { return }
        table.wantsLayer = true
        guard let layer = table.layer else { return }
        let rise = CardMotion.spring("transform", CardMotion.settle)
        rise.fromValue = NSValue(caTransform3D: CATransform3DMakeTranslation(0, CardMotion.arrivalRise, 0))
        rise.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        rise.beginTime = CACurrentMediaTime() + CardMotion.arrivalDelay * CardMotion.slowdown
        rise.fillMode = .backwards
        layer.add(rise, forKey: "arrive")
        let fade = CardMotion.spring("opacity", CardMotion.settle)
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = rise.beginTime
        fade.fillMode = .backwards
        layer.add(fade, forKey: "arriveFade")
    }
}
