import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import VaultKit

/// One table of a note, as its view shows it: its cells, and the Markdown
/// it writes back. The text view keeps one per table, in order, so the
/// cell being edited keeps its place while the note is restyled. A cell is
/// edited in place, as in Notion or Apple Notes, with no Markdown to see
/// around it; "+" after the last column and under the last row adds one.
@MainActor
final class TableEditorModel {
    private(set) var table: MarkdownTableText
    /// The `> ` each of its lines starts with in a quote or a callout.
    private(set) var quote: String
    /// Writes the table's Markdown in place of the old one.
    var write: (String) -> Void = { _ in }

    init(table: MarkdownTableText, quote: String) {
        self.table = table
        self.quote = quote
    }

    /// Read from a table's Markdown as the note has it.
    convenience init?(markdown: String) {
        guard let read = MarkdownTable.read(markdown) else { return nil }
        self.init(table: read.table, quote: read.quote)
    }

    /// Takes the table read from the note again.
    func update(from markdown: String) {
        guard let read = MarkdownTable.read(markdown) else { return }
        table = read.table
        quote = read.quote
    }

    func change(_ edit: (inout MarkdownTableText) -> Void) {
        var table = self.table
        edit(&table)
        guard table != self.table else { return }
        self.table = table
        write(MarkdownTable.markdown(of: table, quote: quote))
    }

    /// The next cell, or the one before, row after row; nil past the ends.
    func cell(after cell: (row: Int, column: Int), by step: Int) -> (row: Int, column: Int)? {
        let columns = table.columnCount
        let index = cell.row * columns + cell.column + step
        guard index >= 0, index < (table.rows.count + 1) * columns else { return nil }
        return (index / columns, index % columns)
    }

    // MARK: Menu

    enum Action: CaseIterable {
        case rowAbove, rowBelow, columnLeft, columnRight, deleteRow, deleteColumn

        var title: String {
            switch self {
            case .rowAbove: String(localized: "Insert Row Above")
            case .rowBelow: String(localized: "Insert Row Below")
            case .columnLeft: String(localized: "Insert Column Left")
            case .columnRight: String(localized: "Insert Column Right")
            case .deleteRow: String(localized: "Delete Row")
            case .deleteColumn: String(localized: "Delete Column")
            }
        }

        var symbol: String {
            switch self {
            case .rowAbove: "arrow.up"
            case .rowBelow: "arrow.down"
            case .columnLeft: "arrow.left"
            case .columnRight: "arrow.right"
            case .deleteRow, .deleteColumn: "trash"
            }
        }

        var isDestructive: Bool { self == .deleteRow || self == .deleteColumn }
    }

    /// What a cell's menu offers: the header row stays, and so does the
    /// last column.
    func actions(row: Int) -> [Action] {
        Action.allCases.filter { action in
            switch action {
            case .rowAbove, .deleteRow: row > 0
            case .deleteColumn: table.columnCount > 1
            default: true
            }
        }
    }

    func perform(_ action: Action, row: Int, column: Int) {
        change { table in
            switch action {
            case .rowAbove: table.insertRow(at: row - 1)
            case .rowBelow: table.insertRow(at: row)
            case .columnLeft: table.insertColumn(at: column)
            case .columnRight: table.insertColumn(at: column + 1)
            case .deleteRow: table.removeRow(at: row - 1)
            case .deleteColumn: table.removeColumn(at: column)
            }
        }
    }

    // MARK: In the text

    /// The tables of a note, in order: each one's Markdown, without the
    /// line break after it.
    static func blocks(in storage: NSTextStorage) -> [NSRange] {
        var blocks: [NSRange] = []
        storage.enumerateAttribute(.markdownTable, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value is MarkdownTable { blocks.append(range) }
        }
        return blocks
    }

    /// Where a caret that landed in a table's hidden Markdown goes: out of
    /// it, past the table when it moved down, before it when it moved up.
    /// Nil when it is not in a table, or when it selects a range.
    static func caretOutsideTables(_ selection: NSRange, previous: Int, in storage: NSTextStorage) -> NSRange? {
        guard selection.length == 0 else { return nil }
        let length = storage.length
        // Only the table at the caret, on either side of it: the note is
        // not walked for every move of the caret.
        for location in [selection.location, selection.location - 1] where location >= 0 && location < length {
            var range = NSRange(location: 0, length: 0)
            guard storage.attribute(.markdownTable, at: location, longestEffectiveRange: &range,
                                    in: NSRange(location: 0, length: length)) is MarkdownTable,
                  selection.location >= range.location && selection.location <= NSMaxRange(range) else { continue }
            if selection.location >= previous || range.location == 0 {
                return NSRange(location: min(length, NSMaxRange(range) + 1), length: 0)
            }
            return NSRange(location: max(0, range.location - 1), length: 0)
        }
        return nil
    }
}
