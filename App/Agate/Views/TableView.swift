import AppKit
import SwiftUI
import VaultKit

/// A line of the table.
enum TableLine: Equatable {
    case item(BaseItem)
    /// The title of a group, when the view groups its notes.
    case group(value: String?, count: Int)
    /// The "New" line under the notes.
    case new
    /// The optional last line: sums, averages and counts.
    case totals

    enum Kind {
        case item, group, new, totals
    }

    var kind: Kind {
        switch self {
        case .item: .item
        case .group: .group
        case .new: .new
        case .totals: .totals
        }
    }

    /// The same for a line that only changed its values.
    var key: String {
        switch self {
        case .item(let item): item.id
        case .group(let value, _): "\u{0}group:" + (value.map { "=" + $0 } ?? "none")
        case .new: "\u{0}new"
        case .totals: "\u{0}totals"
        }
    }

    static func rows(items: [BaseItem], groups: [ItemGroup]?, showsTotals: Bool) -> [TableLine] {
        var rows: [TableLine] = []
        if let groups {
            rows.reserveCapacity(items.count + groups.count + 2)
            for group in groups {
                rows.append(.group(value: group.value, count: group.items.count))
                rows += group.items.map(TableLine.item)
            }
        } else {
            rows = items.map(TableLine.item)
        }
        rows.append(.new)
        if showsTotals { rows.append(.totals) }
        return rows
    }
}

/// A column: a field and its width, the title's without the margin on its
/// left.
struct GridColumn: Equatable {
    let field: FieldDefinition
    var width: CGFloat
    var id: String { field.id }
}

/// The selected cell: a row and a column.
struct TableCell: Equatable {
    let item: String
    let field: String
}

// MARK: - Controller

/// One row per item and one column per field, edited in place like a
/// spreadsheet. It is AppKit's table: only the rows on screen exist, each
/// cell draws its value in one pass, and a click redraws one cell, not the
/// page. Columns are resized by dragging their edge and reordered by
/// dragging their header; a header click opens the column's menu. The
/// title column scrolls sideways with the others. A cell is selected
/// with a click and moved with the arrows; Return edits it.
///
/// Feeds the table, keeps the selected cell and the row under the pointer,
/// and turns clicks and keys into changes of the notes or the view.
@MainActor
final class TableController: NSObject, NoteTablePointer, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    /// The margin left of the title, inside its column so the title cell
    /// covers whatever scrolls under it.
    static let gutter = Theme.wellPadding
    static let rowHeight: CGFloat = 40
    static let groupRowHeight: CGFloat = 48
    static let headerHeight: CGFloat = 34
    static let minWidth: CGFloat = 64

    let model: AppModel
    let window: WindowModel
    let scrollView: NSScrollView = PageScrollView()
    let table = GridTableView()
    private(set) var look = TableStyle.current
    /// Goes from a style to the other, while one is being chosen.
    private lazy var lookPicker = NSSegmentedControl(
        labels: ["A", "B"], trackingMode: .selectOne, target: self, action: #selector(pickLook(_:)))
    private let header = GridHeaderView(frame: NSRect(x: 0, y: 0, width: 600, height: TableController.headerHeight))

    private(set) var base: SidebarNode?
    private(set) var view = ViewConfig.defaultList
    private(set) var columns: [GridColumn] = []
    private(set) var rows: [TableLine] = []
    private var items: [BaseItem] = []
    private var tagColors: [String: String] = [:]
    private var openItemID: String?
    /// The notes the chat asks to change, lit until the person decides.
    private var proposedItemIDs: Set<String> = []
    private var rowOfItem: [String: Int] = [:]
    /// The rows that hold notes, in order, for the arrows.
    private var itemRows: [Int] = []
    private var selection: TableCell?
    private var hoveredRow: Int?
    private var lastScrollX: CGFloat = 0

    private var textEdit: TextEdit?
    private var popover: NSPopover?

    private struct TextEdit {
        let item: BaseItem
        let field: FieldDefinition
        let original: String
        var isCancelled = false
    }

    private lazy var editor: NSTextField = {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = CellDrawing.well
        field.font = CellDrawing.body
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        return field
    }()

    init(model: AppModel, window: WindowModel) {
        self.model = model
        self.window = window
        super.init()
        table.controller = self
        table.pointer = self
        table.dataSource = self
        table.delegate = self
        header.controller = self
        table.headerView = header
        table.cornerView = nil
        table.fill(scrollView, background: CellDrawing.well)
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.allowsColumnReordering = false
        table.allowsColumnResizing = false
        table.allowsColumnSelection = false
        table.registerForDraggedTypes([.fileURL, .URL, .png, .tiff])

        scrollView.hasHorizontalScroller = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 12, right: Self.gutter)
        // The margin on the right is for the last column scrolled to its
        // end: the vertical scroller stays against the view's edge, by the
        // note panel, not a margin away from it.
        scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: -Self.gutter)
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        applyLook()
    }

    // MARK: Look

    @objc private func pickLook(_ sender: NSSegmentedControl) {
        TableStyle.current = TableStyle.allCases[sender.selectedSegment]
        applyLook()
    }

    private func applyLook() {
        look = TableStyle.current
        lookPicker.selectedSegment = TableStyle.allCases.firstIndex(of: look) ?? 0
        header.frame.size.height = Self.headerHeight + header.top
        table.headerView = header
        scrollView.tile()
        table.reloadData()
        table.needsDisplay = true
        header.needsDisplay = true
        table.placeOutline()
    }

    /// Keeps the picker at the foot of the table, over all it holds.
    func placeLookPicker() {
        let size = lookPicker.fittingSize, area = scrollView.bounds
        let y = scrollView.isFlipped ? area.maxY - size.height - 24 : 24
        lookPicker.frame = NSRect(x: ((area.width - size.width) / 2).rounded(), y: y, width: size.width, height: size.height)
        if scrollView.subviews.last !== lookPicker {
            scrollView.addSubview(lookPicker, positioned: .above, relativeTo: nil)
        }
    }

    /// The field whose picture is beside the title; nil when the view shows
    /// it as a column.
    private var pictureField: String? {
        guard let field = view.cover ?? base?.config?.fields.first(where: { $0.type == .image })?.id,
              !columns.contains(where: { $0.id == field })
        else { return nil }
        return field
    }

    func picture(of item: BaseItem) -> URL? {
        guard let base, let pictureField else { return nil }
        return CoverSource.url(for: item, field: pictureField, base: base, model: model)
    }

    // MARK: Updates

    /// Takes what the window shows now and redraws only what changed: the
    /// notes whose values changed, or everything when the rows or columns
    /// are not the same.
    func update(
        base: SidebarNode, view: ViewConfig, rows newRows: [TableLine], items: [BaseItem], openItemID: String?,
        tagColors: [String: String], proposedItemIDs: Set<String> = []
    ) {
        if look != TableStyle.current { applyLook() }
        placeLookPicker()
        let oldProposed = self.proposedItemIDs
        self.proposedItemIDs = proposedItemIDs
        defer { if oldProposed != proposedItemIDs { markProposed(changedFrom: oldProposed) } }
        let isNewPlace = base.id != self.base?.id || view.id != self.view.id
        // A view renamed redraws no row.
        let looksChanged = base.config?.drawn != self.base?.config?.drawn || tagColors != self.tagColors
        self.base = base
        self.view = view
        self.tagColors = tagColors
        self.items = items
        let oldOpenItemID = self.openItemID
        self.openItemID = openItemID
        if isNewPlace {
            finishTextEditing()
            popover?.close()
            selection = nil
        }

        let newColumns = makeColumns()
        let columnsChanged = newColumns.map(\.field) != columns.map(\.field)
        let widthsChanged = newColumns.map(\.width) != columns.map(\.width)
        columns = newColumns
        if columnsChanged {
            rebuildColumns()
        } else if widthsChanged {
            applyWidths()
        }
        header.needsDisplay = true

        let sameShape = !columnsChanged && !looksChanged && newRows.count == rows.count
            && zip(newRows, rows).allSatisfy { $0.key == $1.key }
        if sameShape {
            var changed = IndexSet()
            for index in newRows.indices where newRows[index] != rows[index] {
                changed.insert(index)
            }
            rows = newRows
            if !changed.isEmpty {
                if view.showsTotals == true { changed.insert(rows.count - 1) }
                table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
            }
            if oldOpenItemID != openItemID { markOpen(changedFrom: oldOpenItemID) }
        } else {
            rows = newRows
            indexRows()
            hoveredRow = nil
            table.reloadData()
            table.needsDisplay = true
            table.hoverUnderPointer()
        }
        if let selected = selection, rowOfItem[selected.item] == nil || !columns.contains(where: { $0.id == selected.field }) {
            selection = nil
        }
        followEditedCell()
        if isNewPlace {
            scrollView.scrollToTop()
        }
    }

    /// Redraws the rows of the notes the chat asked to change, before and now.
    private func markProposed(changedFrom old: Set<String>) {
        for id in old.symmetricDifference(proposedItemIDs) {
            if let row = rowOfItem[id] { rowView(row)?.isProposed = proposedItemIDs.contains(id) }
        }
    }

    /// Redraws the row of the note open before and the one open now.
    private func markOpen(changedFrom old: String?) {
        for id in [old, openItemID].compactMap({ $0 }) {
            if let row = rowOfItem[id] { rowView(row)?.isOpen = id == openItemID }
        }
    }

    private func makeColumns() -> [GridColumn] {
        let config = base?.config
        let title = GridColumn(field: ViewEngine.field("title", in: config), width: width(of: "title", type: nil))
        return [title] + ShownFields.fields(for: view, config: config).map {
            GridColumn(field: $0, width: width(of: $0.id, type: $0.type))
        }
    }

    /// The width saved in the view, or the default for the field's type.
    private func width(of id: String, type: FieldType?) -> CGFloat {
        if let saved = view.widths?[id] { return CGFloat(saved) }
        guard let type else { return 280 }
        switch type {
        case .checkbox: return 88
        case .rating: return 112
        case .number: return 104
        case .date: return 128
        case .select: return 148
        case .url, .link, .image: return 180
        case .multiSelect, .text: return 208
        }
    }

    private func tableWidth(of column: GridColumn) -> CGFloat {
        column.id == "title" ? Self.gutter + column.width : column.width
    }

    private func rebuildColumns() {
        finishTextEditing()
        while let column = table.tableColumns.last {
            table.removeTableColumn(column)
        }
        for column in columns {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.id))
            tableColumn.resizingMask = []
            tableColumn.minWidth = 0
            tableColumn.maxWidth = 100_000
            tableColumn.width = tableWidth(of: column)
            table.addTableColumn(tableColumn)
        }
        table.fitRows()
    }

    private func applyWidths() {
        for (index, column) in columns.enumerated() where index < table.tableColumns.count {
            table.tableColumns[index].width = tableWidth(of: column)
        }
        table.fitRows()
    }

    private func indexRows() {
        rowOfItem = [:]
        itemRows = []
        for (index, row) in rows.enumerated() {
            if case .item(let item) = row {
                rowOfItem[item.id] = index
                itemRows.append(index)
            }
        }
    }

    private func rowView(_ row: Int) -> GridRowView? {
        guard row < rows.count else { return nil }
        return table.rowView(atRow: row, makeIfNecessary: false) as? GridRowView
    }

    private var groupField: FieldDefinition? {
        view.groupBy.map { ViewEngine.field($0, in: base?.config) }
    }

    /// Whether a line spans the table: group titles do.
    func isFullWidth(_ row: Int) -> Bool {
        guard row >= 0, row < rows.count, case .group = rows[row] else { return false }
        return true
    }

    /// Notes hold any value, and so do PDFs and images, in `base.json`. A
    /// PDF or image of a locked base has no `base.json` of its own to write
    /// to. A nested structure Agate does not edit is kept as it is.
    static func isEditable(_ item: BaseItem, _ field: FieldDefinition) -> Bool {
        !ViewEngine.isBuiltIn(field.id) && item.takesValues && ViewEngine.value(of: item, field: field.id)?.isNested != true
    }

    // MARK: Data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        isFullWidth(row) ? Self.groupRowHeight : Self.rowHeight
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = tableView.makeView(withIdentifier: GridRowView.identifier, owner: nil) as? GridRowView ?? GridRowView()
        rowView.identifier = GridRowView.identifier
        rowView.kind = rows[row].kind
        rowView.isHovered = row == hoveredRow
        if case .item(let item) = rows[row] {
            rowView.isOpen = item.id == openItemID
            rowView.isProposed = proposedItemIDs.contains(item.id)
        } else {
            rowView.isOpen = false
            rowView.isProposed = false
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, let index = columns.firstIndex(where: { $0.id == tableColumn.identifier.rawValue }) else { return nil }
        let isTitle = index == 0
        let content: GridCell.Content
        switch rows[row] {
        case .item(let item):
            content = isTitle ? .title(item) : .value(item, columns[index].field)
        case .group(let value, let count):
            guard isTitle, let field = groupField else { return nil }
            content = .group(value: value, field: field, count: count)
        case .new:
            guard isTitle else { return nil }
            content = .new
        case .totals:
            content = isTitle ? .totalsTitle(items.count) : .total(total(for: columns[index].field))
        }
        let identifier = isTitle ? GridCell.pinnedID : GridCell.valueID
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? GridCell ?? GridCell(identifier: identifier)
        cell.controller = self
        var isOutlined = false
        if let selection, case .item(let item) = rows[row] {
            isOutlined = selection == TableCell(item: item.id, field: columns[index].id)
        }
        cell.configure(content, isOutlined: isOutlined)
        cell.speak(content.spokenLabel)
        return cell
    }

    /// The sum of number fields, the average rating, the count of checked
    /// boxes.
    private func total(for field: FieldDefinition) -> String? {
        ColumnTotal.text(of: items, field: field)
    }

    // MARK: Scrolling and hover

    @objc private func clipViewScrolled(_ notification: Notification) {
        table.repositionPinnedCells()
        placeLookPicker()
        let x = scrollView.contentView.bounds.minX
        if x != lastScrollX {
            lastScrollX = x
            header.needsDisplay = true
        }
        table.hoverUnderPointer()
    }

    func hover(at point: NSPoint?) {
        var row: Int?
        if let point {
            let index = table.row(at: point)
            if index >= 0 { row = index }
        }
        guard row != hoveredRow else { return }
        let old = hoveredRow
        hoveredRow = row
        for index in [old, row].compactMap({ $0 }) {
            rowView(index)?.isHovered = index == row
        }
        if let row, row < rows.count, case .item(let item) = rows[row] {
            window.preload(hovered: item)
        } else {
            window.preload(hovered: nil)
        }
    }

    /// The column under a point; the title wins where it covers the
    /// columns scrolled under it.
    private func column(at point: NSPoint, row: Int) -> Int? {
        guard !columns.isEmpty, row >= 0 else { return nil }
        if table.frameOfCell(atColumn: 0, row: row).contains(point) { return 0 }
        let column = table.column(at: point)
        return column >= 0 ? column : nil
    }

    private func isInGutter(_ point: NSPoint, row: Int) -> Bool {
        point.x < table.frameOfCell(atColumn: 0, row: row).minX + Self.gutter
    }

    // MARK: Clicks

    func click(_ event: NSEvent) {
        let point = table.convert(event.locationInWindow, from: nil)
        let row = table.row(at: point)
        table.window?.makeFirstResponder(table)
        guard row >= 0, let column = column(at: point, row: row) else { return }
        switch rows[row] {
        case .new:
            if dragStart(after: event) == nil, let base { model.createNote(in: base) }
        case .item(let item):
            if column == 0, isInGutter(point, row: row) { return }
            if dragStart(after: event) != nil {
                startDrag(item, event: event)
                return
            }
            select(TableCell(item: item.id, field: columns[column].id), reveal: false)
            click(item, row: row, column: column, at: point)
        case .group, .totals:
            break
        }
    }

    /// Waits for the button to come up; returns the drag event if the
    /// pointer moved enough to drag instead.
    private func dragStart(after down: NSEvent) -> NSEvent? {
        guard let window = table.window else { return nil }
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp { return nil }
            let dx = next.locationInWindow.x - down.locationInWindow.x
            let dy = next.locationInWindow.y - down.locationInWindow.y
            if dx * dx + dy * dy > 16 { return next }
        }
        return nil
    }

    private func click(_ item: BaseItem, row: Int, column: Int, at point: NSPoint) {
        if column == 0 {
            model.open(item)
            return
        }
        // A link's arrow opens it in the browser; the rest of its cell
        // edits it.
        if let cell = table.view(atColumn: column, row: row, makeIfNecessary: false) as? GridCell,
           let url = cell.links.url(at: cell.convert(point, from: table)) {
            NSWorkspace.shared.open(url)
            return
        }
        let field = columns[column].field
        guard Self.isEditable(item, field) else { return }
        switch field.type {
        case .checkbox:
            guard let cell = table.view(atColumn: column, row: row, makeIfNecessary: false) as? GridCell,
                  let box = cell.checkboxRect, box.insetBy(dx: -4, dy: -4).contains(cell.convert(point, from: table))
            else { return }
            set(.bool(ViewEngine.value(of: item, field: field.id)?.boolValue != true), field: field, item: item)
        case .rating:
            guard let cell = table.view(atColumn: column, row: row, makeIfNecessary: false) as? GridCell,
                  let star = cell.star(at: cell.convert(point, from: table))
            else { return }
            let current = ViewEngine.value(of: item, field: field.id)?.stars ?? 0
            set(star == current ? nil : .number(Double(star)), field: field, item: item)
        default:
            edit(item, field: field, row: row, column: column, caret: point)
        }
    }

    private func set(_ value: PropertyValue?, field: FieldDefinition, item: BaseItem) {
        model.setValue(value, field: field.id, for: item)
    }

    private func startDrag(_ item: BaseItem, event: NSEvent) {
        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setString(DragPayload.item(item.id).text, forType: .string)
        let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
        let image = DragImage.make(title: item.title, systemImage: item.kind.symbol)
        let point = table.convert(event.locationInWindow, from: nil)
        draggingItem.setDraggingFrame(
            NSRect(origin: NSPoint(x: point.x - 14 - DragImage.margin, y: point.y - image.size.height / 2), size: image.size), contents: image)
        _ = table.beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    func rowMenu(for event: NSEvent) -> NSMenu? {
        let point = table.convert(event.locationInWindow, from: nil)
        let row = table.row(at: point)
        guard row >= 0 else { return nil }
        switch rows[row] {
        case .item(let item):
            return MenuBuilder.menu(model.noteMenu(for: item))
        case .group(let value?, _):
            guard let field = groupField, field.type.hasOptions else { return nil }
            let entry = model.colorMenu(selected: model.vaultConfig.tagColors[value], allowsAutomatic: true) { [weak self] color in
                self?.model.setTagColor(color, for: value)
            }
            return MenuBuilder.menu([entry])
        default:
            return nil
        }
    }

    // MARK: Selection and keys

    private func select(_ cell: TableCell?, reveal: Bool) {
        let old = selection
        selection = cell
        for target in [old, cell].compactMap({ $0 }) {
            guard let row = rowOfItem[target.item], let column = columns.firstIndex(where: { $0.id == target.field }),
                  let view = table.view(atColumn: column, row: row, makeIfNecessary: false) as? GridCell
            else { continue }
            view.isOutlined = target == selection
        }
        guard reveal, let cell, let row = rowOfItem[cell.item], let column = columns.firstIndex(where: { $0.id == cell.field }) else { return }
        table.scrollRowToVisible(row)
        revealColumn(column)
    }

    /// Scrolls sideways so a column is not past the left or right edge.
    private func revealColumn(_ column: Int) {
        let rect = table.rect(ofColumn: column)
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        if rect.minX < origin.x {
            origin.x = rect.minX
        } else if rect.maxX > origin.x + clip.bounds.width {
            origin.x = rect.maxX - clip.bounds.width
        } else {
            return
        }
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// Arrows and Tab move the selected cell, Return and Space edit it or
    /// open the note, Escape clears it.
    func keyDown(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        let up: UInt16 = 126, down: UInt16 = 125, left: UInt16 = 123, right: UInt16 = 124
        let enter: Set<UInt16> = [36, 76, 49], tab: UInt16 = 48, escape: UInt16 = 53
        let key = event.keyCode
        guard [up, down, left, right, tab, escape].contains(key) || enter.contains(key) else { return false }
        guard let current = selection, let row = rowOfItem[current.item],
              let column = columns.firstIndex(where: { $0.id == current.field }),
              let position = itemRows.firstIndex(of: row)
        else {
            if key == escape { return false }
            guard let first = itemRows.first, case .item(let item) = rows[first] else { return false }
            select(TableCell(item: item.id, field: "title"), reveal: true)
            return true
        }
        func cell(_ position: Int, _ column: Int) -> TableCell? {
            guard itemRows.indices.contains(position), columns.indices.contains(column),
                  case .item(let item) = rows[itemRows[position]] else { return nil }
            return TableCell(item: item.id, field: columns[column].id)
        }
        var target: TableCell?
        switch key {
        case up: target = cell(position - 1, column)
        case down: target = cell(position + 1, column)
        case left: target = cell(position, column - 1)
        case right: target = cell(position, column + 1)
        case tab:
            if event.modifierFlags.contains(.shift) {
                target = column > 0 ? cell(position, column - 1) : cell(position - 1, columns.count - 1)
            } else {
                target = column < columns.count - 1 ? cell(position, column + 1) : cell(position + 1, 0)
            }
        case escape:
            select(nil, reveal: false)
            return true
        default:
            guard case .item(let item) = rows[row] else { return true }
            if column == 0 {
                window.selectedItemID = item.id
            } else {
                edit(item, field: columns[column].field, row: row, column: column, caret: nil)
            }
            return true
        }
        if let target { select(target, reveal: true) }
        return true
    }

    // MARK: Editing

    /// Starts changing a cell's value the way its type is changed: a box
    /// flips, a choice, a date, a link or several values open a popover, text is
    /// typed in place.
    private func edit(_ item: BaseItem, field: FieldDefinition, row: Int, column: Int, caret: NSPoint?) {
        guard Self.isEditable(item, field) else { return }
        let value = ViewEngine.value(of: item, field: field.id)
        switch field.type {
        case .checkbox:
            set(.bool(!(value?.boolValue ?? false)), field: field, item: item)
        case .rating:
            break
        case .select:
            let current = value?.textValue.map { [$0] } ?? []
            showPopover(ValuePicker(values: current, suggestions: field.options ?? [], allowsMany: false) { [weak self] values in
                self?.popover?.close()
                self?.set(values.first.map { .text($0) }, field: field, item: item)
            }, row: row, column: column)
        case .multiSelect:
            showPopover(ValuePicker(values: value?.listValue ?? [], suggestions: model.suggestions(for: field)) { [weak self] values in
                self?.set(values.isEmpty ? nil : .list(values), field: field, item: item)
            }, row: row, column: column)
        case .date:
            showPopover(DateEditor(date: value?.textValue.flatMap(DateParsing.parse)) { [weak self] date in
                self?.popover?.close()
                self?.set(date.map { .text(DateParsing.dayString($0)) }, field: field, item: item)
            }, row: row, column: column)
        case .image:
            showPopover(ImageValueEditor(
                value: value?.textValue, base: item.url.deletingLastPathComponent(), isLocked: item.isSealedWhole,
                close: { [weak self] in self?.popover?.close() },
                onChange: { [weak self] text in self?.set(text.map { .text($0) }, field: field, item: item) }
            ), row: row, column: column)
        case .url:
            showPopover(LinkEditor(name: field.name, value: value?.textValue, close: { [weak self] in self?.popover?.close() }) { [weak self] text in
                self?.set(text.map { .text($0) }, field: field, item: item)
            }, row: row, column: column)
        default:
            beginTextEditing(item, field: field, row: row, column: column, caret: caret)
        }
    }

    private func showPopover(_ content: some View, row: Int, column: Int) {
        popover?.close()
        let hosting = NSHostingController(rootView: AnyView(content.environment(model).environment(window).keyboardFocusRings()))
        hosting.sizingOptions = [.preferredContentSize]
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = hosting
        popover.show(relativeTo: table.frameOfCell(atColumn: column, row: row), of: table, preferredEdge: .maxY)
        self.popover = popover
    }

    /// Types in the cell itself, with the caret where it was clicked.
    private func beginTextEditing(_ item: BaseItem, field: FieldDefinition, row: Int, column: Int, caret: NSPoint?) {
        finishTextEditing()
        let text = ViewEngine.value(of: item, field: field.id)?.textValue ?? ""
        editor.stringValue = text
        editor.frame = editorFrame(row: row, column: column)
        table.addSubview(editor)
        textEdit = TextEdit(item: item, field: field, original: text)
        table.window?.makeFirstResponder(editor)
        if let caret, let textView = editor.currentEditor() as? NSTextView {
            let index = textView.characterIndexForInsertion(at: textView.convert(caret, from: table))
            textView.setSelectedRange(NSRange(location: min(index, (text as NSString).length), length: 0))
        }
    }

    private func editorFrame(row: Int, column: Int) -> NSRect {
        let rect = table.frameOfCell(atColumn: column, row: row)
        return NSRect(x: rect.minX + 8, y: rect.midY - 10, width: max(rect.width - 16, 40), height: 20)
    }

    /// The cell being typed in may move under the text, when notes arrive
    /// from another device: the text follows it, or is let go with its note.
    private func followEditedCell() {
        guard let edit = textEdit else { return }
        if let row = rowOfItem[edit.item.id], let column = columns.firstIndex(where: { $0.id == edit.field.id }) {
            editor.frame = editorFrame(row: row, column: column)
        } else {
            textEdit?.isCancelled = true
            finishTextEditing()
        }
    }

    private func finishTextEditing() {
        guard textEdit != nil else { return }
        table.window?.makeFirstResponder(table)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            finishTextEditing()
        case #selector(NSResponder.cancelOperation(_:)):
            textEdit?.isCancelled = true
            finishTextEditing()
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero,
                modifierFlags: selector == #selector(NSResponder.insertBacktab(_:)) ? .shift : [],
                timestamp: 0, windowNumber: 0, context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                isARepeat: false, keyCode: 48)
            finishTextEditing()
            if let event { _ = keyDown(event) }
        default:
            return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let edit = textEdit else { return }
        textEdit = nil
        let text = editor.stringValue.trimmingCharacters(in: .whitespaces)
        // Removed after the field editor lets go of it.
        Task { @MainActor [weak self] in
            guard let self, self.textEdit == nil else { return }
            self.editor.removeFromSuperview()
        }
        guard !edit.isCancelled, text != edit.original.trimmingCharacters(in: .whitespaces) else { return }
        set(text.isEmpty ? nil : ViewEngine.typedValue(text, for: edit.field), field: edit.field, item: edit.item)
    }

    // MARK: Columns

    func sortDirection(_ field: String) -> SortRule.Direction? {
        guard let first = view.sort?.first, first.field == field else { return nil }
        return first.dir
    }

    private func save(_ updated: ViewConfig) {
        guard let base else { return }
        view = updated
        model.updateView(updated, in: base)
    }

    /// Saves a column's width after its edge was dragged.
    func saveWidth(column index: Int) {
        guard columns.indices.contains(index), index < table.tableColumns.count else { return }
        let width = (table.tableColumns[index].width - (index == 0 ? Self.gutter : 0)).rounded()
        columns[index].width = width
        table.tableColumns[index].width = tableWidth(of: columns[index])
        table.fitRows()
        var updated = view
        var saved = updated.widths ?? [:]
        saved[columns[index].id] = Double(width)
        updated.widths = saved
        save(updated)
    }

    /// Moves a dragged column past the middle of its neighbors; returns
    /// where it is now. The title stays first.
    func dragColumn(_ column: Int, toward x: CGFloat) -> Int {
        var column = column
        while column + 1 < columns.count, x > table.rect(ofColumn: column + 1).midX {
            moveColumn(column, to: column + 1)
            column += 1
        }
        while column - 1 >= 1, x < table.rect(ofColumn: column - 1).midX {
            moveColumn(column, to: column - 1)
            column -= 1
        }
        return column
    }

    private func moveColumn(_ from: Int, to: Int) {
        table.moveColumn(from, toColumn: to)
        columns.insert(columns.remove(at: from), at: to)
    }

    func saveColumnOrder() {
        var updated = view
        updated.show = columns.dropFirst().map(\.id)
        save(updated)
    }

    /// What a header click offers: sorting, moving, the width, hiding.
    func columnMenu(_ index: Int) -> NSMenu? {
        guard columns.indices.contains(index) else { return nil }
        let id = columns[index].id
        let sort = sortDirection(id)
        let canHide = index > 0
        var entries: [MenuEntry] = [
            .action(String(localized: "Sort Ascending"), "arrow.up", isOn: sort == .asc) { [weak self] in self?.setSort(id, sort == .asc ? nil : .asc) },
            .action(String(localized: "Sort Descending"), "arrow.down", isOn: sort == .desc) { [weak self] in self?.setSort(id, sort == .desc ? nil : .desc) },
        ]
        if canHide {
            entries.append(.divider)
            entries.append(.action(String(localized: "Move Left"), "arrow.left", isEnabled: index > 1) { [weak self] in self?.shiftColumn(id, by: -1) })
            entries.append(.action(String(localized: "Move Right"), "arrow.right", isEnabled: index < columns.count - 1) { [weak self] in self?.shiftColumn(id, by: 1) })
        }
        entries.append(.divider)
        entries.append(.action(String(localized: "Reset Width"), "arrow.left.and.right") { [weak self] in self?.resetWidth(id) })
        if canHide {
            entries.append(.action(String(localized: "Hide Field"), "eye.slash") { [weak self] in self?.hide(id) })
        }
        return MenuBuilder.menu(entries)
    }

    private func setSort(_ field: String, _ direction: SortRule.Direction?) {
        guard let base else { return }
        // Only tried, until Update View in the toolbar saves it.
        view.sort = direction.map { [SortRule(field: field, dir: $0)] }
        model.trySort(view.sort, of: view.id, in: base)
    }

    private func hide(_ field: String) {
        var updated = view
        updated.show = columns.dropFirst().map(\.id).filter { $0 != field }
        save(updated)
    }

    private func shiftColumn(_ field: String, by step: Int) {
        var ids = columns.dropFirst().map(\.id)
        guard let index = ids.firstIndex(of: field), ids.indices.contains(index + step) else { return }
        ids.swapAt(index, index + step)
        var updated = view
        updated.show = ids
        save(updated)
    }

    private func resetWidth(_ field: String) {
        var updated = view
        updated.widths?[field] = nil
        save(updated)
    }

    // MARK: Dropping images

    private func imageTarget(_ info: any NSDraggingInfo) -> (row: Int, cell: NSRect, item: BaseItem, field: FieldDefinition)? {
        let point = table.convert(info.draggingLocation, from: nil)
        let row = table.row(at: point)
        guard row >= 0, case .item(let item) = rows[row], let column = column(at: point, row: row), column > 0 else { return nil }
        let field = columns[column].field
        guard field.type == .image, Self.isEditable(item, field) else { return nil }
        return (row, table.frameOfCell(atColumn: column, row: row), item, field)
    }

    func tableView(
        _ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        // An image held over an Image cell lights the cell.
        if let target = imageTarget(info) {
            tableView.setDropRow(target.row, dropOperation: .on)
            table.showDropHighlight(cell: target.cell)
            return .copy
        }
        // Elsewhere, files from the Finder are copied into the base, and
        // the whole view lights.
        return table.answerFiles(info, base: base)
    }

    func tableView(
        _ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation
    ) -> Bool {
        table.hideDropHighlight()
        guard let target = imageTarget(info) else { return FileDrop.accept(info, model: model, base: base) }
        let folder = target.item.url.deletingLastPathComponent()
        let pasteboard = info.draggingPasteboard
        var value: String?
        if let file = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            value = model.importImage(from: file, into: folder, locked: target.item.isSealedWhole)
        } else if let link = (pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.first {
            value = link.absoluteString
        } else if let data = pasteboard.data(forType: .png)
            ?? pasteboard.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) {
            value = model.importImage(data: data, extension: "png", into: folder, locked: target.item.isSealedWhole)
        }
        guard let value else { return false }
        set(.text(value), field: target.field, item: target.item)
        return true
    }
}

extension TableController: NSDraggingSource {
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy, .generic] : .copy
    }
}

// MARK: - Table

/// The table. Its title column scrolls with the others; a group's and the
/// New line's title cells run on to the right edge of what shows.
final class GridTableView: DropTableView {
    weak var controller: TableController?

    /// Where the last column ends, and the lines with it; worked out once
    /// per change of the columns, as each line asks each time it is placed.
    private(set) var columnsEnd: CGFloat?

    /// After a column was added, removed or resized: the lines follow.
    func fitRows() {
        columnsEnd = numberOfColumns > 0 ? rect(ofColumn: numberOfColumns - 1).maxX : nil
        enumerateAvailableRowViews { rowView, _ in (rowView as? GridRowView)?.fitToColumns() }
        placeOutline()
    }

    var look: TableStyle { controller?.look ?? .framed }

    /// Where the lines end: at the page's margin, or after the last column
    /// when the table is wider than the page.
    var linesEnd: CGFloat {
        let page = enclosingScrollView?.contentView.bounds.width ?? bounds.width
        return max(columnsEnd ?? 0, page - TableController.gutter)
    }

    private let outline = TableOutline()

    /// Fits the outline to the rows. It starts far above them, under the
    /// header, which draws its top.
    func placeOutline() {
        guard look == .framed, numberOfRows > 0 else {
            outline.isHidden = true
            return
        }
        if outline.superview == nil { addSubview(outline) }
        outline.isHidden = false
        let above: CGFloat = 600
        let frame = NSRect(
            x: TableController.gutter, y: -above, width: linesEnd - TableController.gutter,
            height: rect(ofRow: numberOfRows - 1).maxY + above)
        if outline.frame != frame { outline.frame = frame }
    }

    override func tile() {
        super.tile()
        placeOutline()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let isResized = newSize.width != frame.width
        super.setFrameSize(newSize)
        guard isResized else { return }
        needsDisplay = true
        placeOutline()
        controller?.placeLookPicker()
    }

    /// The tint of a note's line, up to where the lines end, in the part
    /// being drawn: each view draws its own piece of it, once.
    func fillTint(_ color: NSColor, y: CGFloat, height: CGFloat, in part: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: part).addClip()
        let rect = NSRect(x: TableController.gutter, y: y, width: linesEnd - TableController.gutter, height: height)
        if look == .framed {
            CellDrawing.fill(rect, color)
        } else {
            color.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 0, dy: 1), xRadius: Theme.controlRadius, yRadius: Theme.controlRadius).fill()
        }
    }

    /// Redraws a line past its last column.
    func redrawMargin(of rowView: NSView) {
        guard let columnsEnd, bounds.maxX > columnsEnd else { return }
        setNeedsDisplay(NSRect(x: columnsEnd, y: rowView.frame.minY, width: bounds.maxX - columnsEnd, height: rowView.frame.height))
    }

    /// A note's line and its tint run on past the last column to the page's
    /// margin. The rows stay as wide as the columns, so this part is the
    /// table's own background.
    override func drawBackground(inClipRect clipRect: NSRect) {
        super.drawBackground(inClipRect: clipRect)
        guard let columnsEnd, clipRect.maxX > columnsEnd, let lines = controller?.rows else { return }
        let line = CellDrawing.hairline(in: self)
        let rows = self.rows(in: clipRect)
        let end = linesEnd
        let margin = clipRect.intersection(NSRect(x: columnsEnd, y: clipRect.minY, width: clipRect.maxX - columnsEnd, height: clipRect.height))
        for row in rows.location..<(rows.location + rows.length) where lines.indices.contains(row) {
            let rect = rect(ofRow: row)
            if let tint = (rowView(atRow: row, makeIfNecessary: false) as? GridRowView)?.tint {
                fillTint(tint, y: rect.minY, height: rect.height, in: margin)
            }
            guard look == .framed else { continue }
            switch lines[row].kind {
            case .item, .group:
                CellDrawing.fill(NSRect(x: columnsEnd, y: rect.maxY - line, width: end - columnsEnd, height: line), CellDrawing.gridLine)
            case .totals:
                CellDrawing.fill(NSRect(x: columnsEnd, y: rect.minY, width: end - columnsEnd, height: line), CellDrawing.gridLine)
            case .new:
                break
            }
        }
    }

    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        guard column == 0 else { return frame }
        let visible = visibleRect
        if controller?.isFullWidth(row) == true {
            frame.size.width = max(frame.width, min(visible.maxX, columnsEnd ?? visible.maxX) - frame.minX)
        }
        return frame
    }

    /// Fits the full-width title cells to what shows after a sideways
    /// scroll.
    func repositionPinnedCells() {
        enumerateAvailableRowViews { rowView, row in
            guard let cell = (rowView as? GridRowView)?.titleCell else { return }
            let frame = rowView.convert(frameOfCell(atColumn: 0, row: row), from: self)
            if cell.frame != frame { cell.frame = frame }
        }
    }

    override func keyDown(with event: NSEvent) {
        if controller?.keyDown(event) != true {
            super.keyDown(with: event)
        }
    }
}

/// The table's outline, a card's, over its rows. It draws nothing itself:
/// its layer has a border, whatever its height.
private final class TableOutline: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // Over the title cells, which keep a layer of their own.
        layer?.zPosition = 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = Theme.cardRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = CellDrawing.hairline(in: self)
        layer?.borderColor = CellDrawing.gridLine.cgColor
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A line of the table: its tint under the pointer or while its note is
/// open, and the grid.
final class GridRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("GridRowView")

    override init(frame: NSRect) {
        super.init(frame: frame)
        // One layer a row rather than one a cell: each layer costs a
        // backing store to make, draw and send on every frame it changes.
        canDrawSubviewsIntoLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewWillDraw() {
        super.viewWillDraw()
        keepsDrawingInEightBits()
    }

    var kind: TableLine.Kind = .item {
        didSet { if kind != oldValue { needsDisplay = true } }
    }
    var isHovered = false {
        didSet { if isHovered != oldValue { redraw() } }
    }
    var isOpen = false {
        didSet { if isOpen != oldValue { redraw() } }
    }
    /// Whether the chat asks to change this note: lit in the accent until
    /// the person applies or discards.
    var isProposed = false {
        didSet { if isProposed != oldValue { redraw() } }
    }

    /// The tint of a note's line, which its title cell paints too.
    var tint: NSColor? {
        guard kind == .item else { return nil }
        if isOpen || isProposed { return CellDrawing.accentFill }
        return isHovered ? CellDrawing.hover : nil
    }

    /// The title cell, once the row has its cells: before that, as when
    /// the table sets up a new row, `view(atColumn:)` throws.
    var titleCell: NSView? {
        numberOfColumns > 0 ? view(atColumn: 0) as? NSView : nil
    }

    private func redraw() {
        needsDisplay = true
        titleCell?.needsDisplay = true
        (superview as? GridTableView)?.redrawMargin(of: self)
    }

    override var isFlipped: Bool { true }

    /// As wide as the columns rather than the table, which fills its view:
    /// the note panel opening or closing then leaves the lines on screen as
    /// they are, rather than resizing and drawing each one again. Past the
    /// last column the table's background shows, in the same color.
    override func setFrameSize(_ newSize: NSSize) {
        let size = NSSize(width: (superview as? GridTableView)?.columnsEnd ?? newSize.width, height: newSize.height)
        if size != frame.size { super.setFrameSize(size) }
    }

    override var frame: NSRect {
        get { super.frame }
        set {
            let width = (superview as? GridTableView)?.columnsEnd ?? newValue.width
            let fitted = NSRect(x: newValue.minX, y: newValue.minY, width: width, height: newValue.height)
            if fitted != super.frame { super.frame = fitted }
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        fitToColumns()
    }

    func fitToColumns() {
        setFrameSize(frame.size)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        CellDrawing.fill(dirtyRect, CellDrawing.well)
        guard let table = superview as? GridTableView, let end = table.columnsEnd else { return }
        if let tint { table.fillTint(tint, y: 0, height: bounds.height, in: dirtyRect) }
        guard table.look == .framed else { return }
        let line = CellDrawing.hairline(in: self)
        let start = TableController.gutter
        switch kind {
        case .item, .group:
            CellDrawing.fill(NSRect(x: start, y: bounds.height - line, width: end - start, height: line), CellDrawing.gridLine)
        case .totals:
            CellDrawing.fill(NSRect(x: start, y: 0, width: end - start, height: line), CellDrawing.gridLine)
        case .new:
            break
        }
    }

    override func drawSelection(in dirtyRect: NSRect) {}

    /// The title cell takes the clicks where it covers other cells.
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let pinned = titleCell {
            let local = convert(point, from: superview)
            if pinned.frame.contains(local) { return pinned.hitTest(local) ?? self }
        }
        return super.hitTest(point)
    }
}

// MARK: - Cells

/// A cell that draws its value: the title with its icon, a value of any
/// type, a group's title, "New" or a total. It holds no controls: even an
/// editable checkbox is drawn.
final class GridCell: NSView, DrawsLinks {
    static let pinnedID = NSUserInterfaceItemIdentifier("GridPinnedCell")
    static let valueID = NSUserInterfaceItemIdentifier("GridValueCell")

    enum Content {
        case title(BaseItem)
        case value(BaseItem, FieldDefinition)
        case group(value: String?, field: FieldDefinition, count: Int)
        case new
        case totalsTitle(Int)
        case total(String?)
    }

    weak var controller: TableController?
    private(set) var content = Content.new
    var isOutlined = false {
        didSet { if isOutlined != oldValue { needsDisplay = true } }
    }
    private var starRects: [NSRect] = []
    /// Where an editable checkbox is drawn, for clicks.
    private(set) var checkboxRect: NSRect?
    let links = LinkTargets()
    private let thumbnail = CellThumbnail()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        // The other cells draw into their row's layer; the title cell keeps
        // its own, drawn over the columns scrolled under it.
        if identifier == Self.pinnedID {
            wantsLayer = true
            layerContentsRedrawPolicy = .onSetNeedsDisplay
            layer?.zPosition = 1
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewWillDraw() {
        super.viewWillDraw()
        keepsDrawingInEightBits()
    }

    private var isPinned: Bool { identifier == Self.pinnedID }

    func configure(_ content: Content, isOutlined: Bool) {
        self.content = content
        self.isOutlined = isOutlined
        checkboxRect = nil
        if case .value(let item, let field) = content, field.type == .image, let model = controller?.model {
            let raw = ViewEngine.value(of: item, field: field.id)?.textValue
            thumbnail.show(model.imageURL(for: raw, in: item.url.deletingLastPathComponent())) { [weak self] in
                self?.needsDisplay = true
            }
        } else if case .title(let item) = content {
            thumbnail.show(controller?.picture(of: item)) { [weak self] in self?.needsDisplay = true }
        }
        needsDisplay = true
    }

    /// The star under a point, from 1.
    func star(at point: NSPoint) -> Int? {
        starRects.firstIndex { $0.contains(point) }.map { $0 + 1 }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        links.removeAll()
        let row = superview as? GridRowView
        let isFramed = controller?.look == .framed
        let gutter = TableController.gutter
        let line = CellDrawing.hairline(in: self)
        let midY = bounds.midY
        switch content {
        case .title(let item):
            drawPinnedBackground(tint: row?.tint, bottomLine: true, line: line)
            var maxX = bounds.width - 10
            if row?.isHovered == true || row?.isOpen == true {
                maxX = drawOpenPill(maxX: maxX, midY: midY) - 8
            }
            var x = gutter + 10
            if let picture = thumbnail.image {
                let side: CGFloat = isFramed ? 26 : 28
                CellDrawing.thumbnail(
                    picture, failed: false, in: NSRect(x: x, y: midY - side / 2, width: side, height: side), radius: 6)
                x += side + 9
            }
            let end = CellDrawing.text(
                item.title, font: CellDrawing.bodyMedium, color: .labelColor, x: x, midY: midY,
                maxX: maxX - CellDrawing.kindMarkWidth(item))
            CellDrawing.kindMark(item, color: .secondaryLabelColor, x: end, midY: midY)
        case .value(let item, let field):
            drawValue(item, field, midY: midY)
        case .group(let value, let field, let count):
            CellDrawing.fill(bounds, CellDrawing.well)
            // The title sits 20 points below the line above, 8 above the notes.
            drawGroup(value, field: field, count: count, midY: 30)
            if isFramed {
                CellDrawing.fill(NSRect(x: gutter, y: bounds.height - line, width: bounds.width - gutter, height: line), CellDrawing.gridLine)
            }
        case .new:
            CellDrawing.fill(bounds, CellDrawing.well)
            let color: NSColor = row?.isHovered == true ? .secondaryLabelColor : .tertiaryLabelColor
            let end = CellDrawing.drawSymbol("plus", size: 11, weight: .medium, color: color, x: gutter + 10, midY: midY)
            CellDrawing.text(String(localized: "New"), font: CellDrawing.body, color: color, x: end + 8, midY: midY, maxX: bounds.width - 10)
        case .totalsTitle(let count):
            drawPinnedBackground(tint: nil, bottomLine: false, line: line)
            if isFramed {
                CellDrawing.fill(NSRect(x: gutter, y: 0, width: bounds.width - gutter, height: line), CellDrawing.gridLine)
            }
            CellDrawing.text(
                ColumnTotal.count(count), font: CellDrawing.smallMedium, color: .secondaryLabelColor,
                x: gutter + 10, midY: midY, maxX: bounds.width - 10)
        case .total(let text):
            if let text {
                CellDrawing.text(text, font: CellDrawing.smallNumber, color: .secondaryLabelColor, x: 10, midY: midY, maxX: bounds.width - 10)
            }
        }
        if isOutlined {
            let area = isPinned ? NSRect(x: gutter, y: 0, width: bounds.width - gutter, height: bounds.height) : bounds
            let path = NSBezierPath(roundedRect: area.insetBy(dx: 3, dy: 3), xRadius: Theme.cellRadius, yRadius: Theme.cellRadius)
            path.lineWidth = 2
            CellDrawing.accent.setStroke()
            path.stroke()
        }
    }

    /// The title column covers what scrolls under it, so it paints its own
    /// background, tint and grid lines.
    private func drawPinnedBackground(tint: NSColor?, bottomLine: Bool, line: CGFloat) {
        let gutter = TableController.gutter
        CellDrawing.fill(bounds, CellDrawing.well)
        if let tint { controller?.table.fillTint(tint, y: 0, height: bounds.height, in: bounds) }
        guard controller?.look == .framed else { return }
        CellDrawing.fill(NSRect(x: bounds.width - line, y: 0, width: line, height: bounds.height), CellDrawing.gridLine)
        if bottomLine {
            CellDrawing.fill(NSRect(x: gutter, y: bounds.height - line, width: bounds.width - gutter, height: line), CellDrawing.gridLine)
        }
    }

    /// "Open" at the end of the title, on the row under the pointer or
    /// whose note is open. Returns where it starts.
    private func drawOpenPill(maxX: CGFloat, midY: CGFloat) -> CGFloat {
        let width = CellDrawing.width(of: String(localized: "Open"), font: CellDrawing.smallMedium) + 16
        let rect = NSRect(x: maxX - width, y: midY - 10, width: width, height: 20)
        CellDrawing.quietFill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: Theme.cellRadius, yRadius: Theme.cellRadius).fill()
        CellDrawing.text(String(localized: "Open"), font: CellDrawing.smallMedium, color: .secondaryLabelColor, x: rect.minX + 8, midY: midY, maxX: rect.maxX - 7)
        return rect.minX
    }

    private func drawValue(_ item: BaseItem, _ field: FieldDefinition, midY: CGFloat) {
        starRects = []
        checkboxRect = nil
        let editable = TableController.isEditable(item, field)
        let x: CGFloat = 10
        let maxX = bounds.width - 10
        if editable, field.type == .checkbox {
            let isOn = ViewEngine.value(of: item, field: field.id)?.boolValue == true
            checkboxRect = CellDrawing.checkbox(isOn: isOn, x: x, midY: midY)
            return
        }
        if !editable, field.id == "created" || field.id == "modified" {
            let text = field.id == "created" ? item.created.shortLabel : item.modified.listLabel
            CellDrawing.text(text, font: CellDrawing.body, color: .secondaryLabelColor, x: x, midY: midY, maxX: maxX)
            return
        }
        let value = ViewEngine.value(of: item, field: field.id)
        if let line = value?.nestedLine {
            CellDrawing.text(line, font: CellDrawing.body, color: .secondaryLabelColor, x: x, midY: midY, maxX: maxX)
            return
        }
        if field.type == .rating, editable || value != nil {
            // An editable rating shows its empty stars, to be clicked.
            let rects = CellDrawing.stars(value?.stars ?? 0, max: field.starCount, size: CellDrawing.starSize, x: x, midY: midY)
            if editable { starRects = rects }
            return
        }
        guard let value, let model = controller?.model else { return }
        let dark = CellDrawing.isDark(self)
        switch field.type {
        case .select:
            if let text = value.textValue {
                CellDrawing.chip(text, color: model.tagBaseColor(text), dark: dark, x: x, midY: midY, maxX: maxX)
            }
        case .multiSelect:
            var position = x
            for text in value.listValue.prefix(3) {
                position = CellDrawing.chip(text, color: model.tagBaseColor(text), dark: dark, x: position, midY: midY, maxX: maxX) + 4
            }
        case .checkbox:
            CellDrawing.checkbox(isOn: value.boolValue == true, x: x, midY: midY)
        case .date:
            let text = value.textValue.flatMap(DateParsing.parse)?.shortLabel ?? value.textValue ?? ""
            let end = CellDrawing.drawSymbol("calendar", size: 11, color: .secondaryLabelColor, x: x, midY: midY)
            CellDrawing.text(text, font: CellDrawing.body, color: .secondaryLabelColor, x: end + 4, midY: midY, maxX: maxX)
        case .image:
            guard let raw = value.textValue else { return }
            CellDrawing.thumbnail(thumbnail.image, failed: thumbnail.failed, in: NSRect(x: x, y: midY - 10, width: 20, height: 20))
            CellDrawing.text(
                ImageSource.label(for: raw), font: CellDrawing.body, color: editable ? .labelColor : .secondaryLabelColor,
                x: x + 28, midY: midY, maxX: maxX)
        case .url:
            if editable {
                CellDrawing.editableLink(value.textValue ?? "", font: CellDrawing.body, x: x, midY: midY, maxX: maxX, links: links)
            } else {
                CellDrawing.link(
                    value.textValue ?? "", font: CellDrawing.body, color: .secondaryLabelColor,
                    x: x, midY: midY, maxX: maxX, links: links)
            }
        default:
            CellDrawing.text(
                value.textValue ?? "", font: CellDrawing.body, color: editable ? .labelColor : .secondaryLabelColor,
                x: x, midY: midY, maxX: maxX)
        }
    }

    /// A group's value drawn as in the cells, and its number of notes.
    private func drawGroup(_ value: String?, field: FieldDefinition, count: Int, midY: CGFloat) {
        CellDrawing.groupTitle(
            value, field: field, count: count, model: controller?.model, dark: CellDrawing.isDark(self),
            x: TableController.gutter + 10, midY: midY, maxX: bounds.width - 10)
    }
}

// MARK: - Header

/// The column titles, drawn here.
/// A click opens a column's menu, its edge resizes it, a drag moves it.
final class GridHeaderView: NSTableHeaderView {
    weak var controller: TableController?
    private var hovered: Int?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    private var isFramed: Bool { controller?.look != .open }

    /// The room over the outline, below the toolbar.
    var top: CGFloat { isFramed ? 8 : 0 }

    /// Where a column's title is drawn.
    func headerFrame(_ column: Int) -> NSRect {
        guard let tableView, column >= 0, column < tableView.numberOfColumns else { return .zero }
        var rect = tableView.rect(ofColumn: column)
        rect.origin.y = top
        rect.size.height = bounds.height - top
        return rect
    }

    override func draw(_ dirtyRect: NSRect) {
        CellDrawing.fill(dirtyRect, CellDrawing.well)
        guard let tableView, let controller, tableView.numberOfColumns > 0,
              controller.columns.count == tableView.numberOfColumns
        else { return }
        let line = CellDrawing.hairline(in: self)
        for column in Array(1..<tableView.numberOfColumns) + [0] {
            drawTitle(column, controller: controller, line: line)
        }
        guard isFramed, let end = (tableView as? GridTableView)?.linesEnd else { return }
        let start = TableController.gutter
        CellDrawing.fill(NSRect(x: start, y: bounds.height - line, width: end - start, height: line), CellDrawing.gridLine)
        // The top of the table's outline, whose sides go on over the rows.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        let rect = CGRect(x: start, y: top, width: end - start, height: bounds.height + Theme.cardRadius * 2)
            .insetBy(dx: line / 2, dy: line / 2)
        let path = NSBezierPath(cgPath: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).path(in: rect).cgPath)
        path.lineWidth = line
        CellDrawing.gridLine.setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawTitle(_ column: Int, controller: TableController, line: CGFloat) {
        var rect = headerFrame(column)
        if column == 0 {
            CellDrawing.fill(rect, CellDrawing.well)
            rect.origin.x += TableController.gutter
            rect.size.width -= TableController.gutter
        }
        let field = controller.columns[column].field
        let sort = controller.sortDirection(field.id)
        let isHovered = hovered == column
        if isHovered {
            // Rounded, inside the column's lines, as a row under the pointer.
            CellDrawing.hover.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 3), xRadius: Theme.controlRadius, yRadius: Theme.controlRadius).fill()
        }
        let midY = rect.midY
        let color: NSColor = sort != nil || isHovered ? .labelColor : .secondaryLabelColor
        let symbolEnd = CellDrawing.drawSymbol(field.symbol, size: 11, color: .tertiaryLabelColor, x: rect.minX + 10, midY: midY)
        let end = CellDrawing.text(field.name, font: CellDrawing.smallMedium, color: color, x: symbolEnd + 6, midY: midY, maxX: rect.maxX - (sort == nil ? 10 : 26))
        if let sort {
            CellDrawing.drawSymbol(sort == .asc ? "chevron.up" : "chevron.down", size: 9, weight: .semibold, color: color, x: end + 6, midY: midY)
        }
        if isFramed, column == 0 {
            CellDrawing.fill(NSRect(x: rect.maxX - line, y: top, width: line, height: bounds.height - top), CellDrawing.gridLine)
        }
    }

    /// The column under a point, and whether the point is on its right
    /// edge.
    private func hit(at point: NSPoint) -> (column: Int, isEdge: Bool)? {
        guard let tableView, tableView.numberOfColumns > 0 else { return nil }
        let title = headerFrame(0)
        if abs(point.x - title.maxX) <= 4 { return (0, true) }
        if title.contains(point) { return point.x < title.minX + TableController.gutter ? nil : (0, false) }
        for column in 1..<tableView.numberOfColumns {
            let rect = headerFrame(column)
            if rect.maxX > title.maxX + 4, abs(point.x - rect.maxX) <= 4 { return (column, true) }
        }
        for column in 1..<tableView.numberOfColumns where headerFrame(column).contains(point) {
            return (column, false)
        }
        return nil
    }

    private func setHovered(_ column: Int?) {
        guard column != hovered else { return }
        hovered = column
        needsDisplay = true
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
        let hit = hit(at: convert(event.locationInWindow, from: nil))
        setHovered(hit?.isEdge == false ? hit?.column : nil)
        (hit?.isEdge == true ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(nil)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller, let window, let hit = hit(at: convert(event.locationInWindow, from: nil)) else { return }
        if hit.isEdge {
            resize(hit.column, from: event, controller: controller, window: window)
            return
        }
        var column = hit.column
        var isDragging = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
            if !isDragging {
                isDragging = column > 0 && abs(next.locationInWindow.x - event.locationInWindow.x) > 4
            }
            guard isDragging else { continue }
            _ = tableView?.autoscroll(with: next)
            column = controller.dragColumn(column, toward: convert(next.locationInWindow, from: nil).x)
            needsDisplay = true
        }
        if isDragging {
            controller.saveColumnOrder()
        } else if let menu = controller.columnMenu(hit.column) {
            let rect = headerFrame(hit.column)
            _ = menu.popUp(positioning: nil, at: NSPoint(x: rect.minX + (hit.column == 0 ? TableController.gutter : 0), y: rect.maxY), in: self)
        }
    }

    private func resize(_ column: Int, from event: NSEvent, controller: TableController, window: NSWindow) {
        guard let tableView, column < tableView.tableColumns.count else { return }
        let tableColumn = tableView.tableColumns[column]
        let start = tableColumn.width
        let minimum = TableController.minWidth + (column == 0 ? TableController.gutter : 0)
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            tableColumn.width = max(minimum, start + next.locationInWindow.x - event.locationInWindow.x)
            (tableView as? GridTableView)?.fitRows()
            needsDisplay = true
            if next.type == .leftMouseUp { break }
        }
        controller.saveWidth(column: column)
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let hit = hit(at: convert(event.locationInWindow, from: nil)) else { return nil }
        return controller?.columnMenu(hit.column)
    }
}

extension TableController: NotesPage {
    func pageWillHide() {
        finishTextEditing()
        popover?.close()
        hover(at: nil)
    }

    func openItemDidChange(_ id: String?) {
        let old = openItemID
        guard id != old else { return }
        openItemID = id
        markOpen(changedFrom: old)
    }

    func baseDidMove(to id: String) {
        base?.id = id
    }
}
