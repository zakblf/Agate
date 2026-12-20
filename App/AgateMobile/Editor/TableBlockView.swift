import UIKit

/// A note's table on the iPhone, over its hidden Markdown: drawn in one
/// view, which scrolls sideways when the table is wider than the page. A
/// tap in a cell edits it in a field, whose Next key goes to the next
/// cell; a long press inserts or removes rows and columns.
final class TableBlockView: UIScrollView {
    let model: TableEditorModel
    /// The table drawn, only while it is near the screen: a long note's
    /// 28 tables, each drawn at the screen's scale, held 250 MB on an
    /// iPhone 14 Pro. Emptying a grid's layer did not give it back; a
    /// grid let go does.
    private var grid: TableGridView?

    /// The table as laid out for the page.
    var tableLayout: TableGrid? {
        didSet {
            contentSize = tableLayout?.size ?? .zero
            guard let grid else { return }
            grid.tableLayout = tableLayout
            grid.frame = CGRect(origin: .zero, size: contentSize)
            grid.setNeedsDisplay()
        }
    }

    /// What `tableLayout` was laid out from, set by the editor: a key
    /// typed elsewhere in the note leaves the table as it is drawn.
    var layoutKey: String?

    /// Whether the table is drawn: only near the screen, or while a cell
    /// is edited.
    var isDrawn: Bool {
        get { grid != nil }
        set {
            if newValue, grid == nil {
                let grid = TableGridView(model: model)
                grid.tableLayout = tableLayout
                grid.frame = CGRect(origin: .zero, size: contentSize)
                addSubview(grid)
                self.grid = grid
            } else if !newValue, let grid, !grid.isEditingCell {
                grid.removeFromSuperview()
                self.grid = nil
            }
        }
    }

    init(model: TableEditorModel) {
        self.model = model
        super.init(frame: .zero)
        backgroundColor = .clear
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Whether the table is editing a cell.
    var isEditingCell: Bool { grid?.isEditingCell ?? false }
}

/// The table itself, drawn from its layout.
private final class TableGridView: UIView, UITextFieldDelegate, UIContextMenuInteractionDelegate {
    let model: TableEditorModel
    var tableLayout: TableGrid? {
        didSet {
            placeField()
            spokenCells = nil
        }
    }
    private var field: UITextField?
    private var editing: (row: Int, column: Int)?

    var isEditingCell: Bool { field != nil }

    // MARK: VoiceOver

    /// The table's cells for VoiceOver, made when it first asks, again
    /// once the table changed.
    private var spokenCells: [[TableCellElement]]?

    override var isAccessibilityElement: Bool {
        get { false }
        set {}
    }

    override var accessibilityContainerType: UIAccessibilityContainerType {
        get { .dataTable }
        set {}
    }

    override var accessibilityLabel: String? {
        get { Spoken.table(rows: model.table.rows.count, columns: model.table.columnCount) }
        set {}
    }

    override var accessibilityElements: [Any]? {
        get { Array(cellElements().joined()) }
        set {}
    }

    private func cellElements() -> [[TableCellElement]] {
        if let spokenCells { return spokenCells }
        guard let layout = tableLayout else { return [] }
        let header = layout.cells.first ?? []
        let cells = layout.cells.enumerated().map { row, texts in
            texts.enumerated().map { column, text in
                let cell = TableCellElement(in: self, row: row, column: column) { [weak self] in self?.edit(row: row, column: column) }
                // A cell says its column, as a header cell would.
                let title = row > 0 && column < header.count ? header[column].string : ""
                cell.accessibilityLabel = title.isEmpty ? text.string : "\(title): \(text.string)"
                cell.accessibilityFrameInContainerSpace = layout.cellRect(row: row, column: column)
                if row == 0 { cell.accessibilityTraits = .header }
                return cell
            }
        }
        spokenCells = cells
        return cells
    }

    init(model: TableEditorModel) {
        self.model = model
        super.init(frame: .zero)
        backgroundColor = .clear
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        tableLayout?.draw(in: rect, editing: editing)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let layout = tableLayout else { return }
        switch layout.hit(recognizer.location(in: self)) {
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
            break
        }
    }

    // MARK: Menu

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let layout = tableLayout, case .cell(let row, let column) = layout.hit(location) else { return nil }
        let model = model
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            let actions = model.actions(row: row).map { action in
                UIAction(title: action.title, image: UIImage(systemName: action.symbol),
                         attributes: action.isDestructive ? .destructive : []) { _ in
                    self?.commit()
                    model.perform(action, row: row, column: column)
                }
            }
            let inserts = actions.filter { !$0.attributes.contains(.destructive) }
            let deletes = actions.filter { $0.attributes.contains(.destructive) }
            return UIMenu(children: [UIMenu(options: .displayInline, children: inserts), UIMenu(options: .displayInline, children: deletes)])
        })
    }

    // MARK: Editing

    /// Opens a field over the cell, with its Markdown.
    func edit(row: Int, column: Int) {
        commit()
        guard row <= model.table.rows.count, column < model.table.columnCount else { return }
        let field = UITextField()
        field.text = model.table.cell(row: row, column: column)
        field.font = row == 0 ? MarkdownStyler.boldBodyFont : MarkdownStyler.bodyFont
        field.textColor = MarkdownStyler.textColor
        field.borderStyle = .none
        field.returnKeyType = model.cell(after: (row, column), by: 1) == nil ? .done : .next
        field.autocapitalizationType = .sentences
        field.delegate = self
        self.field = field
        editing = (row, column)
        addSubview(field)
        placeField()
        setNeedsDisplay()
        field.becomeFirstResponder()
    }

    private func placeField() {
        guard let field, let editing, let layout = tableLayout,
              editing.row < layout.rowHeights.count, editing.column < layout.columnWidths.count else { return }
        let cell = layout.cellRect(row: editing.row, column: editing.column)
        field.frame = cell.insetBy(dx: TableGrid.padding.width, dy: 2)
    }

    /// Writes the cell being edited and closes its field.
    func commit() {
        guard let field, let editing else { return }
        let value = field.text ?? ""
        field.delegate = nil
        self.field = nil
        self.editing = nil
        field.removeFromSuperview()
        setNeedsDisplay()
        model.change { $0.setCell(row: editing.row, column: editing.column, to: value) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        commit()
    }

    /// Next writes the cell and goes on to the next one in the same field,
    /// so the keyboard stays up; on the last cell, it closes.
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard let field, let editing, let next = model.cell(after: editing, by: 1) else {
            commit()
            return false
        }
        let value = field.text ?? ""
        self.editing = next
        field.text = model.table.cell(row: next.row, column: next.column)
        field.font = next.row == 0 ? MarkdownStyler.boldBodyFont : MarkdownStyler.bodyFont
        field.returnKeyType = model.cell(after: next, by: 1) == nil ? .done : .next
        field.reloadInputViews()
        model.change { $0.setCell(row: editing.row, column: editing.column, to: value) }
        placeField()
        setNeedsDisplay()
        return false
    }
}

extension TableGridView: UIAccessibilityContainerDataTable {
    func accessibilityDataTableCellElement(forRow row: Int, column: Int) -> (any UIAccessibilityContainerDataTableCell)? {
        let cells = cellElements()
        guard row < cells.count, column < cells[row].count else { return nil }
        return cells[row][column]
    }

    func accessibilityRowCount() -> Int { tableLayout?.rowHeights.count ?? 0 }
    func accessibilityColumnCount() -> Int { tableLayout?.columnWidths.count ?? 0 }
}

/// A cell of a table for VoiceOver: activating it edits it.
private final class TableCellElement: UIAccessibilityElement, UIAccessibilityContainerDataTableCell {
    private let row: Int
    private let column: Int
    private let edit: @MainActor () -> Void

    init(in container: UIView, row: Int, column: Int, edit: @escaping @MainActor () -> Void) {
        self.row = row
        self.column = column
        self.edit = edit
        super.init(accessibilityContainer: container)
    }

    func accessibilityRowRange() -> NSRange { NSRange(location: row, length: 1) }
    func accessibilityColumnRange() -> NSRange { NSRange(location: column, length: 1) }

    override func accessibilityActivate() -> Bool {
        MainActor.assumeIsolated { edit() }
        return true
    }
}
