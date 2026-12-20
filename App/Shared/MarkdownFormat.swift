#if os(macOS)
import AppKit
typealias MarkdownTextHost = NSTextView
#else
import UIKit
typealias MarkdownTextHost = UITextView
#endif

/// The formatting the "/" menu, the selection's toolbar and the keyboard
/// shortcuts apply. Each one only types or removes Markdown: what is saved
/// stays exactly what a person could have typed, and Undo takes it back.
@MainActor
enum MarkdownFormat {
    /// Styles set around a part of a line.
    enum Inline: CaseIterable {
        case bold, italic, strikethrough, code, highlight

        var marker: String {
            switch self {
            case .bold: "**"
            case .italic: "*"
            case .strikethrough: "~~"
            case .code: "`"
            case .highlight: "=="
            }
        }

        var title: String {
            switch self {
            case .bold: String(localized: "Bold")
            case .italic: String(localized: "Italic")
            case .strikethrough: String(localized: "Strikethrough")
            case .code: String(localized: "Code")
            case .highlight: String(localized: "Highlight")
            }
        }

        var symbol: String {
            switch self {
            case .bold: "bold"
            case .italic: "italic"
            case .strikethrough: "strikethrough"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .highlight: "highlighter"
            }
        }
    }

    /// What a whole line is: its Markdown prefix.
    enum Block: CaseIterable {
        case text, heading1, heading2, heading3, bullet, numbered, task, quote

        var title: String {
            switch self {
            case .text: String(localized: "Text")
            case .heading1: String(localized: "Heading 1")
            case .heading2: String(localized: "Heading 2")
            case .heading3: String(localized: "Heading 3")
            case .bullet: String(localized: "Bulleted List")
            case .numbered: String(localized: "Numbered List")
            case .task: String(localized: "To-do List")
            case .quote: String(localized: "Quote")
            }
        }

        var symbol: String {
            switch self {
            case .text: "textformat"
            case .heading1: "textformat.size.larger"
            case .heading2: "textformat.size"
            case .heading3: "textformat.size.smaller"
            case .bullet: "list.bullet"
            case .numbered: "list.number"
            case .task: "checklist"
            case .quote: "text.quote"
            }
        }

        func prefix(number: Int) -> String {
            switch self {
            case .text: ""
            case .heading1: "# "
            case .heading2: "## "
            case .heading3: "### "
            case .bullet: "- "
            case .numbered: "\(number). "
            case .task: "- [ ] "
            case .quote: "> "
            }
        }
    }

    // MARK: Inline

    /// Sets or removes a style around the selection, on each line it
    /// covers. With nothing selected, the markers are typed with the caret
    /// between them.
    static func toggle(_ style: Inline, in textView: MarkdownTextHost) {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        if selection.length == 0 {
            if let word = surrounding(style, at: selection, in: text) {
                replace([(word.open, ""), (word.close, "")], in: textView,
                        select: NSRange(location: selection.location - word.open.length, length: 0))
                return
            }
            let pair = style.marker + style.marker
            replace([(selection, pair)], in: textView,
                    select: NSRange(location: selection.location + (style.marker as NSString).length, length: 0))
            return
        }
        let parts = lineParts(of: selection, in: text)
        // Only blank lines or spaces selected: nothing to style.
        guard let first = parts.first, let last = parts.last else { return }
        let isSet = parts.allSatisfy { surrounding(style, at: $0, in: text) != nil }
        var edits: [(NSRange, String)] = []
        for part in parts {
            if isSet, let found = surrounding(style, at: part, in: text) {
                edits += [(found.open, ""), (found.close, "")]
            } else if !isSet, surrounding(style, at: part, in: text) == nil {
                edits += [(NSRange(location: part.location, length: 0), style.marker),
                          (NSRange(location: NSMaxRange(part), length: 0), style.marker)]
            }
        }
        // The same text stays selected, without its markers.
        let shift = (style.marker as NSString).length
        let start = first.location + (isSet ? -shift : shift)
        let end = NSMaxRange(last) + (isSet ? -shift : shift) * (2 * parts.count - 1)
        replace(edits, in: textView, select: NSRange(location: start, length: max(0, end - start)))
    }

    /// Whether every part of the selection has the style.
    static func isSet(_ style: Inline, in textView: MarkdownTextHost) -> Bool {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let parts = selection.length == 0 ? [selection] : lineParts(of: selection, in: text)
        return !parts.isEmpty && parts.allSatisfy { surrounding(style, at: $0, in: text) != nil }
    }

    /// The markers just around `range`, or around the text styled that
    /// holds an empty range.
    private static func surrounding(_ style: Inline, at range: NSRange, in text: NSString) -> (open: NSRange, close: NSRange)? {
        let marker = style.marker as NSString
        let length = marker.length
        if range.length > 0 {
            // Markers selected with the text.
            let inner = text.substring(with: range)
            if inner.count > 2 * length, inner.hasPrefix(style.marker), inner.hasSuffix(style.marker),
               counts(style, before: range.location + length, after: NSMaxRange(range) - length, in: text) {
                return (NSRange(location: range.location, length: length),
                        NSRange(location: NSMaxRange(range) - length, length: length))
            }
        }
        if range.length == 0 {
            // The caret inside styled text: the nearest markers on its line.
            let line = text.lineRange(for: range)
            let before = text.substring(with: NSRange(location: line.location, length: range.location - line.location)) as NSString
            let after = text.substring(with: NSRange(location: range.location, length: NSMaxRange(line) - range.location)) as NSString
            let open = before.range(of: style.marker, options: .backwards)
            let close = after.range(of: style.marker)
            guard open.location != NSNotFound, close.location != NSNotFound else { return nil }
            let openRange = NSRange(location: line.location + open.location, length: length)
            let closeRange = NSRange(location: range.location + close.location, length: length)
            guard counts(style, before: NSMaxRange(openRange), after: closeRange.location, in: text) else { return nil }
            return (openRange, closeRange)
        }
        guard range.location >= length, NSMaxRange(range) + length <= text.length,
              text.substring(with: NSRange(location: range.location - length, length: length)) == style.marker,
              text.substring(with: NSRange(location: NSMaxRange(range), length: length)) == style.marker,
              counts(style, before: range.location, after: NSMaxRange(range), in: text)
        else { return nil }
        return (NSRange(location: range.location - length, length: length),
                NSRange(location: NSMaxRange(range), length: length))
    }

    /// Tells `*italic*` from `**bold**`: the run of asterisks around the
    /// text, 1 or 3 for italic, 2 or 3 for bold.
    private static func counts(_ style: Inline, before start: Int, after end: Int, in text: NSString) -> Bool {
        guard style == .bold || style == .italic else { return true }
        func run(from index: Int, step: Int) -> Int {
            var count = 0, i = index
            while i >= 0, i < text.length, text.character(at: i) == 42 /* * */ {
                count += 1
                i += step
            }
            return count
        }
        let left = run(from: start - 1, step: -1), right = run(from: end, step: 1)
        let count = min(left, right)
        return style == .bold ? count >= 2 : count == 1 || count == 3
    }

    /// The selection cut at line ends, without the blanks at either end of
    /// each part, so markers sit against the words.
    private static func lineParts(of range: NSRange, in text: NSString) -> [NSRange] {
        var parts: [NSRange] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            var contentsEnd = 0
            text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            var start = location, end = min(contentsEnd, NSMaxRange(range))
            let blanks = CharacterSet.whitespaces
            // Half of an emoji (a surrogate) has no scalar of its own: it
            // is text, not a blank.
            while start < end, blanks.contains(UnicodeScalar(text.character(at: start)) ?? "x") { start += 1 }
            while end > start, blanks.contains(UnicodeScalar(text.character(at: end - 1)) ?? "x") { end -= 1 }
            if end > start { parts.append(NSRange(location: start, length: end - start)) }
            location = NSMaxRange(line)
        }
        return parts
    }

    // MARK: Links

    /// Makes the selection a link to a note, `[[…]]`, or an empty Markdown
    /// link to fill in, `[…](…)`.
    static func link(toNote: Bool, in textView: MarkdownTextHost) {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let selected = text.substring(with: selection)
        if toNote {
            replace([(selection, "[[\(selected)]]")], in: textView,
                    select: NSRange(location: selection.location + 2, length: selection.length))
        } else if selected.hasPrefix("http://") || selected.hasPrefix("https://") {
            replace([(selection, "[](\(selected))")], in: textView, select: NSRange(location: selection.location + 1, length: 0))
        } else {
            let inserted = "[\(selected)]()"
            replace([(selection, inserted)], in: textView,
                    select: NSRange(location: selection.location + (inserted as NSString).length - 1, length: 0))
        }
    }

    // MARK: Blocks

    private static let blockPrefix = try! NSRegularExpression(
        pattern: "^([ \\t]*)(#{1,6}\\s+|>\\s?|[-*+]\\s\\[[ xX]\\]\\s|[-*+]\\s|\\d+[.)]\\s)?")

    /// The kind of the caret's line.
    static func block(at location: Int, in text: NSString) -> Block {
        let line = text.substring(with: text.lineRange(for: NSRange(location: min(location, text.length), length: 0)))
        let match = blockPrefix.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
        guard let match, match.range(at: 2).location != NSNotFound else { return .text }
        let prefix = (line as NSString).substring(with: match.range(at: 2))
        if prefix.hasPrefix("#") {
            let level = prefix.prefix { $0 == "#" }.count
            return level == 1 ? .heading1 : level == 2 ? .heading2 : .heading3
        }
        if prefix.hasPrefix(">") { return .quote }
        if prefix.contains("[") { return .task }
        if prefix.first?.isNumber == true { return .numbered }
        return .bullet
    }

    /// Makes each line of the selection `block`, or plain text when they
    /// all already are.
    static func set(_ block: Block, in textView: MarkdownTextHost) {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let lines = text.lineRange(for: selection)
        var target = block
        var edits: [(NSRange, String)] = []
        var location = lines.location
        var ranges: [NSRange] = []
        repeat {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            ranges.append(line)
            location = NSMaxRange(line)
        } while location < NSMaxRange(lines)
        if block != .text, ranges.allSatisfy({ self.block(at: $0.location, in: text) == block }) {
            target = .text
        }
        var number = 1
        var caretShift = 0
        for line in ranges {
            let string = text.substring(with: line)
            guard let match = blockPrefix.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length))
            else { continue }
            let indent = match.range(at: 1)
            let old = match.range(at: 2).location == NSNotFound
                ? NSRange(location: NSMaxRange(indent), length: 0) : match.range(at: 2)
            let isBlank = string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if ranges.count > 1, isBlank { continue }
            let prefix = target.prefix(number: number)
            number += 1
            edits.append((NSRange(location: line.location + old.location, length: old.length), prefix))
            if line.location <= selection.location {
                caretShift += (prefix as NSString).length - old.length
            }
        }
        let caret = max(lines.location, selection.location + caretShift)
        replace(edits, in: textView, select: NSRange(location: caret, length: selection.length == 0 ? 0 : max(0, selection.length)))
    }

    /// Shifts list lines right, or left with `outdent`, by one tab.
    static func indent(outdent: Bool, in textView: MarkdownTextHost) -> Bool {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let lines = text.lineRange(for: selection)
        guard block(at: lines.location, in: text).isList else { return false }
        var edits: [(NSRange, String)] = []
        var location = lines.location
        var shift = 0
        repeat {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            if outdent {
                let first = line.length > 0 ? text.substring(with: NSRange(location: line.location, length: 1)) : ""
                if first == "\t" {
                    edits.append((NSRange(location: line.location, length: 1), ""))
                    if edits.count == 1 { shift = -1 }
                } else {
                    let spaces = text.substring(with: line).prefix { $0 == " " }.count
                    if spaces > 0 {
                        let count = min(spaces, 4)
                        edits.append((NSRange(location: line.location, length: count), ""))
                        if edits.count == 1 { shift = -count }
                    }
                }
            } else {
                edits.append((NSRange(location: line.location, length: 0), "\t"))
                if edits.count == 1 { shift = 1 }
            }
            location = NSMaxRange(line)
        } while location < NSMaxRange(lines)
        guard !edits.isEmpty else { return true }
        let added = edits.reduce(0) { $0 + ($1.1 as NSString).length - $1.0.length }
        let start = max(lines.location, selection.location + shift)
        replace(edits, in: textView, select: NSRange(location: start, length: selection.length == 0 ? 0 : selection.length + added - shift))
        return true
    }

    /// Puts the selected lines, or an empty line, in a code block.
    static func codeBlock(in textView: MarkdownTextHost) {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let lines = text.lineRange(for: selection)
        let body = text.substring(with: lines).trimmingCharacters(in: .newlines)
        let ending = NSMaxRange(lines) < text.length || text.substring(with: lines).hasSuffix("\n") ? "\n" : ""
        let block = "```\n\(body)\n```" + ending
        replace([(lines, block)], in: textView, select: NSRange(location: lines.location + 4 + (body as NSString).length, length: 0))
    }

    /// A Mermaid diagram to fill in, the caret in its code: off the block,
    /// it shows as a diagram (`MermaidDiagrams`).
    static func diagram(in textView: MarkdownTextHost) {
        let start = String(localized: "Start"), end = String(localized: "End")
        insertBlock("```mermaid\nflowchart TD\n  A[\(start)] --> B[\(end)]\n```", caretAfter: false, in: textView, caretOffset: -1)
    }

    /// Puts a line across the page on the caret's line, or under it.
    static func divider(in textView: MarkdownTextHost) {
        insertBlock("---", caretAfter: true, in: textView)
    }

    /// A table of two columns to fill in.
    static func table(in textView: MarkdownTextHost) {
        insertBlock("| Column | Column |\n| --- | --- |\n|  |  |", caretAfter: false, in: textView, caretOffset: 2)
    }

    /// Writes `block` on the caret's line when it is empty, or on a new
    /// line under it.
    private static func insertBlock(_ block: String, caretAfter: Bool, in textView: MarkdownTextHost, caretOffset: Int = 0) {
        let text = textView.markdownText
        let selection = textView.markdownSelection
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let content = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasNewline = text.substring(with: line).hasSuffix("\n")
        var range = line
        var inserted = block + "\n"
        var start = line.location
        if !content.isEmpty {
            range = NSRange(location: NSMaxRange(line) - (hasNewline ? 1 : 0), length: 0)
            inserted = "\n" + block + (hasNewline ? "" : "\n")
            start = range.location + 1
        } else if !hasNewline {
            range = line
        }
        let lastLine = (block as NSString).range(of: "\n", options: .backwards)
        let caret = caretAfter
            ? start + (block as NSString).length + 1
            : start + (lastLine.location == NSNotFound ? 0 : lastLine.location + 1) + caretOffset
        replace([(range, inserted)], in: textView, select: NSRange(location: caret, length: 0))
    }

    // MARK: Editing

    /// Makes the edits, as one step of Undo, and selects `select`, given
    /// in the text before them and moved by the edits made before it.
    static func replace(_ edits: [(NSRange, String)], in textView: MarkdownTextHost, select: NSRange) {
        guard !edits.isEmpty else { return }
        // The ranges in order; they are changed from the end.
        let sorted = edits.sorted { $0.0.location < $1.0.location }
        guard textView.applyMarkdownEdits(sorted) else { return }
        let length = textView.markdownText.length
        let location = min(max(0, select.location), length)
        textView.markdownSelection = NSRange(location: location, length: min(select.length, length - location))
    }
}

extension MarkdownTextHost {
    #if os(macOS)
    var markdownText: NSString { string as NSString }

    var markdownSelection: NSRange {
        get { selectedRange() }
        set { setSelectedRange(newValue) }
    }

    /// Replaces the ranges, given in order, as one step of Undo.
    func applyMarkdownEdits(_ edits: [(NSRange, String)]) -> Bool {
        guard shouldChangeText(inRanges: edits.map { NSValue(range: $0.0) }, replacementStrings: edits.map(\.1)) else { return false }
        textStorage?.beginEditing()
        for (range, string) in edits.reversed() {
            textStorage?.replaceCharacters(in: range, with: string)
        }
        textStorage?.endEditing()
        didChangeText()
        return true
    }
    #else
    var markdownText: NSString { textStorage.string as NSString }

    var markdownSelection: NSRange {
        get { selectedRange }
        set { selectedRange = newValue }
    }

    /// Replaces the ranges, given in order, as one step of Undo; the
    /// delegate hears of the change as of typing.
    func applyMarkdownEdits(_ edits: [(NSRange, String)]) -> Bool {
        undoManager?.beginUndoGrouping()
        for (range, string) in edits.reversed() {
            guard let start = position(from: beginningOfDocument, offset: range.location),
                  let end = position(from: start, offset: range.length),
                  let span = textRange(from: start, to: end) else { continue }
            replace(span, withText: string)
        }
        undoManager?.endUndoGrouping()
        delegate?.textViewDidChange?(self)
        return true
    }
    #endif
}

extension MarkdownFormat.Block {
    var isList: Bool { self == .bullet || self == .numbered || self == .task }
}
