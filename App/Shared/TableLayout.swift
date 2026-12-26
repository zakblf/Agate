#if os(macOS)
import AppKit
#else
import UIKit
#endif
import VaultKit

/// A note's table as the page draws it: each column as wide as its cells
/// need, narrowed to fit the page, each row as tall as its tallest cell,
/// whose text wraps. Drawn in one go, the same way on the Mac and the
/// iPhone: a table of a thousand cells is one view, not a thousand fields.
@MainActor
struct TableGrid {
    static let padding = CGSize(width: 10, height: 7)
    static let minColumnWidth: CGFloat = 72
    static let maxColumnWidth: CGFloat = 360
    /// The "+" after the last column and under the last row.
    #if os(iOS)
    static let addSize: CGFloat = 44
    #else
    static let addSize: CGFloat = 28
    #endif
    /// Room above the table, as above a paragraph.
    static let spaceAbove: CGFloat = 6
    /// A row of one line.
    static var lineHeight: CGFloat { MarkdownStyler.bodyLineHeight + 2 * padding.height }

    let table: MarkdownTableText
    /// Each row's cells, the header first, as they show.
    let cells: [[NSAttributedString]]
    let columnWidths: [CGFloat]
    let rowHeights: [CGFloat]
    /// The height of each cell's text, to set it in the middle of its row.
    private let textHeights: [[CGFloat]]

    var gridWidth: CGFloat { columnWidths.reduce(0, +) }
    var gridHeight: CGFloat { rowHeights.reduce(0, +) }
    /// The grid, with its "+" to the right and under it.
    var size: CGSize { CGSize(width: gridWidth + Self.addSize, height: gridHeight + Self.addSize) }

    /// Lays `table` out in `width`, the room the page gives it.
    init(table: MarkdownTableText, width: CGFloat) {
        self.table = table
        let columns = table.columnCount
        let cells = (0...table.rows.count).map { row in
            (0..<columns).map { column in Self.text(of: table, row: row, column: column) }
        }
        let unbounded = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // Each cell on its own lines, unwrapped: its width, and its height
        // when its column is wide enough.
        let natural = cells.map { row in
            row.map { $0.length == 0 ? CGSize.zero : $0.boundingRect(with: unbounded, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).size }
        }
        let inset = 2 * Self.padding.width
        let wanted = (0..<columns).map { column in
            let widest = natural.map { ceil($0[column].width) }.max() ?? 0
            return min(max(widest + inset + 2, Self.minColumnWidth), Self.maxColumnWidth)
        }
        // No column narrower than its longest word, so a word never breaks
        // in the middle: a table still too wide scrolls sideways.
        let floors = (0..<columns).map { column in
            let word = cells.map { Self.longestWordWidth(in: $0[column]) }.max() ?? 0
            return min(max(ceil(word) + inset + 2, Self.minColumnWidth), wanted[column])
        }
        let widths = Self.fit(wanted, in: width - Self.addSize, floors: floors)
        var heights: [[CGFloat]] = []
        var rowHeights: [CGFloat] = []
        for (row, texts) in cells.enumerated() {
            let textHeights = texts.enumerated().map { column, text -> CGFloat in
                let size = natural[row][column]
                guard size.width > widths[column] - inset else { return ceil(size.height) }
                let room = CGSize(width: widths[column] - inset, height: .greatestFiniteMagnitude)
                return ceil(text.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
            }
            heights.append(textHeights)
            rowHeights.append(max(Self.lineHeight, (textHeights.max() ?? 0) + 2 * Self.padding.height))
        }
        self.cells = cells
        columnWidths = widths
        self.rowHeights = rowHeights
        textHeights = heights
    }

    /// Narrows the columns to fit `room`, the widest the most, none under
    /// its floor, the narrowest a column gets: a table still too wide
    /// scrolls sideways.
    static func fit(_ wanted: [CGFloat], in room: CGFloat, floors: [CGFloat]? = nil) -> [CGFloat] {
        let total = wanted.reduce(0, +)
        let spare = wanted.indices.map { max(0, wanted[$0] - (floors?[$0] ?? minColumnWidth)) }
        let shrinkable = spare.reduce(0, +)
        guard total > room, shrinkable > 0 else { return wanted }
        let share = min(1, (total - room) / shrinkable)
        return zip(wanted, spare).map { ($0 - $1 * share).rounded(.down) }
    }

    /// The width of a cell's longest run of characters between spaces,
    /// "dns.mullvad.net" whole, with its own font.
    private static func longestWordWidth(in text: NSAttributedString) -> CGFloat {
        let string = text.string as NSString
        var longest = NSRange(location: 0, length: 0)
        var start = 0
        for index in 0...string.length {
            let isSpace = index == string.length
                || UnicodeScalar(string.character(at: index)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
            guard isSpace else { continue }
            if index - start > longest.length { longest = NSRange(location: start, length: index - start) }
            start = index + 1
        }
        return longest.length == 0 ? 0 : text.attributedSubstring(from: longest).size().width
    }

    private static func text(of table: MarkdownTableText, row: Int, column: Int) -> NSAttributedString {
        let font = row == 0 ? MarkdownStyler.boldBodyFont : MarkdownStyler.bodyFont
        let text = NSMutableAttributedString(attributedString: TableCellText.attributed(table.cell(row: row, column: column), font: font))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.alignment = switch column < table.alignments.count ? table.alignments[column] : MarkdownTableText.Alignment.none {
        case .center: .center
        case .right: .right
        case .left: .left
        case .none: .natural
        }
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        return text
    }

    // MARK: Places

    func cellRect(row: Int, column: Int) -> CGRect {
        CGRect(x: columnWidths.prefix(column).reduce(0, +), y: rowHeights.prefix(row).reduce(0, +),
               width: columnWidths[column], height: rowHeights[row])
    }

    /// Where a cell's text is drawn: within its padding, its lines in the
    /// middle of the row.
    func textRect(row: Int, column: Int) -> CGRect {
        let cell = cellRect(row: row, column: column)
        let height = textHeights[row][column]
        let top = max(Self.padding.height, ((cell.height - height) / 2).rounded())
        return CGRect(x: cell.minX + Self.padding.width, y: cell.minY + top,
                      width: cell.width - 2 * Self.padding.width, height: max(height, cell.height - 2 * Self.padding.height))
    }

    var addColumnRect: CGRect { CGRect(x: gridWidth, y: 0, width: Self.addSize, height: rowHeights.first ?? Self.lineHeight) }
    var addRowRect: CGRect { CGRect(x: 0, y: gridHeight, width: Self.addSize, height: Self.addSize) }

    enum Hit: Equatable {
        case cell(row: Int, column: Int)
        case addRow
        case addColumn
    }

    /// What is at `point`, in the table's own coordinates, top down.
    func hit(_ point: CGPoint) -> Hit? {
        if addColumnRect.contains(point) { return .addColumn }
        if addRowRect.contains(point) { return .addRow }
        guard point.x >= 0, point.y >= 0, point.x < gridWidth, point.y < gridHeight else { return nil }
        var column = 0, x = columnWidths[0]
        while column < columnWidths.count - 1, x <= point.x {
            column += 1
            x += columnWidths[column]
        }
        var row = 0, y = rowHeights[0]
        while row < rowHeights.count - 1, y <= point.y {
            row += 1
            y += rowHeights[row]
        }
        return .cell(row: row, column: column)
    }

    // MARK: Drawing

    /// Draws the table with its top left at the origin, in a context whose
    /// y goes down, only what meets `dirty`. The cell being edited shows
    /// its field instead of its text, and an accent ring.
    func draw(in dirty: CGRect, editing: (row: Int, column: Int)? = nil) {
        let grid = CGRect(x: 0, y: 0, width: gridWidth, height: gridHeight)
        let shape = MarkdownDecorator.roundedPath(grid.insetBy(dx: 0.5, dy: 0.5), radius: Theme.cardRadius)
        MarkdownDecorator.withSavedState {
            shape.addClip()
            MarkdownStyler.codeBackground.setFill()
            PlatformBezierPath(rect: CGRect(x: 0, y: 0, width: gridWidth, height: rowHeights[0])).fill()
            MarkdownStyler.separatorColor.setFill()
            let line = MarkdownStyler.lineWidth
            var y: CGFloat = 0
            for height in rowHeights.dropLast() {
                y += height
                PlatformBezierPath(rect: CGRect(x: 0, y: y - line / 2, width: gridWidth, height: line)).fill()
            }
            var x: CGFloat = 0
            for width in columnWidths.dropLast() {
                x += width
                PlatformBezierPath(rect: CGRect(x: x - line / 2, y: 0, width: line, height: gridHeight)).fill()
            }
        }
        MarkdownStyler.separatorColor.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        for (row, texts) in cells.enumerated() {
            for (column, text) in texts.enumerated() where text.length > 0 {
                if let editing, editing.row == row, editing.column == column { continue }
                let rect = textRect(row: row, column: column)
                guard rect.intersects(dirty) else { continue }
                text.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            }
        }
        if let editing, editing.row < rowHeights.count, editing.column < columnWidths.count {
            let ring = MarkdownDecorator.roundedPath(cellRect(row: editing.row, column: editing.column).insetBy(dx: 1, dy: 1), radius: 3)
            MarkdownStyler.accentColor.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
        let plus = NSAttributedString(string: "+", attributes: [
            .font: PlatformFont.systemFont(ofSize: MarkdownStyler.bodyFont.pointSize, weight: .medium),
            .foregroundColor: MarkdownStyler.secondaryColor,
        ])
        let size = plus.size()
        for rect in [addColumnRect, addRowRect] where rect.intersects(dirty) {
            plus.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
    }
}

/// The tables of a text, laid out for the width of its page, kept by their
/// Markdown: the styler asks each one's height to make room for it, then
/// its view draws the same layout.
@MainActor
final class TableGrids {
    /// The page's width, without its margins. A new one lays every table
    /// out again.
    var width: CGFloat = 0 {
        didSet { if width != oldValue { removeAll() } }
    }
    private var layouts: [String: TableGrid] = [:]
    /// Counts the times every table was laid out again: a table's view
    /// draws again when it changes.
    private(set) var generation = 0

    /// How far a table in a quote or a callout starts from the page's
    /// edge: beside its bar, as the quote's text.
    static var quoteIndent: CGFloat {
        max(12, ("> " as NSString).size(withAttributes: [.font: MarkdownStyler.bodyFont]).width.rounded(.up) + 2)
    }

    /// The layout of the table `markdown` writes, as the note has it.
    func layout(for markdown: String) -> TableGrid? {
        if let layout = layouts[markdown] { return layout }
        guard width > 0, let read = MarkdownTable.read(markdown) else { return nil }
        let layout = TableGrid(table: read.table, width: read.quote.isEmpty ? width : width - Self.quoteIndent)
        layouts[markdown] = layout
        return layout
    }

    /// Forgets every layout, as the text's size changed: each table is
    /// laid out again as it is asked for.
    func removeAll() {
        layouts.removeAll()
        generation += 1
    }

    /// Forgets the tables the text no longer has.
    func keep(only markdowns: Set<String>) {
        layouts = layouts.filter { markdowns.contains($0.key) }
    }
}

/// A cell's Markdown as the page shows it: bold, italic, code,
/// strikethrough, highlight, links and math styled and their marks gone,
/// `\*` a plain star, `<br>` a line break. Only what a cell holds: one
/// paragraph, no blocks.
@MainActor
enum TableCellText {
    private static let lineBreak = try! NSRegularExpression(pattern: "<br\\s*/?>", options: [.caseInsensitive])
    private static let code = try! NSRegularExpression(pattern: "(`+)(.+?)\\1")
    private static let escape = try! NSRegularExpression(pattern: "(\\\\)([!-/:-@\\[-`{-~])")
    private static let math = try! NSRegularExpression(pattern: "(\\$)(?=\\S)([^$\\n]+?)(?<=\\S)\\$")
    private static let wikiLink = try! NSRegularExpression(pattern: "(!?\\[\\[)([^\\]\\n]+)(\\]\\])")
    private static let mdLink = try! NSRegularExpression(pattern: "(!?\\[)([^\\]\\n]*)(\\]\\([^)\\n]*\\))")
    private static let boldItalic = try! NSRegularExpression(pattern: "(\\*\\*\\*|___)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let bold = try! NSRegularExpression(pattern: "(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italic = try! NSRegularExpression(pattern: "(?<![*_\\w])([*_])(?=\\S)(.+?)(?<=\\S)\\1(?![*_\\w])")
    private static let strike = try! NSRegularExpression(pattern: "(~~)(?=\\S)(.+?)(?<=\\S)~~")
    private static let highlight = try! NSRegularExpression(pattern: "(==)(?=\\S)(.+?)(?<=\\S)==")
    private static let tag = try! NSRegularExpression(
        pattern: "<(sup|sub|u|mark|b|i|strong|em|s|del)>(.*?)</\\1>", options: [.caseInsensitive])
    /// A cell with none of these is plain text.
    private static let marks = CharacterSet(charactersIn: "*_~=$[`<\\")

    static func attributed(_ markdown: String, font: PlatformFont) -> NSAttributedString {
        let source = markdown.contains("<")
            ? lineBreak.stringByReplacingMatches(in: markdown, range: NSRange(location: 0, length: (markdown as NSString).length), withTemplate: "\n")
            : markdown
        let text = NSMutableAttributedString(string: source, attributes: [.font: font, .foregroundColor: MarkdownStyler.textColor])
        guard source.rangeOfCharacter(from: marks) != nil else { return text }
        let full = NSRange(location: 0, length: text.length)
        // The marks to remove, and what no later style may take as a mark:
        // code, escaped characters, marks already read.
        var hidden = IndexSet()
        var taken = IndexSet()
        func isFree(_ range: NSRange) -> Bool {
            range.location != NSNotFound && !taken.intersects(integersIn: range.location..<NSMaxRange(range))
        }
        func hide(_ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            hidden.insert(integersIn: range.location..<NSMaxRange(range))
            taken.insert(integersIn: range.location..<NSMaxRange(range))
        }
        func take(_ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            taken.insert(integersIn: range.location..<NSMaxRange(range))
        }
        func addFont(_ range: NSRange, bold: Bool = false, italic: Bool = false, scale: CGFloat? = nil) {
            text.enumerateAttribute(.font, in: range) { value, subrange, _ in
                let current = (value as? PlatformFont) ?? font
                text.addAttribute(.font, value: MarkdownStyler.adding(
                    bold: bold, italic: italic, to: current, size: scale.map { current.pointSize * $0 }), range: subrange)
            }
        }
        /// The mark that closes `match`, as long as the one that opens it.
        func closing(_ match: NSTextCheckingResult, _ open: NSRange) -> NSRange {
            NSRange(location: NSMaxRange(match.range) - open.length, length: open.length)
        }
        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult, NSRange, NSRange) -> Void) {
            for match in regex.matches(in: source, range: full) {
                let open = match.range(at: 1)
                let close = closing(match, open)
                guard isFree(open), isFree(close) else { continue }
                body(match, open, close)
            }
        }

        each(code) { match, open, close in
            hide(open)
            hide(close)
            take(match.range(at: 2))
            text.addAttributes([.font: MarkdownStyler.monoFont, .backgroundColor: MarkdownStyler.codeBackground], range: match.range(at: 2))
        }
        for match in escape.matches(in: source, range: full) where isFree(match.range) {
            hide(match.range(at: 1))
            take(match.range(at: 2))
        }
        // Math set as math, in place of its LaTeX.
        var formulas: [(NSRange, NSAttributedString)] = []
        each(math) { match, open, close in
            hide(open)
            hide(close)
            take(match.range(at: 2))
            formulas.append((match.range(at: 2), MathText.render((source as NSString).substring(with: match.range(at: 2)), size: font.pointSize)))
        }
        for match in wikiLink.matches(in: source, range: full) where isFree(match.range(at: 1)) {
            hide(match.range(at: 1))
            hide(match.range(at: 3))
            var label = match.range(at: 2)
            let bar = (source as NSString).range(of: "|", range: label)
            if bar.location != NSNotFound {
                hide(NSRange(location: label.location, length: NSMaxRange(bar) - label.location))
                label = NSRange(location: NSMaxRange(bar), length: NSMaxRange(label) - NSMaxRange(bar))
            }
            MarkdownStyler.styleLink(range: label, in: text)
        }
        for match in mdLink.matches(in: source, range: full) where isFree(match.range(at: 1)) && isFree(match.range(at: 3)) {
            hide(match.range(at: 1))
            hide(match.range(at: 3))
            MarkdownStyler.styleLink(range: match.range(at: 2), in: text)
        }
        for (regex, isBold, isItalic) in [(boldItalic, true, true), (bold, true, false), (italic, false, true)] {
            each(regex) { match, open, close in
                hide(open)
                hide(close)
                addFont(match.range(at: 2), bold: isBold, italic: isItalic)
            }
        }
        each(strike) { match, open, close in
            hide(open)
            hide(close)
            text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: match.range(at: 2))
        }
        each(highlight) { match, open, close in
            hide(open)
            hide(close)
            text.addAttribute(.backgroundColor, value: MarkdownStyler.highlightColor, range: match.range(at: 2))
        }
        if source.contains("<") {
            for match in tag.matches(in: source, range: full) {
                let name = (source as NSString).substring(with: match.range(at: 1)).lowercased()
                let open = NSRange(location: match.range.location, length: match.range(at: 1).length + 2)
                let close = NSRange(location: NSMaxRange(match.range) - match.range(at: 1).length - 3, length: match.range(at: 1).length + 3)
                guard isFree(open), isFree(close) else { continue }
                hide(open)
                hide(close)
                let inner = match.range(at: 2)
                switch name {
                case "sup", "sub":
                    addFont(inner, scale: 0.75)
                    text.addAttribute(.baselineOffset, value: font.pointSize * (name == "sup" ? 0.35 : -0.2), range: inner)
                case "u": text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: inner)
                case "mark": text.addAttribute(.backgroundColor, value: MarkdownStyler.highlightColor, range: inner)
                case "b", "strong": addFont(inner, bold: true)
                case "i", "em": addFont(inner, italic: true)
                default: text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: inner)
                }
            }
        }
        // From the end, so each range is still where it was found.
        let edits = hidden.rangeView.map { (NSRange($0), NSAttributedString()) } + formulas
        for (range, replacement) in edits.sorted(by: { $0.0.location > $1.0.location }) {
            text.replaceCharacters(in: range, with: replacement)
        }
        return text
    }
}
