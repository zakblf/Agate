import AppKit

/// A note's table on the Mac, over its hidden Markdown: drawn in one view,
/// which scrolls sideways when the table is wider than the page. A click
/// in a cell edits it in a field; Tab goes to the next cell, Return to the
/// one below, Shift-Return writes a line break, Escape leaves the cell as
/// it was. A right click inserts or removes rows and columns.
final class TableBlockView: NSScrollView {
    let model: TableEditorModel
    private let grid: TableGridView

    /// The table as laid out for the page.
    var tableLayout: TableGrid? {
        get { grid.tableLayout }
        set {
            grid.tableLayout = newValue
            grid.setFrameSize(newValue?.size ?? .zero)
            grid.needsDisplay = true
        }
    }

    /// What `tableLayout` was laid out from, set by the editor: a key
    /// typed elsewhere in the note leaves the table as it is drawn.
    var layoutKey: String?

    init(model: TableEditorModel) {
        self.model = model
        grid = TableGridView(model: model)
        super.init(frame: .zero)
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = false
        hasHorizontalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        quietScrollers()
        verticalScrollElasticity = .none
        documentView = grid
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The page scrolls up and down over the table; only a sideways swipe
    /// over a table wider than the page scrolls it.
    override func scrollWheel(with event: NSEvent) {
        if grid.frame.width <= contentSize.width || abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// The table itself, drawn from its layout, top down.
private final class TableGridView: NSView, NSTextFieldDelegate {
    let model: TableEditorModel
    var tableLayout: TableGrid? {
        didSet {
            placeField()
            spokenRows = nil
        }
    }
    private var field: NSTextField?
    private var editing: (row: Int, column: Int)?

    init(model: TableEditorModel) {
        self.model = model
        super.init(frame: .zero)
    }

    // MARK: VoiceOver

    /// The table's rows and cells for VoiceOver, made when it first asks,
    /// again once the table changed.
    private var spokenRows: [NSAccessibilityElement]?

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .table }

    override func accessibilityLabel() -> String? {
        Spoken.table(rows: model.table.rows.count, columns: model.table.columnCount)
    }

    override func accessibilityRowCount() -> Int { tableLayout?.rowHeights.count ?? 0 }
    override func accessibilityColumnCount() -> Int { tableLayout?.columnWidths.count ?? 0 }
    override func accessibilityRows() -> [Any]? { rowElements() }
    override func accessibilityChildren() -> [Any]? { rowElements() }

    private func rowElements() -> [NSAccessibilityElement] {
        if let spokenRows { return spokenRows }
        guard let layout = tableLayout else { return [] }
        let header = layout.cells.first ?? []
        let rows = layout.cells.enumerated().map { row, texts in
            let top = layout.rowHeights.prefix(row).reduce(0, +)
            let line = TableElement(frame: { [weak self] in
                self.map { NSAccessibility.screenRect(fromView: $0, rect: NSRect(x: 0, y: top, width: layout.gridWidth, height: layout.rowHeights[row])) } ?? .zero
            })
            line.setAccessibilityRole(.row)
            line.setAccessibilityParent(self)
            line.setAccessibilityIndex(row)
            line.setAccessibilityChildren(texts.enumerated().map { column, text in
                let cell = TableElement(frame: { [weak self] in
                    self.map { NSAccessibility.screenRect(fromView: $0, rect: layout.cellRect(row: row, column: column)) } ?? .zero
                }, press: { [weak self] in self?.edit(row: row, column: column) })
                cell.setAccessibilityRole(.cell)
                cell.setAccessibilityParent(line)
                // A cell says its column, as a header cell would.
                let title = row > 0 && column < header.count ? header[column].string : ""
                cell.setAccessibilityLabel(title.isEmpty ? text.string : "\(title): \(text.string)")
                cell.setAccessibilityRowIndexRange(NSRange(location: row, length: 1))
                cell.setAccessibilityColumnIndexRange(NSRange(location: column, length: 1))
                return cell
            })
            return line
        }
        spokenRows = rows
        return rows
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        tableLayout?.draw(in: dirtyRect, editing: editing)
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        guard let layout = tableLayout else { return super.mouseDown(with: event) }
        switch layout.hit(convert(event.locationInWindow, from: nil)) {
        case .cell(let row, let column):
            edit(row: row, column: column)
        case .addColumn:
            commit()
            model.change { $0.insertColumn(at: $0.columnCount) }
            edit(row: 0, column: model.table.columnCount - 1)
        case .addRow:
            commit()
            model.change { $0.insertRow(at: $0.rows.count) }
            edit(row: model.table.rows.count, column: 0)
        case nil:
            super.mouseDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let layout = tableLayout, case .cell(let row, let column) = layout.hit(convert(event.locationInWindow, from: nil)) else { return nil }
        commit()
        let menu = NSMenu()
        for action in model.actions(row: row) {
            if action.isDestructive, !menu.items.contains(where: \.isSeparatorItem) {
                menu.addItem(.separator())
            }
            let item = NSMenuItem(title: action.title, action: #selector(performChoice(_:)), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            item.target = self
            item.representedObject = MenuChoice(action: action, row: row, column: column)
            menu.addItem(item)
        }
        return menu
    }

    private final class MenuChoice: NSObject {
        let action: TableEditorModel.Action
        let row: Int
        let column: Int

        init(action: TableEditorModel.Action, row: Int, column: Int) {
            self.action = action
            self.row = row
            self.column = column
        }
    }

    @objc private func performChoice(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? MenuChoice else { return }
        model.perform(choice.action, row: choice.row, column: choice.column)
    }

    override func resetCursorRects() {
        guard let layout = tableLayout else { return }
        addCursorRect(NSRect(x: 0, y: 0, width: layout.gridWidth, height: layout.gridHeight), cursor: .iBeam)
        addCursorRect(layout.addColumnRect, cursor: .arrow)
        addCursorRect(layout.addRowRect, cursor: .arrow)
    }

    // MARK: Editing

    /// Opens a field over the cell, with its Markdown, the caret at its end.
    func edit(row: Int, column: Int) {
        commit()
        guard row <= model.table.rows.count, column < model.table.columnCount else { return }
        let field = NSTextField(string: model.table.cell(row: row, column: column))
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = row == 0 ? MarkdownStyler.boldBodyFont : MarkdownStyler.bodyFont
        field.textColor = Palette.text
        field.usesSingleLineMode = false
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.delegate = self
        self.field = field
        editing = (row, column)
        addSubview(field)
        placeField()
        needsDisplay = true
        window?.makeFirstResponder(field)
        if let editor = field.currentEditor() {
            editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
    }

    /// The field over its cell, as tall as its text when that is taller.
    private func placeField() {
        guard let field, let editing, let layout = tableLayout,
              editing.row < layout.rowHeights.count, editing.column < layout.columnWidths.count else { return }
        let cell = layout.cellRect(row: editing.row, column: editing.column)
        // The field's own cell keeps 2 points either side of its text.
        var frame = cell.insetBy(dx: TableGrid.padding.width - 2, dy: TableGrid.padding.height - 1)
        let fitting = field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: frame.width, height: .greatestFiniteMagnitude)).height ?? 0
        frame.size.height = max(frame.height, fitting)
        field.frame = frame
    }

    /// Writes the cell being edited and closes its field.
    func commit() {
        guard let field, let editing else { return }
        let value = field.stringValue
        close(field)
        model.change { $0.setCell(row: editing.row, column: editing.column, to: value) }
    }

    /// Closes the field without writing it.
    private func cancel() {
        guard let field else { return }
        close(field)
        window?.makeFirstResponder(textView)
    }

    private func close(_ field: NSTextField) {
        field.delegate = nil
        self.field = nil
        editing = nil
        let hadFocus = field.currentEditor() != nil
        field.removeFromSuperview()
        if hadFocus { window?.makeFirstResponder(textView) }
        needsDisplay = true
    }

    /// The note's text view, which the caret goes back to.
    private var textView: NSTextView? {
        var view = superview
        while let current = view, !(current is NSTextView) { view = current.superview }
        return view as? NSTextView
    }

    func controlTextDidChange(_ notification: Notification) {
        placeField()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commit()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let editing else { return false }
        switch selector {
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            let step = selector == #selector(NSResponder.insertTab(_:)) ? 1 : -1
            let next = model.cell(after: editing, by: step)
            commit()
            if let next { edit(row: next.row, column: next.column) }
            return true
        case #selector(NSResponder.insertNewline(_:)):
            let below = editing.row < model.table.rows.count ? (row: editing.row + 1, column: editing.column) : nil
            commit()
            if let below { edit(row: below.row, column: below.column) }
            return true
        case #selector(NSResponder.insertLineBreak(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("<br>", replacementRange: textView.selectedRange())
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            cancel()
            return true
        default:
            return false
        }
    }
}

/// A row or a cell of a table for VoiceOver, where the table now is on
/// screen. Pressing a cell edits it.
private final class TableElement: NSAccessibilityElement {
    private let frame: @MainActor () -> NSRect
    private let press: (@MainActor () -> Void)?

    init(frame: @escaping @MainActor () -> NSRect, press: (@MainActor () -> Void)? = nil) {
        self.frame = frame
        self.press = press
        super.init()
    }

    override func accessibilityFrame() -> NSRect {
        let frame = frame
        return MainActor.assumeIsolated { frame() }
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        MainActor.assumeIsolated { press() }
        return true
    }
}
