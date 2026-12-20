import Foundation

/// A Markdown table as cells to edit: read from its lines, changed a cell,
/// a row or a column at a time, and written back as Markdown. The cells
/// keep their Markdown (`**bold**`, `[[link]]`); only `|` is escaped.
public struct MarkdownTableText: Equatable, Sendable {
    public enum Alignment: Equatable, Sendable { case none, left, center, right }

    /// The header's cells, then each row's, all as wide as the header.
    public var header: [String]
    public var rows: [[String]]
    public var alignments: [Alignment]

    public var columnCount: Int { header.count }

    public init(header: [String], rows: [[String]], alignments: [Alignment]? = nil) {
        let count = max(1, max(header.count, rows.map(\.count).max() ?? 0))
        self.header = Self.padded(header, to: count)
        self.rows = rows.map { Self.padded($0, to: count) }
        self.alignments = Self.padded(alignments ?? [], to: count, with: .none)
    }

    /// Reads a table's lines: a header, the line of dashes, then rows.
    /// Nil when the second line is not a line of dashes.
    public init?(markdown: String) {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2, Self.isSeparator(lines[1]) else { return nil }
        let alignments = Self.cells(of: lines[1]).map { cell -> Alignment in
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): .center
            case (true, false): .left
            case (false, true): .right
            case (false, false): .none
            }
        }
        self.init(header: Self.cells(of: lines[0]), rows: lines.dropFirst(2).map { Self.cells(of: $0) }, alignments: alignments)
    }

    /// The table as Markdown, without a line break at the end.
    public var markdown: String {
        let separator = alignments.map { alignment -> String in
            switch alignment {
            case .none: "---"
            case .left: ":---"
            case .center: ":---:"
            case .right: "---:"
            }
        }
        return ([Self.line(header), Self.line(separator)] + rows.map(Self.line)).joined(separator: "\n")
    }

    // MARK: Editing

    /// Sets a cell: row 0 is the header, row 1 the first row under it.
    public mutating func setCell(row: Int, column: Int, to text: String) {
        guard column >= 0, column < columnCount else { return }
        let clean = text.replacingOccurrences(of: "\n", with: " ")
        if row == 0 {
            header[column] = clean
        } else if row - 1 < rows.count, row >= 1 {
            rows[row - 1][column] = clean
        }
    }

    public func cell(row: Int, column: Int) -> String {
        guard column >= 0, column < columnCount else { return "" }
        if row == 0 { return header[column] }
        guard row >= 1, row - 1 < rows.count else { return "" }
        return rows[row - 1][column]
    }

    /// Puts an empty row at `index` among the rows under the header.
    public mutating func insertRow(at index: Int) {
        rows.insert(Array(repeating: "", count: columnCount), at: min(max(0, index), rows.count))
    }

    /// Removes a row under the header; the header stays.
    public mutating func removeRow(at index: Int) {
        guard index >= 0, index < rows.count else { return }
        rows.remove(at: index)
    }

    /// Puts an empty column at `index`.
    public mutating func insertColumn(at index: Int) {
        let at = min(max(0, index), columnCount)
        header.insert("", at: at)
        alignments.insert(.none, at: at)
        for row in rows.indices { rows[row].insert("", at: at) }
    }

    /// Removes a column, unless it is the last one left.
    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, index >= 0, index < columnCount else { return }
        header.remove(at: index)
        alignments.remove(at: index)
        for row in rows.indices { rows[row].remove(at: index) }
    }

    // MARK: Lines

    /// A line's cells, without the outer pipes; `\|` is a `|` in its cell.
    public static func cells(of line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|"), !text.hasSuffix("\\|") { text.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in text {
            if escaped {
                current.append(character == "|" ? "|" : "\\\(character)")
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// The line of dashes under a table's header, `| --- | :-: |`, or
    /// `|-|-|` as Obsidian takes it too: one dash is enough.
    public static func isSeparator(_ line: String) -> Bool {
        guard line.contains("-") else { return false }
        let cells = cells(of: line)
        return !cells.isEmpty && cells.allSatisfy { cell in
            cell.allSatisfy { $0 == "-" || $0 == ":" } && cell.contains("-")
        }
    }

    private static func line(_ cells: [String]) -> String {
        "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
    }

    private static func padded<T>(_ values: [T], to count: Int, with filler: T) -> [T] {
        values.count >= count ? Array(values.prefix(count)) : values + Array(repeating: filler, count: count - values.count)
    }

    private static func padded(_ values: [String], to count: Int) -> [String] {
        padded(values, to: count, with: "")
    }
}
