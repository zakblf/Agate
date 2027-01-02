#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformBezierPath = NSBezierPath
#else
import UIKit
typealias PlatformFont = UIFont
typealias PlatformBezierPath = UIBezierPath
#endif
import VaultKit

/// Styles Markdown text in place, the same way on the Mac and the iPhone.
/// The text itself never changes: only its attributes. Syntax characters
/// (#, **, `, [[ ]]) are shown dimmed on the line being edited and hidden
/// everywhere else, so the note reads like rendered text while staying
/// plain Markdown on disk. Bullets, boxes, quote bars, lines, images and
/// tables are drawn by the text view over their Markdown, which keeps its
/// place in the text (`MarkdownDecorator`).
@MainActor
enum MarkdownStyler {
    // MARK: Look

    #if os(macOS)
    /// The Mac's fonts, made once for the text size chosen (`EditorTextSize`)
    /// and again only when it changes, never as the text is styled.
    @MainActor private struct Fonts {
        let body, mono, fence, marker, callout: NSFont
        let headings: [NSFont]
        let base: [NSAttributedString.Key: Any]
        /// The note as plain Markdown (`MarkdownSource`).
        let source: [NSAttributedString.Key: Any]

        init(size: CGFloat) {
            body = .systemFont(ofSize: size)
            mono = .monospacedSystemFont(ofSize: size - 1, weight: .regular)
            fence = .monospacedSystemFont(ofSize: min(11, size - 2), weight: .regular)
            marker = .systemFont(ofSize: size, weight: .bold)
            callout = .systemFont(ofSize: size - 2, weight: .semibold)
            // 24, 19.5, 17 and 15 points at the usual 15.
            headings = [1.6, 1.3, 1.134, 1, 1, 1].map { NSFont.systemFont(ofSize: (size * $0).rounded(), weight: .bold) }
            base = [.font: body, .foregroundColor: Palette.text, .paragraphStyle: MarkdownStyler.paragraphStyle]
            source = [.font: mono, .foregroundColor: Palette.text,
                      .paragraphStyle: MarkdownStyler.paragraphStyle]
        }
    }

    private static var fonts = Fonts(size: EditorTextSize.shared.size)

    /// Makes the fonts for a new text size. The editors style their note
    /// again once it is set (`EditorTextSize.didChange`).
    static func setBodySize(_ size: CGFloat) {
        guard size != fonts.body.pointSize else { return }
        fonts = Fonts(size: size)
    }

    static var bodyFont: PlatformFont { fonts.body }
    static var monoFont: PlatformFont { fonts.mono }
    private static var fenceFont: PlatformFont { fonts.fence }
    private static var markerFont: PlatformFont { fonts.marker }
    private static var calloutFont: PlatformFont { fonts.callout }
    private static let lineSpacing: CGFloat = 4.5

    private static func headingFont(level: Int) -> PlatformFont {
        fonts.headings[level - 1]
    }
    #else
    /// The system's text styles, at the size picked in iOS.
    static var bodyFont: PlatformFont { .preferredFont(forTextStyle: .body) }
    static var monoFont: PlatformFont {
        .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
    }
    private static var fenceFont: PlatformFont {
        .monospacedSystemFont(ofSize: min(11, monoFont.pointSize), weight: .regular)
    }
    private static var markerFont: PlatformFont { adding(bold: true, to: bodyFont) }
    private static var calloutFont: PlatformFont { adding(bold: true, to: .preferredFont(forTextStyle: .subheadline)) }
    private static let headingStyles: [UIFont.TextStyle] = [.title1, .title2, .title3, .headline, .headline, .headline]
    private static let lineSpacing: CGFloat = 4

    private static func headingFont(level: Int) -> PlatformFont {
        adding(bold: true, to: .preferredFont(forTextStyle: headingStyles[level - 1]))
    }
    #endif

    /// The accent chosen in Settings, asked for each time text or a diagram
    /// is drawn.
    static let accentColor = PlatformColor.adaptive { PageTint.drawn.accent.color(dark: $0) }
    /// A link's underline: the accent, lighter than the link's text.
    static let linkUnderlineColor = PlatformColor.adaptive { PageTint.drawn.accent.color(dark: $0).withAlphaComponent(0.4) }
    /// Drawn on a box filled with the accent: the check of a Markdown task.
    static let onAccentColor = PlatformColor.adaptive { PageTint.drawn.accent.onAccentColor(dark: $0) }
    static let codeBackground = PlatformColor.quaternarySystemFill

    /// Styles a link range the same way in every color, Ink included: the
    /// accent, with a thin underline in a lighter accent. In Ink, whose
    /// accent is the text's own black or white, the underline is what
    /// tells a link apart.
    static func styleLink(range: NSRange, in storage: NSMutableAttributedString) {
        storage.addAttributes(linkAttributes, range: range)
    }

    /// A link's color and underline, for `styleLink` and for the Mac
    /// editor's `linkTextAttributes`.
    static var linkAttributes: [NSAttributedString.Key: Any] {
        [
            .foregroundColor: accentColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: linkUnderlineColor,
        ]
    }

    /// A table's header.
    static var boldBodyFont: PlatformFont { adding(bold: true, to: bodyFont) }

    /// The height of a line of body text, without its spacing.
    static var bodyLineHeight: CGFloat { bodyFont.ascender - bodyFont.descender }

    static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.paragraphSpacing = 2
        return style
    }()

    /// Headings get air above them, more for the larger ones.
    private static func headingStyle(level: Int) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        style.paragraphSpacingBefore = level == 1 ? 16 : (level == 2 ? 12 : 8)
        style.paragraphSpacing = 4
        return style
    }

    /// The widths of the markers measured, at one text size: a list asks
    /// for the same one at each of its lines.
    private static var markerWidths: (size: CGFloat, widths: [String: CGFloat]) = (0, [:])

    private static func width(of marker: String) -> CGFloat {
        let font = bodyFont
        if markerWidths.size != font.pointSize { markerWidths = (font.pointSize, [:]) }
        if let width = markerWidths.widths[marker] { return width }
        let width = (marker as NSString).size(withAttributes: [.font: font]).width
        markerWidths.widths[marker] = width
        return width
    }

    private static func hangingStyle(for marker: String, width: CGFloat? = nil) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.setParagraphStyle(paragraphStyle)
        style.headIndent = width ?? self.width(of: marker)
        style.paragraphSpacing = 4
        return style
    }

    /// Inner left and right margin of a fenced code block.
    private static let codeBlockInset: CGFloat = 12
    /// Fixed height of a code block's opening and closing ``` lines: they
    /// serve as the card's top and bottom padding, so entering or leaving
    /// the block moves nothing on the page.
    static let codeFenceHeight: CGFloat = 16
    /// Vertical room above and below a code block's card.
    private static let codeBlockSpacingBefore: CGFloat = 4
    private static let codeBlockSpacingAfter: CGFloat = 6

    private static let codeBodyStyle = makeCodeBodyStyle(firstLineHeadIndent: codeBlockInset, headIndent: codeBlockInset)
    private static let codeOpenFenceStyle = makeCodeFenceStyle(
        firstLineHeadIndent: codeBlockInset, headIndent: codeBlockInset, before: codeBlockSpacingBefore, after: 0)
    private static let codeCloseFenceStyle = makeCodeFenceStyle(
        firstLineHeadIndent: codeBlockInset, headIndent: codeBlockInset, before: 0, after: codeBlockSpacingAfter)

    private static func makeCodeBodyStyle(firstLineHeadIndent: CGFloat, headIndent: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.paragraphSpacing = 0
        style.firstLineHeadIndent = firstLineHeadIndent
        style.headIndent = headIndent
        style.tailIndent = -codeBlockInset
        return style
    }

    private static func makeCodeFenceStyle(
        firstLineHeadIndent: CGFloat, headIndent: CGFloat, before: CGFloat, after: CGFloat
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = codeFenceHeight
        style.maximumLineHeight = codeFenceHeight
        style.lineSpacing = 0
        style.paragraphSpacingBefore = before
        style.paragraphSpacing = after
        style.firstLineHeadIndent = firstLineHeadIndent
        style.headIndent = headIndent
        style.tailIndent = -codeBlockInset
        return style
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For the benchmark, to find what tables cost: "no-style" leaves
    /// their Markdown as text, "no-views" (iPhone) shows no table view.
    static let benchmarkTables = ProcessInfo.processInfo.environment["AGATE_BENCHMARK_TABLES"]
    #endif
    /// A near-zero font: hidden syntax takes no room on the line. Not the
    /// system font, whose tracking grows as its size shrinks and leaves
    /// hidden marks a few points wide.
    private static let hiddenFont = PlatformFont(name: "Helvetica", size: 0.01) ?? .systemFont(ofSize: 0.01)
    /// Syntax hidden off the line being edited: no room, no color, and
    /// nothing for VoiceOver to read (`MarkdownSpeech`).
    private static let hiddenAttributes: [NSAttributedString.Key: Any] = [
        .foregroundColor: PlatformColor.clear, .font: hiddenFont, .markdownHidden: true,
    ]

    #if os(macOS)
    static var baseAttributes: [NSAttributedString.Key: Any] { fonts.base }
    static var sourceAttributes: [NSAttributedString.Key: Any] { fonts.source }
    #else
    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: Palette.text, .paragraphStyle: paragraphStyle]
    }
    #endif

    /// `font` with bold or italic added, at `size` or its own.
    static func adding(bold: Bool = false, italic: Bool = false, to font: PlatformFont, size: CGFloat? = nil) -> PlatformFont {
        #if os(macOS)
        var traits = font.fontDescriptor.symbolicTraits
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: size ?? font.pointSize) ?? font
        #else
        var traits = font.fontDescriptor.symbolicTraits
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
        return UIFont(descriptor: descriptor, size: size ?? font.pointSize)
        #endif
    }

    /// Bold, italic or another size for `range`, whatever its fonts.
    static func addFont(to text: NSMutableAttributedString, in range: NSRange, bold: Bool = false, italic: Bool = false, size: CGFloat? = nil) {
        text.enumerateAttribute(.font, in: range) { value, subrange, _ in
            let font = adding(bold: bold, italic: italic, to: (value as? PlatformFont) ?? bodyFont, size: size)
            text.addAttribute(.font, value: font, range: subrange)
        }
    }

    /// What an HTML tag asks for `range`, in a text set in `font`.
    static func styleTag(_ name: String, in text: NSMutableAttributedString, range: NSRange, font: PlatformFont) {
        switch name {
        case "sup", "sub":
            addFont(to: text, in: range, size: font.pointSize * 0.75)
            text.addAttribute(.baselineOffset, value: font.pointSize * (name == "sup" ? 0.35 : -0.2), range: range)
        case "kbd": text.addAttributes([.font: monoFont, .backgroundColor: codeBackground], range: range)
        case "u": text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        case "mark": text.addAttribute(.backgroundColor, value: Palette.highlight, range: range)
        case "b", "strong": addFont(to: text, in: range, bold: true)
        case "i", "em": addFont(to: text, in: range, italic: true)
        case "small": addFont(to: text, in: range, size: font.pointSize * 0.85)
        default: text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
    }

    // MARK: Syntax

    private static let heading = try! NSRegularExpression(pattern: "^(#{1,6})\\s+(.*)$", options: [.anchorsMatchLines])
    private static let quote = try! NSRegularExpression(pattern: "^((?:>[ \\t]?)+)(.*)$", options: [.anchorsMatchLines])
    private static let task = try! NSRegularExpression(pattern: "^([ \\t]*[-*+]\\s\\[([ xX])\\]\\s)(.*)$", options: [.anchorsMatchLines])
    private static let bullet = try! NSRegularExpression(pattern: "^([ \\t]*(?:[-*+]|\\d+[.)])[ \\t])", options: [.anchorsMatchLines])
    /// A code block, its fences indented under a list item or in a quote
    /// or a callout too, closed by a fence like the one that opened it.
    private static let fence = try! NSRegularExpression(
        pattern: "^[ \\t]*(?:>[ \\t]?)*(```+|~~~+)[^\\n]*$[\\s\\S]*?^[ \\t]*(?:>[ \\t]?)*\\1[ \\t]*$", options: [.anchorsMatchLines])
    // A mark after a backslash is not one: `\*` is a star.
    private static let boldItalic = try! NSRegularExpression(pattern: "(?<![\\\\*_])(\\*\\*\\*|___)(?=\\S)(.+?)(?<=[^\\s\\\\])\\1")
    private static let bold = try! NSRegularExpression(pattern: "(?<!\\\\)(\\*\\*|__)(?=\\S)(.+?)(?<=[^\\s\\\\])\\1")
    private static let italic = try! NSRegularExpression(pattern: "(?<![*_\\w\\\\])([*_])(?=\\S)([^*_\\n]+?)(?<=[^\\s\\\\])\\1(?![*_\\w])")
    private static let strike = try! NSRegularExpression(pattern: "(?<!\\\\)(~~)(?=\\S)(.+?)(?<=[^\\s\\\\])~~")
    private static let code = try! NSRegularExpression(pattern: "(?<!\\\\)(`)([^`\\n]+)`")
    private static let wikiLink = try! NSRegularExpression(pattern: "(\\[\\[)([^\\]\\n]+)(\\]\\])")
    /// `[label](url)`: the url in `<…>`, or with balanced parentheses, as
    /// Wikipedia's `Foo_(bar)`, and an optional "title".
    private static let mdLink = try! NSRegularExpression(
        pattern: "(?<![!\\\\])(\\[)([^\\]\\n]+)(\\]\\((<[^>\\n]+>|(?:[^()\\s]|\\([^()\\s]*\\))+)(?:[ \\t]+\"[^\"\\n]*\")?\\))")
    private static let angleLink = try! NSRegularExpression(pattern: "(<)((?:https?|mailto):[^>\\s]+)(>)")
    private static let highlight = try! NSRegularExpression(pattern: "(?<!\\\\)(==)(?=[^\\s=])(.+?)(?<=[^\\s=\\\\])==")
    /// `\*`, `\_`, `\#`: the backslash hides, the character shows.
    static let escape = try! NSRegularExpression(pattern: "(\\\\)([!-/:-@\\[-`{-~])")
    /// A backslash ending a line breaks it there.
    private static let backslashBreak = try! NSRegularExpression(pattern: "(?<!\\\\)\\\\$", options: [.anchorsMatchLines])
    /// `$x^2$`: not a price, as "$5 and $10".
    private static let inlineMath = try! NSRegularExpression(pattern: "(?<![\\\\$\\w])\\$(?=[^\\s$])([^$\\n]+?)(?<=[^\\s\\\\])\\$(?![\\d$])")
    /// `$$ … $$`, on one line or several.
    private static let blockMath = try! NSRegularExpression(pattern: "^[ \\t]*\\$\\$([\\s\\S]*?)\\$\\$[ \\t]*$", options: [.anchorsMatchLines])
    /// A line of text over a line of `===` or `---`: a heading.
    private static let setext = try! NSRegularExpression(pattern: "^ {0,3}(=+|-{2,})[ \\t]*$", options: [.anchorsMatchLines])
    /// Inline HTML a note may hold.
    private static let htmlTag = try! NSRegularExpression(
        pattern: "(<(sup|sub|kbd|u|mark|b|i|strong|em|s|del|small)>)(.*?)(</\\2>)", options: [.caseInsensitive])
    private static let detailsTag = try! NSRegularExpression(pattern: "</?(?:details|summary)\\b[^>\\n]*>", options: [.caseInsensitive])
    static let htmlBreak = try! NSRegularExpression(pattern: "<br\\s*/?>", options: [.caseInsensitive])
    private static let rule = try! NSRegularExpression(pattern: "^ {0,3}([-*_])(?:[ \\t]*\\1){2,}[ \\t]*$", options: [.anchorsMatchLines])
    private static let callout = try! NSRegularExpression(pattern: "^>\\s?(\\[![^\\]\\n]+\\][+-]?)", options: [.anchorsMatchLines])
    private static let image = try! NSRegularExpression(pattern: "(!\\[)([^\\]\\n]*)(\\]\\(([^)\\n]+)\\))|(!\\[\\[)([^\\]\\n]+)(\\]\\])")
    private static let autoLink = try! NSRegularExpression(pattern: "(?<![(<\\w])https?://[^\\s<>()\\]]+[^\\s<>()\\].,;:!?'\"]")
    private static let footnote = try! NSRegularExpression(pattern: "\\[\\^[^\\]\\n]+\\]")
    private static let comment = try! NSRegularExpression(pattern: "%%[\\s\\S]*?%%|<!--[\\s\\S]*?-->")
    private static let tag = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_/&#\\]])#[\\p{L}_/-][\\p{L}\\p{N}_/-]*")

    /// Finds the image a source names and the size it shows at, or nil.
    typealias ImageLayout = (String) -> (image: PlatformImage, size: CGSize)?
    /// The size a Mermaid source's diagram shows at, or nil while it is
    /// drawn or when it cannot be.
    typealias DiagramLayout = (String) -> CGSize?

    /// The ranges that must be styled together with `lines`: a code block
    /// or a table is styled as a whole, so restyling a line of one
    /// restyles all of it. Down to the text's end when a code block starts
    /// or ends elsewhere than it did: what follows a fence changes with it,
    /// what is above does not, and keeps its layout, so the page stays still.
    static func targets(for lines: [NSRange]?, in storage: NSTextStorage) -> [NSRange] {
        let text = storage.string as NSString
        let full = NSRange(location: 0, length: text.length)
        // Kept between keys, read again only when an edit may change them.
        let scan = MarkdownScan.of(storage)
        let hasFence = scan.contains(.backticks) || scan.contains(.tildes)
        let fences = hasFence ? scan.fences { fenceMarker.numberOfMatches(in: text as String, range: full) } : 0
        let fencesBefore = fenceCounts.object(forKey: storage)?.intValue
        fenceCounts.setObject(NSNumber(value: fences), forKey: storage)
        guard let lines else { return [full] }
        let blocks = scan.blocks {
            var blocks: [NSRange] = []
            if fences > 0 {
                blocks += fence.matches(in: text as String, range: full).map(\.range)
            }
            if scan.contains(.dollars) {
                blocks += blockMath.matches(in: text as String, range: full).map(\.range)
            }
            return blocks
        }
        /// From the first of `lines`, or the block it is in, to the end.
        func rest() -> [NSRange] {
            guard let first = lines.map(\.location).filter({ $0 <= text.length }).min() else { return [full] }
            var start = text.lineRange(for: NSRange(location: first, length: 0)).location
            // A closing fence taken away leaves its opening one above.
            let above = fenceMarker.matches(in: text as String, range: NSRange(location: 0, length: start)).map(\.range.location)
            if let open = above.first(where: { fence in !blocks.contains { NSLocationInRange(fence, $0) } }) { start = open }
            // One block may overlap another, as `$$` in code.
            while let block = blocks.first(where: { $0.location < start && NSMaxRange($0) > start }) { start = block.location }
            return [NSRange(location: start, length: text.length - start)]
        }
        if fences != fencesBefore { return fencesBefore == nil ? [full] : rest() }
        var targets: [NSRange] = []
        let hasTable = scan.contains(.pipe)
        for line in lines {
            guard line.location <= text.length else { continue }
            // Not NSIntersectionRange: of an empty range, as a deletion
            // leaves, it makes {0, 0}, and the first line would be styled
            // in its place, which laid the note out again from its top.
            var range = text.lineRange(for: NSRange(location: line.location, length: min(line.length, text.length - line.location)))
            // A fence's own line opens or closes a block: everything after it may change.
            if fences > 0, fenceMarker.firstMatch(in: text as String, range: range) != nil { return rest() }
            for block in blocks + (hasTable ? tableBlocks(around: range, in: text) : []) where NSIntersectionRange(block, range).length > 0 || block.location == range.location {
                range = NSUnionRange(range, block)
            }
            targets.append(range)
        }
        return targets
    }

    #if DEBUG || SCRIPTED_RUNS
    /// What `MarkdownScan` keeps about `storage` that is no longer true.
    static func staleScanFacts(in storage: NSTextStorage) -> [String] {
        let text = storage.string as NSString
        let full = NSRange(location: 0, length: text.length)
        return MarkdownScan.of(storage).staleFacts(
            fences: { fenceMarker.numberOfMatches(in: text as String, range: full) },
            blocks: {
                fence.matches(in: text as String, range: full).map(\.range)
                    + (text.range(of: "$$", options: .literal).location != NSNotFound
                       ? blockMath.matches(in: text as String, range: full).map(\.range) : [])
            })
    }
    #endif

    /// Every code block of the text, to style them again once their colors
    /// are ready (`CodeHighlighter.didHighlight`).
    static func codeBlocks(in text: NSString) -> [NSRange] {
        guard text.range(of: "```", options: .literal).location != NSNotFound
            || text.range(of: "~~~", options: .literal).location != NSNotFound else { return [] }
        return fence.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map(\.range)
    }

    /// A line that opens or closes a code block.
    private static let fenceMarker = try! NSRegularExpression(pattern: "^[ \\t]*(?:>[ \\t]?)*(?:```|~~~)", options: [.anchorsMatchLines])
    /// The fences each text had when it was last styled. Found by the
    /// storage itself, not by its content: a text's hash changes with each
    /// key, and looked up by it, the count was lost and the whole note
    /// styled again at almost every key.
    private static let fenceCounts = NSMapTable<NSTextStorage, NSNumber>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    /// Styles `full`. `activeLine` is the line being edited, whose syntax
    /// shows; nil shows none, as on the iPhone with the keyboard down.
    static func apply(to storage: NSTextStorage, in full: NSRange, activeLine: NSRange?, images: ImageLayout? = nil,
                      tables: TableGrids? = nil, diagrams: DiagramLayout? = nil) {
        let string = storage.string
        let ns = string as NSString
        // A fold is the reader's, not the text's: it outlives the styling.
        var folds: [(NSRange, Any)] = []
        storage.enumerateAttribute(.markdownFolded, in: full) { value, range, _ in
            if let value { folds.append((range, value)) }
        }
        storage.setAttributes(baseAttributes, range: full)
        for (range, value) in folds { storage.addAttribute(.markdownFolded, value: value, range: range) }

        func isActive(_ range: NSRange) -> Bool {
            guard let activeLine else { return false }
            return NSIntersectionRange(range, activeLine).length > 0
                || (activeLine.length == 0 && range.location == activeLine.location)
                || (range.length == 0 && NSLocationInRange(range.location, activeLine))
        }

        func syntax(_ range: NSRange) {
            guard range.location != NSNotFound, range.length > 0 else { return }
            if isActive(range) {
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: range)
            } else {
                storage.addAttributes(hiddenAttributes, range: range)
            }
        }

        /// What VoiceOver says for `range` instead of its Markdown: on its
        /// first character, the rest silent.
        func speak(_ words: String, over range: NSRange) {
            guard range.length > 0 else { return }
            storage.addAttribute(.markdownSpoken, value: words, range: NSRange(location: range.location, length: 1))
            if range.length > 1 {
                storage.addAttribute(.markdownHidden, value: true, range: NSRange(location: range.location + 1, length: range.length - 1))
            }
        }

        func addFont(_ range: NSRange, bold: Bool = false, italic: Bool = false, size: CGFloat? = nil) {
            Self.addFont(to: storage, in: range, bold: bold, italic: italic, size: size)
        }

        /// A code block's first line, the language it names, and the lines
        /// between its fences. Nil in a quote, whose lines start with ">".
        func fenced(_ block: NSRange) -> (first: NSRange, info: Substring, body: NSRange)? {
            let first = ns.lineRange(for: NSRange(location: block.location, length: 0))
            let last = ns.lineRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0))
            let opening = ns.substring(with: first).trimmingCharacters(in: .whitespacesAndNewlines)
            guard NSMaxRange(first) < last.location, !opening.hasPrefix(">") else { return nil }
            let info = opening.drop { $0 == "`" || $0 == "~" }.prefix { !$0.isWhitespace && $0 != "{" && $0 != "," }
            return (first, info, NSRange(location: NSMaxRange(first), length: last.location - NSMaxRange(first)))
        }

        /// A code block's text colored by its language (`CodeHighlighter`),
        /// its fences left gray.
        func highlightCode(in block: NSRange) {
            guard let (_, info, body) = fenced(block), let language = CodeHighlighter.shared.language(info),
                  let runs = CodeHighlighter.shared.runs(for: ns.substring(with: body), language: language) else { return }
            for run in runs where run.location + run.length <= body.length {
                let range = NSRange(location: body.location + run.location, length: run.length)
                if let color = run.color { storage.addAttribute(.foregroundColor, value: CodeHighlighter.shared.color(color), range: range) }
                if run.bold || run.italic { addFont(range, bold: run.bold, italic: run.italic) }
            }
        }

        /// A ```mermaid block off the line edited: its diagram under its
        /// first line (`MermaidDiagrams`), its code folded away
        /// (`MarkdownFolds`), "Diagram" for VoiceOver.
        func styleDiagram(in block: NSRange) -> Bool {
            guard let diagrams, !isActive(block), let (first, info, body) = fenced(block), info.lowercased() == "mermaid" else { return false }
            let source = ns.substring(with: body)
            guard let size = diagrams(source) else { return false }
            storage.addAttributes(hiddenAttributes, range: first)
            let style = NSMutableParagraphStyle()
            style.setParagraphStyle(paragraphStyle)
            style.paragraphSpacing = size.height + 12
            storage.addAttribute(.paragraphStyle, value: style, range: first)
            storage.addAttribute(.markdownDiagram, value: source, range: block)
            storage.addAttribute(.markdownFoldable, value: MarkdownFolds.Kind.diagram.rawValue, range: NSRange(location: block.location, length: 1))
            speak(Spoken.diagram, over: block)
            return true
        }

        /// A fenced code block: one rounded card drawn behind it
        /// (`MarkdownDecorator`), 12 pt side margins, code in `Palette.text`,
        /// and fixed-height fence lines hidden until the caret enters.
        func styleCodeBlock(in block: NSRange) {
            let first = ns.lineRange(for: NSRange(location: block.location, length: 0))
            let last = ns.lineRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0))
            guard first.location < last.location else { return }
            var firstEnd = 0, lastEnd = 0
            ns.getLineStart(nil, end: nil, contentsEnd: &firstEnd, for: first)
            ns.getLineStart(nil, end: nil, contentsEnd: &lastEnd, for: last)
            let firstContent = NSRange(location: first.location, length: max(0, firstEnd - first.location))
            let lastContent = NSRange(location: last.location, length: max(0, lastEnd - last.location))
            let body = NSRange(location: NSMaxRange(first), length: max(0, last.location - NSMaxRange(first)))
            let isQuoted = ns.character(at: first.location) == 62 /* > */
            let cardInset: CGFloat
            let bodyStyle, openStyle, closeStyle: NSParagraphStyle
            if isQuoted {
                let markWidth = (">" as NSString).size(withAttributes: [.font: monoFont]).width.rounded(.down)
                cardInset = min(8, max(5, markWidth))
                let prefix = quote.firstMatch(in: string, options: .anchored, range: first).map { ns.substring(with: $0.range(at: 1)) } ?? "> "
                let indent = max(cardInset, (prefix as NSString).size(withAttributes: [.font: monoFont]).width)
                bodyStyle = Self.makeCodeBodyStyle(firstLineHeadIndent: 0, headIndent: indent)
                openStyle = Self.makeCodeFenceStyle(firstLineHeadIndent: 0, headIndent: cardInset, before: Self.codeBlockSpacingBefore, after: 0)
                closeStyle = Self.makeCodeFenceStyle(firstLineHeadIndent: 0, headIndent: cardInset, before: 0, after: Self.codeBlockSpacingAfter)
            } else {
                cardInset = 0
                bodyStyle = Self.codeBodyStyle
                openStyle = Self.codeOpenFenceStyle
                closeStyle = Self.codeCloseFenceStyle
            }
            storage.addAttributes([
                .font: monoFont, .foregroundColor: Palette.text,
                .markdownCodeBlock: MarkdownCodeBlock(leadingInset: cardInset),
            ], range: block)
            if body.length > 0 {
                storage.addAttribute(.paragraphStyle, value: bodyStyle, range: body)
                highlightCode(in: block)
            }
            storage.addAttribute(.paragraphStyle, value: openStyle, range: first)
            storage.addAttribute(.paragraphStyle, value: closeStyle, range: last)
            storage.addAttribute(.font, value: fenceFont, range: last)
            if isActive(block) {
                storage.addAttributes([.font: fenceFont, .foregroundColor: Palette.tertiaryText], range: first)
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: lastContent)
            } else {
                storage.addAttributes([.font: fenceFont, .markdownHidden: true], range: first)
                storage.addAttributes(hiddenAttributes, range: firstContent)
                storage.addAttributes(hiddenAttributes, range: lastContent)
            }
        }

        /// Whether the range styled holds `mark`: searched in place, as the
        /// whole note copied to a Swift string at every key was slow.
        func has(_ mark: String) -> Bool {
            ns.range(of: mark, options: .literal, range: full).location != NSNotFound
        }
        var codeBlocks: [NSRange] = []
        if has("```") || has("~~~") {
            fence.enumerateMatches(in: string, range: full) { match, _, _ in
                guard let range = match?.range else { return }
                codeBlocks.append(range)
                if !styleDiagram(in: range) { styleCodeBlock(in: range) }
            }
        }
        func inFence(_ range: NSRange) -> Bool {
            codeBlocks.contains { NSIntersectionRange($0, range).length > 0 }
        }
        // Math is set as math: no other rule reads its `*`, `_` or `\`.
        var mathRanges: [NSRange] = []
        func inCode(_ range: NSRange) -> Bool {
            inFence(range) || mathRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }
        /// The matches of `regex` outside code and math. Without `mark`,
        /// which each of them holds, nothing is looked for.
        func each(_ regex: NSRegularExpression, with mark: String? = nil, _ body: (NSTextCheckingResult) -> Void) {
            if let mark, !has(mark) { return }
            regex.enumerateMatches(in: string, range: full) { match, _, _ in
                if let match, !inCode(match.range) { body(match) }
            }
        }
        if has("$") {
            styleMath(in: storage, full: full, isActive: isActive, inFence: inFence, ranges: &mathRanges)
        }

        each(heading, with: "#") { match in
            let level = match.range(at: 1).length
            storage.addAttribute(.font, value: headingFont(level: level), range: match.range)
            storage.addAttribute(.paragraphStyle, value: headingStyle(level: level), range: match.range)
            storage.addAttribute(.markdownFoldable, value: MarkdownFolds.Kind.heading.rawValue,
                                 range: NSRange(location: match.range.location, length: 1))
            syntax(NSRange(location: match.range(at: 1).location, length: match.range(at: 1).length + 1))
        }

        // `Title` over `=====` or `-----`, as Obsidian shows it.
        var setextLines: [NSRange] = []
        if has("==") || has("--") {
            // The line of marks found first, then the line over it: a
            // pattern reading both backtracked over every line of a note.
            each(setext) { match in
                guard match.range.location > 0 else { return }
                var titleEnd = 0
                let titleLine = ns.lineRange(for: NSRange(location: match.range.location - 1, length: 0))
                ns.getLineStart(nil, end: nil, contentsEnd: &titleEnd, for: titleLine)
                let title = NSRange(location: titleLine.location, length: titleEnd - titleLine.location)
                let titleText = ns.substring(with: title)
                guard !titleText.trimmingCharacters(in: .whitespaces).isEmpty, !inCode(title) else { return }
                // Not a list item, a quote, a heading, a table or a fence
                // over it, nor a line of dashes or stars itself.
                if titleText.range(of: "^[ \\t]*([-*+>#|]|\\d+[.)]|```|~~~)", options: .regularExpression) != nil
                    || titleText.range(of: "^ {0,3}([-*_=])([ \\t]*\\1)*[ \\t]*$", options: .regularExpression) != nil { return }
                let level = ns.character(at: match.range(at: 1).location) == 61 /* = */ ? 1 : 2
                storage.addAttribute(.font, value: headingFont(level: level), range: title)
                storage.addAttribute(.paragraphStyle, value: headingStyle(level: level), range: ns.lineRange(for: title))
                let underline = match.range
                setextLines.append(underline)
                if isActive(underline) || isActive(title) {
                    storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: underline)
                } else {
                    storage.addAttributes(hiddenAttributes, range: underline)
                    storage.addAttribute(.paragraphStyle, value: tableLineStyle, range: ns.lineRange(for: underline))
                }
            }
        }

        if has(">") {
            quote.enumerateMatches(in: string, range: full) { match, _, _ in
                // A quote's code keeps the quote's bar, in code's letters.
                guard let match, !inCode(match.range) || inFence(match.range) else { return }
                if inFence(match.range) {
                    let bar = isInCallout(lineAt: match.range.location, in: ns) ? "callout" : "quote"
                    if !isActive(match.range) {
                        storage.addAttributes([.foregroundColor: PlatformColor.clear, .markdownDecoration: bar, .markdownHidden: true],
                                              range: match.range(at: 1))
                    }
                    return
                }
                // Off the line being edited, a bar is drawn over the ">".
                // A callout's lines get their own gray bar, as a quote's.
                let bar = isInCallout(lineAt: match.range.location, in: ns) ? "callout" : "quote"
                // Wrapped lines start beside the bar, under the text; the
                // usual spacing keeps the bars of its lines joined.
                let style = hangingStyle(for: ns.substring(with: match.range(at: 1))).mutableCopy() as! NSMutableParagraphStyle
                style.paragraphSpacing = paragraphStyle.paragraphSpacing
                storage.addAttribute(.paragraphStyle, value: style, range: ns.lineRange(for: match.range))
                if isActive(match.range) {
                    storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: match.range(at: 1))
                } else {
                    storage.addAttributes([.foregroundColor: PlatformColor.clear, .markdownDecoration: bar, .markdownHidden: true],
                                          range: match.range(at: 1))
                }
                storage.addAttribute(.foregroundColor, value: Palette.secondaryText, range: match.range(at: 2))
                addFont(match.range(at: 2), italic: true)
            }
        }

        var taskLines: [NSRange] = []
        each(task, with: "[") { match in
            taskLines.append(match.range)
            let done = ns.substring(with: match.range(at: 2)).lowercased() == "x"
            // A box is drawn over the marker, which keeps its width,
            // squeezed to the box's width, whatever the box holds.
            let marker = markerRange(match.range(at: 1), in: string)
            let natural = Self.width(of: ns.substring(with: marker))
            let kern = (taskMarkerWidth - natural) / CGFloat(max(1, marker.length))
            storage.addAttributes([.foregroundColor: PlatformColor.clear, .markdownDecoration: done ? "done" : "todo", .kern: kern],
                                  range: marker)
            // VoiceOver says what the box shows, not "- [ ]".
            speak(done ? Spoken.done : Spoken.todo, over: marker)
            let whole = ns.substring(with: match.range(at: 1))
            let width = Self.width(of: whole) - natural + taskMarkerWidth
            storage.addAttribute(.paragraphStyle, value: hangingStyle(for: whole, width: width), range: ns.lineRange(for: match.range))
            if done {
                storage.addAttributes([
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    .foregroundColor: Palette.secondaryText,
                ], range: match.range(at: 3))
            }
        }

        each(bullet) { match in
            guard !taskLines.contains(where: { $0.location == match.range.location }) else { return }
            // Wrapped lines of a list item start under its text, not under the dash.
            let marker = ns.substring(with: match.range(at: 1))
            storage.addAttribute(.paragraphStyle, value: hangingStyle(for: marker), range: ns.lineRange(for: match.range))
            storage.addAttributes([.foregroundColor: Palette.secondaryText, .font: markerFont], range: match.range(at: 1))
            // A dash, star or plus shows as a dot.
            let symbol = markerRange(match.range(at: 1), in: string)
            if symbol.length == 1, "-*+".contains(ns.substring(with: symbol)) {
                storage.addAttributes([.foregroundColor: PlatformColor.clear, .markdownDecoration: "bullet", .markdownHidden: true], range: symbol)
            }
        }

        each(rule) { match in
            guard !setextLines.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { return }
            if isActive(match.range) {
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: match.range)
            } else {
                storage.addAttributes([.foregroundColor: PlatformColor.clear, .markdownDecoration: "rule"], range: match.range)
                speak(Spoken.rule, over: match.range)
            }
        }

        // `> [!note] Title` shows its title, in bold; without one, the
        // kind shows, as Obsidian does. The marks show on the line edited.
        each(callout, with: "[!") { match in
            let marker = match.range(at: 1)
            var contentsEnd = 0
            ns.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: marker)
            let rest = NSRange(location: NSMaxRange(marker), length: max(0, contentsEnd - NSMaxRange(marker)))
            let written = ns.substring(with: rest)
            let hasTitle = !written.trimmingCharacters(in: .whitespaces).isEmpty
            let spaces = written.prefix { $0 == " " }.utf16.count
            if isActive(match.range) {
                storage.addAttributes([.foregroundColor: Palette.tertiaryText, .font: calloutFont], range: marker)
            } else if hasTitle {
                // With the space after it, so the title lines up with the text.
                syntax(NSRange(location: marker.location, length: marker.length + spaces))
            } else {
                // "[!" and "]", around the kind.
                let close = ns.range(of: "]", range: marker)
                syntax(NSRange(location: marker.location, length: 2))
                syntax(NSRange(location: close.location, length: NSMaxRange(marker) - close.location))
                storage.addAttributes([.foregroundColor: Palette.text, .font: adding(bold: true, to: bodyFont)],
                                      range: NSRange(location: marker.location + 2, length: close.location - marker.location - 2))
            }
            if hasTitle {
                // After the spaces, which stay hidden off the line edited.
                let title = NSRange(location: rest.location + spaces, length: rest.length - spaces)
                storage.addAttributes([.foregroundColor: Palette.text, .font: adding(bold: true, to: bodyFont)], range: title)
            }
        }

        // `\*` shows a star: the backslash hides off the line edited.
        if has("\\") {
            for regex in [escape, backslashBreak] {
                each(regex) { match in
                    syntax(regex === escape ? match.range(at: 1) : match.range)
                }
            }
        }

        // `***both***` first: neither `**` nor `*` may read its marks.
        var boldItalicRanges: [NSRange] = []
        for (regex, isBold, isItalic) in [(boldItalic, true, true), (bold, true, false), (italic, false, true)] {
            each(regex) { match in
                guard !boldItalicRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { return }
                if regex === boldItalic { boldItalicRanges.append(match.range) }
                addFont(match.range(at: 2), bold: isBold, italic: isItalic)
                let marker = match.range(at: 1)
                syntax(marker)
                syntax(NSRange(location: NSMaxRange(match.range) - marker.length, length: marker.length))
            }
        }

        each(strike, with: "~~") { match in
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: match.range(at: 2))
            syntax(match.range(at: 1))
            syntax(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }

        each(highlight, with: "==") { match in
            storage.addAttribute(.backgroundColor, value: Palette.highlight, range: match.range(at: 2))
            syntax(match.range(at: 1))
            syntax(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }

        each(code, with: "`") { match in
            storage.addAttributes([.font: monoFont, .backgroundColor: codeBackground], range: match.range)
            syntax(match.range(at: 1))
            syntax(NSRange(location: NSMaxRange(match.range) - 1, length: 1))
        }

        if has("#") {
            each(tag) { match in
                // Not a heading's marks.
                let line = ns.lineRange(for: match.range)
                if match.range.location == line.location, heading.firstMatch(in: string, range: line) != nil { return }
                // Gray, as the accent is kept for what acts.
                storage.addAttribute(.foregroundColor, value: Palette.secondaryText, range: match.range)
            }
        }

        each(footnote, with: "[^") { match in
            storage.addAttribute(.foregroundColor, value: Palette.secondaryText, range: match.range)
            storage.addAttribute(.font, value: adding(to: bodyFont, size: bodyFont.pointSize * 0.8), range: match.range)
            // Off the line being edited, a reference goes to its note and a
            // note's `[^1]:` back to the first reference.
            if !isActive(match.range), let url = Self.url(footnoteScheme, ns.substring(with: match.range)) {
                storage.addAttribute(linkKey, value: url, range: match.range)
            }
        }

        for (regex, mark) in [(wikiLink, "[["), (mdLink, "](")] {
            each(regex, with: mark) { match in
                if regex === wikiLink, match.range.location > 0, ns.character(at: match.range.location - 1) == 33 /* ! */ { return }
                var label = match.range(at: 2)
                // `[[Dune|the book]]` shows "the book", off the line being edited.
                if regex === wikiLink {
                    let inner = ns.substring(with: label) as NSString
                    let bar = inner.range(of: "|")
                    if bar.location != NSNotFound, !isActive(match.range) {
                        syntax(NSRange(location: label.location, length: bar.location + 1))
                        label = NSRange(location: label.location + bar.location + 1, length: label.length - bar.location - 1)
                    }
                }
                Self.styleLink(range: label, in: storage)
                // Off the line being edited, a [[link]] opens its note on
                // click or tap; on that line it stays plain text to edit.
                // A web link opens in the browser.
                if !isActive(match.range) {
                    if regex === wikiLink, let url = linkURL(for: ns.substring(with: match.range(at: 2))) {
                        storage.addAttribute(linkKey, value: url, range: label)
                    }
                    if regex === mdLink, let url = Self.linkTarget(ns.substring(with: match.range(at: 4))),
                       Self.opensOnClick(url) {
                        storage.addAttribute(linkKey, value: url, range: label)
                    }
                }
                syntax(match.range(at: 1))
                syntax(match.range(at: 3))
            }
        }

        each(autoLink, with: "http") { match in
            guard let url = URL(string: ns.substring(with: match.range)) else { return }
            Self.styleLink(range: match.range, in: storage)
            if !isActive(match.range) { storage.addAttribute(linkKey, value: url, range: match.range) }
        }

        // `<https://…>`: a link, its brackets hidden off the line edited.
        if has("<") {
            each(angleLink) { match in
                guard let url = URL(string: ns.substring(with: match.range(at: 2))) else { return }
                Self.styleLink(range: match.range(at: 2), in: storage)
                if !isActive(match.range) { storage.addAttribute(linkKey, value: url, range: match.range(at: 2)) }
                syntax(match.range(at: 1))
                syntax(match.range(at: 3))
            }
            each(htmlTag) { match in
                let inner = match.range(at: 3)
                styleTag(ns.substring(with: match.range(at: 2)).lowercased(), in: storage, range: inner, font: bodyFont)
                syntax(match.range(at: 1))
                syntax(match.range(at: 4))
            }
            // `<details>`, its `<summary>` bold, the tags hidden off the
            // line edited; folded until opened (`MarkdownFolds`).
            each(detailsTag) { match in
                let tag = ns.substring(with: match.range).lowercased()
                let line = ns.lineRange(for: match.range)
                let lead = ns.substring(with: NSRange(location: line.location, length: match.range.location - line.location))
                if tag.hasPrefix("<details"), lead.allSatisfy({ $0 == " " || $0 == "\t" }) {
                    let open = tag.range(of: "\\bopen\\b", options: .regularExpression) != nil
                    storage.addAttribute(.markdownFoldable, value: (open ? MarkdownFolds.Kind.openDetails : .details).rawValue,
                                         range: NSRange(location: line.location, length: 1))
                } else if tag == "<summary>" {
                    let rest = NSRange(location: NSMaxRange(match.range), length: NSMaxRange(line) - NSMaxRange(match.range))
                    let close = ns.range(of: "</summary>", options: [.literal, .caseInsensitive], range: rest)
                    if close.location != NSNotFound {
                        addFont(NSRange(location: rest.location, length: close.location - rest.location), bold: true)
                    }
                }
                syntax(match.range)
            }
            // A line break in the middle of a line cannot be drawn there:
            // off the line edited, a space's room in its place.
            each(htmlBreak) { match in
                syntax(match.range)
                if !isActive(match.range) {
                    storage.addAttribute(.kern, value: Self.width(of: " "), range: NSRange(location: match.range.location, length: 1))
                }
            }
        }

        // Obsidian's comments show only on the line being edited.
        if has("%%") || has("<!--") {
            each(comment) { match in
                if isActive(match.range) {
                    storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: match.range)
                } else {
                    storage.addAttributes(hiddenAttributes, range: match.range)
                }
            }
        }

        // An image shows under its line, which makes room for it; off the
        // line being edited, only the image shows.
        each(image, with: "![") { match in
            let isWiki = match.range(at: 6).location != NSNotFound
            let source = ns.substring(with: match.range(at: isWiki ? 6 : 4))
            guard let found = images?(source) else {
                storage.addAttribute(.foregroundColor, value: Palette.secondaryText, range: match.range)
                return
            }
            let line = ns.lineRange(for: match.range)
            let style = NSMutableParagraphStyle()
            style.setParagraphStyle(paragraphStyle)
            style.paragraphSpacing = found.size.height + 12
            storage.addAttribute(.paragraphStyle, value: style, range: line)
            storage.addAttribute(.markdownImage, value: found.image, range: NSRange(location: match.range.location, length: 1))
            if isActive(match.range) {
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: match.range)
            } else {
                storage.addAttributes(hiddenAttributes, range: match.range)
                // Its description, or its file's name, for VoiceOver.
                let alt = isWiki ? MarkdownStyler.imageWidth(in: source).name : ns.substring(with: match.range(at: 2))
                speak(alt.isEmpty ? Spoken.image : "\(Spoken.image): \(alt)", over: match.range)
            }
        }

        // Tables last, as they hide everything the rules above styled.
        #if DEBUG || SCRIPTED_RUNS
        if benchmarkTables == "no-style" { return }
        #endif
        for block in has("|") ? tableBlocks(around: full, in: ns) : [] where NSIntersectionRange(block, full).length > 0 && !inFence(block) {
            styleTable(block, in: storage, layouts: tables)
        }
    }

    /// Whether the quote line at `location` is part of a callout: a
    /// `> [!note]` line above it, with only quote lines between.
    private static func isInCallout(lineAt location: Int, in text: NSString) -> Bool {
        var line = text.lineRange(for: NSRange(location: location, length: 0))
        while true {
            let string = text.substring(with: line)
            guard string.hasPrefix(">") else { return false }
            if callout.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length)) != nil { return true }
            guard line.location > 0 else { return false }
            line = text.lineRange(for: NSRange(location: line.location - 1, length: 0))
        }
    }

    /// A link's url as written: `<with spaces>` or plain.
    static func linkTarget(_ written: String) -> URL? {
        var target = written.trimmingCharacters(in: .whitespaces)
        if target.hasPrefix("<"), target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
        return URL(string: target) ?? target.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
    }

    // MARK: Math

    /// `$…$` set as math in its line, `$$…$$` on its own lines, centered;
    /// the LaTeX shows on the line edited. The rendered math is drawn over
    /// its hidden source (`MarkdownDecorator`), which keeps its room: the
    /// width of the math on its first character, its height on the
    /// block's first line.
    private static func styleMath(in storage: NSTextStorage, full: NSRange, isActive: (NSRange) -> Bool,
                                  inFence: (NSRange) -> Bool, ranges: inout [NSRange]) {
        let string = storage.string
        let ns = string as NSString
        let size = bodyFont.pointSize
        var blocks: [NSRange] = []
        if ns.range(of: "$$", options: .literal, range: full).location != NSNotFound {
            blockMath.enumerateMatches(in: string, range: full) { match, _, _ in
                guard let match, !inFence(match.range) else { return }
                blocks.append(match.range)
                ranges.append(match.range)
                let latex = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !isActive(match.range), !latex.isEmpty else {
                    storage.addAttributes([.font: monoFont, .foregroundColor: Palette.secondaryText], range: match.range)
                    return
                }
                let lines = latex.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let rendered = NSMutableAttributedString()
                for (index, line) in lines.enumerated() {
                    if index > 0 { rendered.append(NSAttributedString(string: "\n")) }
                    rendered.append(MathText.render(line, size: size * 1.1))
                }
                let centered = NSMutableParagraphStyle()
                centered.alignment = .center
                centered.lineSpacing = 6
                rendered.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: rendered.length))
                let height = ceil(rendered.boundingRect(with: CGSize(width: 10_000, height: 10_000),
                                                         options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
                storage.addAttributes([.foregroundColor: PlatformColor.clear, .font: hiddenFont], range: match.range)
                // All the block's room on its first line, none on the others.
                var location = match.range.location
                var isFirst = true
                while location < NSMaxRange(match.range) {
                    let line = ns.lineRange(for: NSRange(location: location, length: 0))
                    let style = tableLineStyle.mutableCopy() as! NSMutableParagraphStyle
                    if isFirst {
                        style.minimumLineHeight = height + 16
                        style.maximumLineHeight = height + 16
                    }
                    storage.addAttribute(.paragraphStyle, value: style, range: line)
                    location = NSMaxRange(line)
                    isFirst = false
                }
                storage.addAttribute(.markdownMath, value: MathBlock(text: rendered, isBlock: true),
                                     range: NSRange(location: match.range.location, length: 1))
            }
        }
        inlineMath.enumerateMatches(in: string, range: full) { match, _, _ in
            guard let match, !inFence(match.range), !blocks.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { return }
            ranges.append(match.range)
            let source = match.range(at: 1)
            guard !isActive(match.range) else {
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: NSRange(location: match.range.location, length: 1))
                storage.addAttribute(.foregroundColor, value: Palette.tertiaryText, range: NSRange(location: NSMaxRange(match.range) - 1, length: 1))
                storage.addAttribute(.foregroundColor, value: Palette.secondaryText, range: source)
                return
            }
            let rendered = MathText.render(ns.substring(with: source), size: size)
            let width = ceil(rendered.size().width) + 1
            storage.addAttributes([.foregroundColor: PlatformColor.clear, .font: hiddenFont], range: match.range)
            let first = NSRange(location: match.range.location, length: 1)
            storage.addAttribute(.kern, value: width, range: first)
            storage.addAttribute(.markdownMath, value: MathBlock(text: rendered, isBlock: false), range: first)
        }
    }

    // MARK: Tables

    /// Every table of the text: a header row, the line of dashes under
    /// it, with as many cells, and the rows that follow, each line with a
    /// "|". In a quote or a callout too, each line then starting with `>`.
    static func tableBlocks(in text: NSString, range: NSRange? = nil) -> [NSRange] {
        var blocks: [NSRange] = []
        var lines: [NSRange] = []
        let range = range ?? NSRange(location: 0, length: text.length)
        var location = range.location
        while location < NSMaxRange(range) {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            lines.append(line)
            location = NSMaxRange(line)
        }
        var index = 0
        while index + 1 < lines.count {
            let header = text.substring(with: lines[index]).trimmingCharacters(in: .newlines)
            let separator = text.substring(with: lines[index + 1]).trimmingCharacters(in: .newlines)
            guard header.contains("|"), separator.contains("-") else {
                index += 1
                continue
            }
            let quote = MarkdownTable.quote(of: header)
            guard separator.hasPrefix(quote), MarkdownTable.quote(of: separator) == quote,
                  MarkdownTable.isSeparator(String(separator.dropFirst(quote.count)), under: String(header.dropFirst(quote.count)))
            else {
                index += 1
                continue
            }
            var end = index + 2
            while end < lines.count {
                let row = text.substring(with: lines[end])
                guard row.hasPrefix(quote), row.contains("|"),
                      !row.dropFirst(quote.count).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { break }
                end += 1
            }
            var block = NSUnionRange(lines[index], lines[end - 1])
            // Without its last line break, so the line after is its own.
            if block.length > 0, text.character(at: NSMaxRange(block) - 1) == 10 { block.length -= 1 }
            blocks.append(block)
            index = end
        }
        return blocks
    }

    /// The tables that `range` touches. A table's lines all have a "|", so
    /// only the lines with one next to `range` are read, not the whole
    /// note at every key.
    static func tableBlocks(around range: NSRange, in text: NSString) -> [NSRange] {
        var start = min(range.location, text.length)
        var end = min(NSMaxRange(range), text.length)
        while start > 0 {
            let previous = text.lineRange(for: NSRange(location: start - 1, length: 0))
            guard text.substring(with: previous).contains("|") else { break }
            start = previous.location
        }
        while end < text.length {
            let next = text.lineRange(for: NSRange(location: end, length: 0))
            guard text.substring(with: next).contains("|") else { break }
            end = NSMaxRange(next)
        }
        return tableBlocks(in: text, range: NSRange(location: start, length: end - start))
    }

    /// A table's Markdown, hidden, its lines squeezed to nothing, with
    /// room under them for the table its view draws there. Its Markdown
    /// never shows, even with the caret on it: its cells are edited in
    /// the table.
    private static func styleTable(_ block: NSRange, in storage: NSTextStorage, layouts: TableGrids?) {
        let ns = storage.string as NSString
        let markdown = ns.substring(with: block)
        let quote = MarkdownTable.quote(of: markdown)
        for key in [NSAttributedString.Key.markdownDecoration, .markdownImage, .markdownMath, .link, .backgroundColor, .strikethroughStyle, .kern,
                    .underlineStyle, .underlineColor, .markdownSpoken] {
            storage.removeAttribute(key, range: block)
        }
        storage.addAttributes([.foregroundColor: PlatformColor.clear, .font: hiddenFont, .paragraphStyle: tableLineStyle], range: block)
        // VoiceOver reads the table in its view; here, only that one is there.
        if block.length > 0 {
            storage.addAttribute(.markdownSpoken, value: Spoken.table(markdown), range: NSRange(location: block.location, length: 1))
            storage.addAttribute(.markdownHidden, value: true, range: NSRange(location: block.location + 1, length: block.length - 1))
        }
        // Each line of Markdown as tall as the row it draws, the header's
        // over the line of dashes, the last with the "+" under the table:
        // the text itself makes the table's room, which a paragraph's
        // spacing did not always, and tables drifted over the text below.
        var lines: [NSRange] = []
        var location = block.location
        while location < NSMaxRange(block) {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            lines.append(line)
            location = NSMaxRange(line)
        }
        let rowHeights = layouts?.layout(for: markdown)?.rowHeights
        for (index, line) in lines.enumerated() {
            // Line 1 is the dashes; the rows follow.
            let row = index == 0 ? 0 : index - 1
            var height: CGFloat = index == 1 ? 0.01 : (rowHeights.flatMap { row < $0.count ? $0[row] : nil } ?? TableGrid.lineHeight)
            if index == lines.count - 1 { height += TableGrid.addSize + 4 }
            let style = tableLineStyle.mutableCopy() as! NSMutableParagraphStyle
            style.minimumLineHeight = height
            style.maximumLineHeight = height
            if index == 0 { style.paragraphSpacingBefore = TableGrid.spaceAbove }
            storage.addAttribute(.paragraphStyle, value: style, range: line)
        }
        // In a quote or a callout, its bar goes on down beside the table.
        if !quote.isEmpty {
            let bar = isInCallout(lineAt: block.location, in: ns) ? "callout" : "quote"
            var location = block.location
            while location < NSMaxRange(block) {
                let line = ns.lineRange(for: NSRange(location: location, length: 0))
                if ns.character(at: line.location) == 62 /* > */ {
                    storage.addAttribute(.markdownDecoration, value: bar, range: NSRange(location: line.location, length: 1))
                }
                location = NSMaxRange(line)
            }
        }
        storage.addAttribute(.markdownTable, value: MarkdownTable(), range: block)
    }

    /// A line of a table's Markdown: as good as no height.
    private static let tableLineStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 0.01
        style.maximumLineHeight = 0.01
        style.lineBreakMode = .byClipping
        return style
    }()

    /// The room a task's box takes before its text.
    static var taskMarkerWidth: CGFloat { (bodyFont.pointSize * 1.27).rounded() }

    /// The marker of a list item without its indent: `-` or `- [ ]`.
    private static func markerRange(_ range: NSRange, in string: String) -> NSRange {
        let marker = (string as NSString).substring(with: range)
        let indent = marker.prefix { $0 == " " || $0 == "\t" }.utf16.count
        let trimmed = marker.trimmingCharacters(in: .whitespaces)
        let length = trimmed.hasSuffix("]") ? (trimmed as NSString).length : 1
        return NSRange(location: range.location + indent, length: length)
    }

    /// What is laid out for the page's width, to style again with it
    /// rather than the whole note: the lines with images, when `images`
    /// show, the tables and the diagrams.
    static func linesFittingTheWidth(in storage: NSTextStorage, images: Bool) -> [NSRange] {
        let scan = MarkdownScan.of(storage)
        let text = storage.string as NSString
        let all = NSRange(location: 0, length: text.length)
        var ranges: [NSRange] = []
        for (key, mark) in [(NSAttributedString.Key.markdownTable, MarkdownScan.Needle.pipe), (.markdownDiagram, .mermaid)] where scan.contains(mark) {
            storage.enumerateAttribute(key, in: all) { value, range, _ in
                if value != nil { ranges.append(text.lineRange(for: range)) }
            }
        }
        // Every image's line, sized or not yet.
        var rest = images ? all : NSRange()
        while rest.length > 0 {
            let found = text.range(of: "![", options: .literal, range: rest)
            guard found.location != NSNotFound else { break }
            let line = text.lineRange(for: found)
            ranges.append(line)
            rest = NSRange(location: NSMaxRange(line), length: text.length - NSMaxRange(line))
        }
        return ranges
    }

    // MARK: Links

    static let linkScheme = "agate-link"

    /// Whether a link written in a note opens when clicked: web pages and
    /// mail only. A note may come from anyone, and a file, a shared folder
    /// on the network or another app's link must not open from one click.
    /// The attribute a link's address is kept in: AppKit's own on the
    /// Mac, which opens it on click; one of Agate's on the iPhone, where
    /// UIKit's would take over the tap and color, and the text view opens
    /// it on a tap itself.
    #if os(macOS)
    static let linkKey = NSAttributedString.Key.link
    #else
    static let linkKey = NSAttributedString.Key("Agate.link")
    #endif

    // MARK: Footnotes

    static let footnoteScheme = "agate-footnote"

    /// A link inside the note, which carries `path` whatever it holds.
    private static func url(_ scheme: String, _ path: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.path = path
        return components.url
    }

    private static func path(of url: URL, _ scheme: String) -> String? {
        url.scheme == scheme ? URLComponents(url: url, resolvingAgainstBaseURL: false)?.path : nil
    }

    /// Where a footnote link clicked at `location` goes: from a reference
    /// to its note, from a note to the first reference. Nil for any other
    /// link, or a footnote with nowhere to go.
    static func footnoteJump(for url: URL, at location: Int, in text: NSString) -> NSRange? {
        guard let marker = path(of: url, footnoteScheme), !marker.isEmpty else { return nil }
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        let isNote = text.substring(with: line).hasPrefix(marker + ":")
        var target: NSRange?
        var from = 0
        while from < text.length, target == nil {
            let found = text.range(of: marker, options: .literal, range: NSRange(location: from, length: text.length - from))
            guard found.location != NSNotFound else { break }
            from = NSMaxRange(found)
            let start = text.lineRange(for: found).location
            let foundIsNote = found.location == start && NSMaxRange(found) < text.length
                && text.character(at: NSMaxRange(found)) == 58 /* : */
            if foundIsNote != isNote { target = found }
        }
        return target
    }

    static func opensOnClick(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http" || scheme == "mailto"
    }

    static func linkURL(for inner: String) -> URL? {
        url(linkScheme, inner)
    }

    /// The text inside `[[…]]` that a link URL carries.
    static func linkTarget(from url: URL) -> String? {
        path(of: url, linkScheme)
    }

    /// Where `[[` completion applies: from just after an unclosed `[[` on
    /// the caret's line up to the caret.
    static func openLinkRange(in text: NSString, caret: Int) -> NSRange? {
        guard caret <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: caret - line.location)) as NSString
        let open = before.range(of: "[[", options: .backwards)
        guard open.location != NSNotFound else { return nil }
        let start = open.location + 2
        let typed = before.substring(from: start)
        guard !typed.contains("]") else { return nil }
        return NSRange(location: line.location + start, length: caret - line.location - start)
    }

    /// The marker to repeat on the next line, or nil when the line is not a
    /// list item.
    static func continuationPrefix(for line: String) -> String? {
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)
        if let match = task.firstMatch(in: line, range: range) {
            let marker = ns.substring(with: match.range(at: 1))
            return marker.replacingOccurrences(of: "[x]", with: "[ ]").replacingOccurrences(of: "[X]", with: "[ ]")
        }
        if let match = quote.firstMatch(in: line, range: range), match.range(at: 1).location == 0 {
            return ns.substring(with: match.range(at: 1)).hasSuffix(" ") ? "> " : ">"
        }
        if let match = bullet.firstMatch(in: line, range: range) {
            let marker = ns.substring(with: match.range(at: 1))
            let trimmed = marker.trimmingCharacters(in: .whitespaces)
            if let number = Int(trimmed.dropLast()) {
                let indent = marker.prefix { $0 == " " || $0 == "\t" }
                return "\(indent)\(number + 1)\(trimmed.last!) "
            }
            return marker
        }
        return nil
    }

    // MARK: Images

    private static let imageSource = try! NSRegularExpression(pattern: "!\\[[^\\]\\n]*\\]\\(([^)\\n]+)\\)|!\\[\\[([^\\]\\n]+)\\]\\]")

    /// The source of the image whose link starts at `location`.
    static func sourceOfImage(at location: Int, in text: NSString) -> String? {
        let rest = NSRange(location: location, length: min(text.length - location, 2000))
        guard let match = imageSource.firstMatch(in: text as String, options: .anchored, range: rest) else { return nil }
        let group = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        return text.substring(with: group)
    }

    /// The width written after a bar, as Obsidian's `![[photo.png|300]]`,
    /// and the source without it.
    static func imageWidth(in source: String) -> (name: String, width: CGFloat?) {
        let parts = source.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let width = parts.count > 1 ? parts[1].split(separator: "x").first.flatMap { Double($0) } : nil
        return (parts.first ?? source, width.map { CGFloat($0) })
    }

    /// The size an image shows at in a column `width` wide.
    static func imageSize(_ size: CGSize, wanted: CGFloat?, width: CGFloat) -> CGSize? {
        guard size.width > 0, size.height > 0 else { return nil }
        let maxWidth = min(width, wanted ?? 640)
        let maxHeight: CGFloat = wanted == nil ? 420 : .greatestFiniteMagnitude
        let scale = min(1, maxWidth / size.width, maxHeight / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// Math as it is drawn: in its line, or a block of its own, centered.
@MainActor
final class MathBlock: NSObject {
    let text: NSAttributedString
    let isBlock: Bool

    init(text: NSAttributedString, isBlock: Bool) {
        self.text = text
        self.isBlock = isBlock
    }
}

/// Marks the Markdown of one table of a note, all of it: the text keeps
/// it on the table's characters as they move, so the table is found where
/// it is now, whatever was typed above it.
final class MarkdownTable: NSObject {
    private static let quoteMarks = try! NSRegularExpression(pattern: "^(?:[ ]{0,3}>[ ]?)+")

    /// The `> ` a line starts with in a quote or a callout, or "".
    static func quote(of line: String) -> String {
        let ns = line as NSString
        guard line.contains(">"),
              let match = quoteMarks.firstMatch(in: line, range: NSRange(location: 0, length: min(ns.length, 40))) else { return "" }
        return ns.substring(with: match.range)
    }

    /// A table's cells and the `> ` its lines start with.
    static func read(_ markdown: String) -> (table: MarkdownTableText, quote: String)? {
        let quote = quote(of: markdown)
        let inner = quote.isEmpty ? markdown : markdown.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasPrefix(quote) ? String($0.dropFirst(quote.count)) : String($0) }
            .joined(separator: "\n")
        return MarkdownTableText(markdown: inner).map { ($0, quote) }
    }

    /// A table's Markdown, each line starting with `quote`.
    static func markdown(of table: MarkdownTableText, quote: String) -> String {
        guard !quote.isEmpty else { return table.markdown }
        return table.markdown.split(separator: "\n", omittingEmptySubsequences: false).map { quote + $0 }.joined(separator: "\n")
    }

    /// The line of dashes under a table's header, `| --- | :-: |` or
    /// `|-|-|`, with a cell for each of the header's.
    static func isSeparator(_ line: String, under header: String) -> Bool {
        MarkdownTableText.isSeparator(line)
            && MarkdownTableText.cells(of: line).count == MarkdownTableText.cells(of: header).count
    }
}

/// Marks one fenced code block, all of it: object identity keeps two
/// neighboring blocks separate, and `leadingInset` leaves room for a quote
/// bar on its left.
final class MarkdownCodeBlock: NSObject {
    let leadingInset: CGFloat

    init(leadingInset: CGFloat) {
        self.leadingInset = leadingInset
    }
}

extension NSAttributedString.Key {
    /// What the text view draws over a list marker or a `---` line:
    /// "bullet", "todo", "done", "quote" or "rule".
    static let markdownDecoration = NSAttributedString.Key("AgateMarkdownDecoration")
    /// The image drawn under the line, on the first character of its link.
    static let markdownImage = NSAttributedString.Key("AgateMarkdownImage")
    /// Math drawn over its hidden LaTeX, on its first character.
    static let markdownMath = NSAttributedString.Key("AgateMarkdownMath")
    /// The table drawn over its hidden Markdown, on all of it.
    static let markdownTable = NSAttributedString.Key("AgateMarkdownTable")
    /// Syntax VoiceOver does not read: hidden off the line being edited,
    /// or drawn over (`MarkdownSpeech`).
    static let markdownHidden = NSAttributedString.Key("AgateMarkdownHidden")
    /// What VoiceOver reads in place of a construct drawn over its
    /// Markdown, a box or a table: on its first character.
    static let markdownSpoken = NSAttributedString.Key("AgateMarkdownSpoken")
    /// A heading or `<details>` line that folds (`MarkdownFolds.Kind`), on
    /// its first character.
    static let markdownFoldable = NSAttributedString.Key("AgateMarkdownFoldable")
    /// Whether the reader folded the line it is on (`MarkdownFolds`).
    static let markdownFolded = NSAttributedString.Key("AgateMarkdownFolded")
    /// A line folded away, which TextKit leaves out of the layout.
    static let markdownFoldedAway = NSAttributedString.Key("AgateMarkdownFoldedAway")
    /// A ```mermaid block showing its diagram, over all of it: its source.
    static let markdownDiagram = NSAttributedString.Key("AgateMarkdownDiagram")
    /// A fenced code block drawn on a rounded card, over all of it
    /// (`MarkdownCodeBlock`).
    static let markdownCodeBlock = NSAttributedString.Key("AgateMarkdownCodeBlock")
}
