import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

/// A native text view that edits Markdown and styles it as you type:
/// headings, emphasis, lists, tasks, quotes, code, tables, images and
/// [[links]]. Typing "/" opens a menu of blocks, and selected text gets a
/// bar to format it, for those who do not write Markdown.
struct MarkdownEditor: NSViewRepresentable {
    /// The note edited. Another one shows in the same text view, from its
    /// start, and what was typed in the one before leaves Undo. Its text
    /// is read without SwiftUI noticing, and changes made elsewhere come
    /// through `NoteDocument.watchText`: a key typed writes the note
    /// without making SwiftUI lay out the note's views again (H1 in
    /// docs/perf/HOTSPOTS.md).
    let document: NoteDocument
    var horizontalInset: CGFloat = 28
    /// Above the text, scrolling with it: the note's properties.
    var header: AnyView?
    /// What `header` is made from. The header is given to its hosting view
    /// again only when this changes, not at each key typed: replacing it
    /// laid out and measured the properties at every key (H1 in
    /// docs/perf/HOTSPOTS.md). Nil gives it again at each update.
    var headerKey: AnyHashable?
    /// How far the text has scrolled, from the top of the header, and where
    /// the text's top is in the editor, lower under the find bar.
    var onScroll: ((_ offset: CGFloat, _ top: CGFloat) -> Void)?
    /// Called with the text inside a clicked `[[link]]`.
    var openLink: (String) -> Void = { _ in }
    /// Note titles for `[[` completion.
    var completions: (String) -> [String] = { _ in [] }
    /// Saves a pasted image and returns the Markdown to insert, or nil to
    /// paste normally.
    var saveImage: ((Data, String) -> String?)?
    /// The folder image paths in the note start from: the note's base.
    /// Nil shows no images, as in a locked note.
    var imageBase: URL?
    /// The file or web address an image source names, found as an Image
    /// field's value is: in the base, its `.assets/`, or anywhere in the
    /// vault by name.
    var resolveImage: ((String) -> URL?)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = MarkdownTextView(usingTextLayoutManager: true)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        // ⌘F finds in the note, ⌥⌘F replaces, in the bar over the text.
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.textInset = NSSize(width: horizontalInset, height: 12)
        textView.setHeader(header)
        textView.typingAttributes = MarkdownStyler.baseAttributes
        textView.linkTextAttributes = Self.linkAttributes
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        // Set before it is styled whole below: the caret moving there
        // styled the note once more (H2 in docs/perf/HOTSPOTS.md).
        context.coordinator.isReplacing = true
        textView.string = document.untrackedText
        context.coordinator.isReplacing = false
        textView.saveImage = saveImage
        textView.onScroll = onScroll
        textView.resolveImage = resolveImage
        textView.imageBase = imageBase
        textView.folds.attach(to: textView.textContentStorage)
        MarkdownStyler.style(textView)
        textView.setUpAccessibility()
        Carets.paint(textView)
        context.coordinator.textView = textView
        context.coordinator.show(document)
        context.coordinator.headerKey = header == nil ? nil : headerKey
        context.coordinator.activeLine = MarkdownStyler.activeLine(of: textView)

        let scrollView = EditorScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.quietScrollers()
        if context.environment.isNotePanel {
            // Clear of the card's rounded corner, which cut its end.
            scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 16, right: 3)
        }
        return scrollView
    }

    /// Link appearance for `NSTextView`: the same as the styler's, the
    /// accent with a lighter underline in every color, Ink included.
    static var linkAttributes: [NSAttributedString.Key: Any] {
        MarkdownStyler.linkAttributes.merging([.cursor: NSCursor.pointingHand]) { $1 }
    }

    /// The space offered, taken whole, and a small size when none is:
    /// the editor fills its frame. Otherwise SwiftUI asks Auto Layout for
    /// the scroll view's size through the text view and every table in
    /// it, each time TextKit adds a line view at a key typed (H1 in
    /// docs/perf/HOTSPOTS.md). Returning nil for an open proposal, as
    /// first tried, left that in place.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        proposal.filled
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? MarkdownTextView else { return }
        textView.saveImage = saveImage
        textView.onScroll = onScroll
        textView.resolveImage = resolveImage
        if textView.imageBase != imageBase {
            textView.imageBase = imageBase
            // Another note is styled as it replaces this one, below:
            // styling the one leaving cost as much as a long note.
            if document === context.coordinator.document { MarkdownStyler.style(textView) }
        }
        context.coordinator.openLink = openLink
        context.coordinator.completions = completions
        textView.textInset = NSSize(width: horizontalInset, height: 12)
        let shownKey = header == nil ? nil : headerKey
        if headerKey == nil || shownKey != context.coordinator.headerKey {
            textView.setHeader(header)
            context.coordinator.headerKey = shownKey
        }
        // Another note: its text replaces the one shown.
        if document !== context.coordinator.document {
            context.coordinator.show(document)
            context.coordinator.replaceText(with: document.untrackedText, isOtherNote: true)
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.show(nil)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        /// The note shown, which is told of each key typed.
        private(set) var document: NoteDocument?
        weak var textView: MarkdownTextView?
        /// The `headerKey` of the header shown, nil for none.
        var headerKey: AnyHashable?
        let undoManager = EditorUndoManager()
        /// True while the text is replaced, which styles it all at once.
        var isReplacing = false
        var openLink: (String) -> Void = { _ in }
        var completions: (String) -> [String] = { _ in [] }
        /// The caret's line, last styled with its syntax visible.
        var activeLine = NSRange(location: 0, length: 0)
        /// Where the caret was, to step over a table the way it moved.
        private var lastCaret = 0
        /// Where the text being typed or pasted lands, to restyle only there.
        private var editedRange: NSRange?
        /// Whether the last change was a "/" typed, which opens the menu.
        private var typedSlash = false
        /// True while a change is styled: the selection moves as the text
        /// does, and styling it once is enough.
        private var isStyling = false

        override init() {}

        /// Shows `document`'s text as it changes elsewhere: a reload, a
        /// merge, or another editor showing the same note. Nil stops.
        func show(_ next: NoteDocument?) {
            guard next !== document else { return }
            document?.stopWatchingText(self)
            document = next
            next?.watchText(self) { [weak self] text in
                guard let self, let textView = self.textView, textView.string != text else { return }
                self.replaceText(with: text, isOtherNote: false)
            }
        }

        /// Replaces the text shown with `text`, from elsewhere or another
        /// note's.
        func replaceText(with text: String, isOtherNote: Bool) {
            guard let textView else { return }
            let length = (text as NSString).length
            // Text that came from elsewhere (a merge, links rewritten): the
            // caret follows the text it was in, moved by what changed before
            // it, rather than stay at the same count of characters.
            let old = textView.string as NSString
            let new = text as NSString
            var prefix = 0
            let shortest = min(old.length, new.length)
            while prefix < shortest, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
            let delta = new.length - old.length
            let selection = isOtherNote ? [NSValue(range: NSRange(location: 0, length: 0))] : textView.selectedRanges.map { value in
                let location = value.rangeValue.location
                let moved = location > prefix ? max(prefix, location + delta) : location
                return NSValue(range: NSRange(location: min(max(moved, 0), length), length: 0))
            }
            textView.slashMenu.close()
            textView.formatBar.hide()
            // Undo steps were made on the text as it was: replayed on this
            // one, they would change the wrong places.
            textView.breakUndoCoalescing()
            undoManager.removeAllActions()
            isReplacing = true
            textView.string = text
            textView.selectedRanges = selection
            isReplacing = false
            MarkdownStyler.style(textView)
            activeLine = MarkdownStyler.activeLine(of: textView)
            if isOtherNote { textView.scroll(.zero) }
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undoManager.window = view.window?.undoManager
            return undoManager
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
            let edit = NSRange(location: range.location, length: (text ?? "" as String).utf16.count)
            editedRange = editedRange.map { NSUnionRange($0, edit) } ?? edit
            // The facts kept about the whole note follow this edit from
            // the text around it, not from the whole note again.
            if let text, let storage = textView.textStorage { MarkdownScan.of(storage).willEdit(range, replacement: text) }
            typedSlash = text == "/" && range.length == 0 && textView.undoManager?.isUndoing != true
            return true
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let textView = textView as? MarkdownTextView else { return false }
            if textView.slashMenu.handle(selector) { return true }
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                return MarkdownFormat.indent(outdent: false, in: textView)
            case #selector(NSResponder.insertBacktab(_:)):
                return MarkdownFormat.indent(outdent: true, in: textView)
            case #selector(NSResponder.deleteBackward(_:)):
                return textView.deleteListMarker()
            default:
                return false
            }
        }

        /// The caret never lands inside a list marker drawn as a dot or a
        /// box: it goes after it.
        func textView(
            _ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange
        ) -> NSRange {
            guard new.length == 0, !MarkdownSource.shared.isShown,
                  let marker = MarkdownTextView.drawnMarker(at: new.location, in: textView.string as NSString),
                  new.location > marker.location, new.location < NSMaxRange(marker)
            else { return new }
            return NSRange(location: new.location < old.location ? marker.location : NSMaxRange(marker), length: 0)
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? MarkdownTextView else { return }
            // Without a known edit (undo, for one), the whole note is restyled.
            let newLine = MarkdownStyler.activeLine(of: textView)
            isStyling = true
            MarkdownStyler.style(textView, lines: editedRange.map { [$0, activeLine, newLine] })
            isStyling = false
            editedRange = nil
            activeLine = newLine
            textView.updateTaskAction()
            // The note reads the text only when it needs it, to write it
            // or show it in another editor: copying a long note at each
            // key took a sixth of the key's time. The copy is in Swift's
            // own form: the text view's is read through Objective-C, and
            // comparing it walks it character by character.
            document?.typed(by: self) { [textView] in
                var copy = textView.string
                copy.makeContiguousUTF8()
                return copy
            }
            // "/" at the start of a line or after a space opens the menu.
            let slash = textView.selectedRange().location - 1
            if typedSlash, slash >= 0 {
                let string = textView.string as NSString
                let before = slash == 0 ? "\n" : string.substring(with: NSRange(location: slash - 1, length: 1))
                if before == "\n" || before == " " || before == "\t" { textView.slashMenu.open(at: slash) }
            } else {
                textView.slashMenu.update()
            }
            typedSlash = false
            // Typing "[[" opens the list of notes to link to.
            let caret = textView.selectedRange().location
            let string = textView.string as NSString
            if !textView.isCompleting, caret >= 2,
               string.substring(with: NSRange(location: caret - 2, length: 2)) == "[[" {
                textView.complete(nil)
            }
        }

        /// A [[link]] opens its note; a web or mail link opens in its app.
        /// Nothing else opens, whatever the text view would do with it.
        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = link as? URL else { return true }
            if let jump = MarkdownStyler.footnoteJump(for: url, at: charIndex, in: textView.string as NSString) {
                textView.setSelectedRange(NSRange(location: jump.location, length: 0))
                textView.scrollRangeToVisible(jump)
                textView.showFindIndicator(for: jump)
            } else if let target = MarkdownStyler.linkTarget(from: url) {
                openLink(target)
            } else if MarkdownStyler.opensOnClick(url) {
                NSWorkspace.shared.open(url)
            }
            return true
        }

        func textView(
            _ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
            indexOfSelectedItem index: UnsafeMutablePointer<Int>?
        ) -> [String] {
            let string = textView.string as NSString
            guard let range = MarkdownStyler.openLinkRange(in: string, caret: NSMaxRange(charRange)),
                  range.location == charRange.location
            else { return words }
            index?.pointee = -1
            return completions(string.substring(with: charRange))
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isReplacing, let textView = notification.object as? MarkdownTextView else { return }
            textView.slashMenu.update()
            // While the mouse is down, the bar waits for the selection to end.
            if NSEvent.pressedMouseButtons == 0 { textView.formatBar.update() } else { textView.formatBar.hide() }
            // Moving within a line changes nothing; moving to another line
            // shows its syntax and hides the previous one's.
            // A table's Markdown is edited in its editor, never as text.
            let caret = textView.selectedRange()
            defer { lastCaret = textView.selectedRange().location }
            if let storage = textView.textStorage,
               let outside = TableEditorModel.caretOutsideTables(caret, previous: lastCaret, in: storage) {
                textView.setSelectedRange(outside)
                return
            }
            // A key typed makes the line longer, not another line: the
            // change itself restyles it.
            let line = MarkdownStyler.activeLine(of: textView)
            guard line.location != activeLine.location, !isStyling else { return }
            MarkdownStyler.style(textView, lines: [activeLine, line])
            activeLine = line
            textView.updateTaskAction()
        }
    }
}

/// The editor's scroll view. While keys are typed in the benchmark, it
/// tells who asks it for a new size or layout (`ChangeLog`).
final class EditorScrollView: NSScrollView {
    #if DEBUG || SCRIPTED_RUNS
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        ChangeLog.layoutAsked(of: "EditorScrollView", "invalidateIntrinsicContentSize")
    }

    override var needsLayout: Bool {
        get { super.needsLayout }
        set {
            super.needsLayout = newValue
            if newValue { ChangeLog.layoutAsked(of: "EditorScrollView", "needsLayout") }
        }
    }

    override var needsUpdateConstraints: Bool {
        get { super.needsUpdateConstraints }
        set {
            super.needsUpdateConstraints = newValue
            if newValue { ChangeLog.layoutAsked(of: "EditorScrollView", "needsUpdateConstraints") }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { ChangeLog.layoutAsked(of: "EditorScrollView", "setFrameSize") }
        super.setFrameSize(newSize)
    }

    override func layout() {
        ChangeLog.layoutAsked(of: "EditorScrollView", "layout")
        super.layout()
    }

    override var fittingSize: NSSize {
        ChangeLog.layoutAsked(of: "EditorScrollView", "fittingSize")
        return super.fittingSize
    }
    #endif
}

/// Continues lists and tasks when Return is pressed, like most Markdown
/// editors: "- " stays "- ", "1." becomes "2.", an empty item ends the list.
final class MarkdownTextView: NSTextView {
    #if DEBUG || SCRIPTED_RUNS
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        ChangeLog.layoutAsked(of: "MarkdownTextView", "invalidateIntrinsicContentSize")
    }

    override var needsUpdateConstraints: Bool {
        get { super.needsUpdateConstraints }
        set {
            super.needsUpdateConstraints = newValue
            if newValue { ChangeLog.layoutAsked(of: "MarkdownTextView", "needsUpdateConstraints") }
        }
    }

    override var needsLayout: Bool {
        get { super.needsLayout }
        set {
            super.needsLayout = newValue
            if newValue { ChangeLog.layoutAsked(of: "MarkdownTextView", "needsLayout") }
        }
    }
    #endif

    /// True while the completion list inserts its partial matches, so they
    /// do not open the list again.
    private(set) var isCompleting = false
    /// Sections and `<details>` folded away.
    let folds = MarkdownFolds()
    /// The heading under the pointer, whose chevron shows.
    private var hoveredFold: Int?
    var saveImage: ((Data, String) -> String?)?
    var imageBase: URL? {
        didSet { if imageBase != oldValue { images.removeAll() } }
    }
    var resolveImage: ((String) -> URL?)?
    var onScroll: ((_ offset: CGFloat, _ top: CGFloat) -> Void)?
    private(set) lazy var slashMenu = SlashMenu(textView: self)
    private(set) lazy var formatBar = FormatBar(textView: self)
    /// Images loaded, by the source written in the note.
    private var images: [String: NSImage] = [:]
    /// Web images being downloaded, by source.
    private var loadingImages: Set<String> = []
    private var isWatching = false
    /// The scroll view's clip view, whose scrolling is followed.
    private weak var followedClip: NSClipView?

    // MARK: Header

    /// The space around the text, the header aside.
    var textInset = NSSize(width: 28, height: 12) {
        didSet { if textInset != oldValue { layoutHeader() } }
    }
    private lazy var header: ScrollingHeader = {
        let header = ScrollingHeader()
        header.onHeight = { [weak self] in self?.layoutHeader() }
        return header
    }()
    private var headerHeight: CGFloat { header.view.superview === self ? header.height : 0 }

    /// Shows `content` above the text, or nothing.
    func setHeader(_ content: AnyView?) {
        if let content {
            header.show(content)
            if header.view.superview !== self { addSubview(header.view) }
        } else if header.view.superview === self {
            header.view.removeFromSuperview()
        }
        layoutHeader()
    }

    /// Places the header at the top and the text under it.
    private func layoutHeader() {
        if header.view.superview === self { header.measure(width: bounds.width) }
        header.view.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(1, headerHeight))
        let inset = NSSize(width: textInset.width, height: textInset.height + headerHeight)
        if textContainerInset != inset {
            textContainerInset = inset
            // TextKit keeps the lines drawn where they were until it lays
            // them out again: as the header grows or shrinks on its own,
            // as when hidden properties show, outside a window layout.
            textLayoutManager?.textViewportLayoutController.layoutViewport()
            // The text moved: the tables' editors move with it.
            layoutTables()
        }
    }

    private func isOverHeader(_ event: NSEvent) -> Bool {
        header.view.superview === self && header.view.frame.contains(convert(event.locationInWindow, from: nil))
    }

    // MARK: Keys

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        var handled = true
        switch (flags, key) {
        case ([.command], "b"): MarkdownFormat.toggle(.bold, in: self)
        case ([.command], "i"): MarkdownFormat.toggle(.italic, in: self)
        case ([.command], "e"): MarkdownFormat.toggle(.code, in: self)
        case ([.command, .shift], "x"): MarkdownFormat.toggle(.strikethrough, in: self)
        case ([.command, .shift], "m"): MarkdownFormat.toggle(.highlight, in: self)
        case ([.command], "f"): find(.showFindInterface)
        case ([.command, .option], "f"): find(.showReplaceInterface)
        case ([.command], "g"): find(.nextMatch)
        case ([.command, .shift], "g"): find(.previousMatch)
        // ⌘+ is the View menu's; ⌘= is the same key without Shift.
        case ([.command], "="): EditorTextSize.shared.grow()
        case ([.command, .shift], "o"): showOutline(nil)
        // As in Notion: ⌥⌘0 text, ⌥⌘1 to 3 headings, ⌥⌘4 to-do,
        // ⌥⌘5 bullets, ⌥⌘6 numbers.
        case ([.command, .option], _):
            let blocks: [Character: MarkdownFormat.Block] = [
                "0": .text, "1": .heading1, "2": .heading2, "3": .heading3, "4": .task, "5": .bullet, "6": .numbered,
            ]
            let digit = event.keyCode == 29 ? "0" : Character(event.characters(byApplyingModifiers: []) ?? " ")
            guard let block = blocks[digit] else { handled = false; break }
            MarkdownFormat.set(block, in: self)
        default:
            handled = false
        }
        if handled {
            formatBar.update()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Runs a step of the find bar, as its menu items do.
    private func find(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = action.rawValue
        performTextFinderAction(item)
    }

    /// Backspace just after a list marker or a heading's "#" removes it, as
    /// in Notion: an indented item moves left first.
    func deleteListMarker() -> Bool {
        let selection = selectedRange()
        guard selection.length == 0 else { return false }
        let text = string as NSString
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: selection.location - line.location))
        guard let match = Self.markerPattern.firstMatch(in: before, range: NSRange(location: 0, length: (before as NSString).length)),
              match.range.length == (before as NSString).length
        else { return false }
        if match.range(at: 1).length > 0, MarkdownFormat.indent(outdent: true, in: self) { return true }
        MarkdownFormat.replace([(NSRange(location: line.location + match.range(at: 1).length, length: match.range(at: 2).length), "")],
                               in: self, select: NSRange(location: line.location + match.range(at: 1).length, length: 0))
        return true
    }

    private static let markerPattern = try! NSRegularExpression(
        pattern: "^([ \\t]*)(#{1,6} |> ?|[-*+] \\[[ xX]\\] |[-*+] |\\d+[.)] )$")
    private static let drawnPattern = try! NSRegularExpression(pattern: "^[ \\t]*([-*+] \\[[ xX]\\] |[-*+] )")

    /// The marker drawn as a box or a dot on the line at `location`, with
    /// the space after it.
    static func drawnMarker(at location: Int, in text: NSString) -> NSRange? {
        guard location <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        let string = text.substring(with: line)
        guard let match = drawnPattern.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length))
        else { return nil }
        return NSRange(location: line.location + match.range(at: 1).location, length: match.range(at: 1).length)
    }

    // MARK: Pointer

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let task = taskBox(at: point) {
            toggleTask(at: task)
            return
        }
        if let owner = foldChevron(at: point) {
            toggleFold(owner, folded: nil)
            return
        }
        formatBar.hide()
        super.mouseDown(with: event)
        // The mouse is up: the selection made shows its bar.
        formatBar.update()
    }

    /// Over the bar or the "/" menu, the text's I-beam gives way to the
    /// arrow.
    private func isOverOverlay(_ event: NSEvent) -> Bool {
        guard let scrollView = enclosingScrollView else { return false }
        let point = scrollView.convert(event.locationInWindow, from: nil)
        return scrollView.subviews.contains { $0 is EditorOverlay && $0.frame.contains(point) }
    }

    override func mouseMoved(with event: NSEvent) {
        updateHoveredFold(convert(event.locationInWindow, from: nil))
        if isOverOverlay(event) || isOverHeader(event) {
            NSCursor.arrow.set()
            return
        }
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        updateHoveredFold(nil)
    }

    override func cursorUpdate(with event: NSEvent) {
        if isOverOverlay(event) || isOverHeader(event) {
            NSCursor.arrow.set()
            return
        }
        super.cursorUpdate(with: event)
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            slashMenu.close()
            formatBar.hide()
        }
        return resigned
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        if !isWatching {
            isWatching = true
            center.addObserver(self, selector: #selector(textSizeChanged), name: EditorTextSize.didChange, object: nil)
            center.addObserver(self, selector: #selector(codeHighlighted), name: CodeHighlighter.didHighlight, object: nil)
            center.addObserver(self, selector: #selector(codeHighlighted), name: MermaidDiagrams.didRender, object: nil)
            center.addObserver(self, selector: #selector(sourceShownOrHidden), name: MarkdownSource.didChange, object: nil)
        }
        guard let clipView = enclosingScrollView?.contentView, clipView !== followedClip else { return }
        followedClip = clipView
        clipView.postsBoundsChangedNotifications = true
        center.addObserver(self, selector: #selector(textScrolled), name: NSView.boundsDidChangeNotification, object: clipView)
    }

    @objc private func textScrolled() {
        if let onScroll, let clip = followedClip { onScroll(clip.bounds.minY, clip.frame.minY) }
        slashMenu.close()
        formatBar.update()
        layoutWaitingTables()
    }

    /// The `[ ]` of the task whose box is at `point`.
    private func taskBox(at point: NSPoint) -> NSRange? {
        guard let storage = textStorage else { return nil }
        let index = characterIndexForInsertion(at: point)
        let text = storage.string as NSString
        guard text.length > 0 else { return nil }
        let line = text.lineRange(for: NSRange(location: min(index, text.length - 1), length: 0))
        var found: NSRange?
        storage.enumerateAttribute(.markdownDecoration, in: line) { value, range, stop in
            guard let kind = value as? String, kind == "todo" || kind == "done",
                  let box = decorator(storage).boxRect(for: range), box.insetBy(dx: -4, dy: -4).contains(point) else { return }
            found = range
            stop.pointee = true
        }
        return found
    }

    private func toggleTask(at marker: NSRange) {
        let text = string as NSString
        let box = text.range(of: "[", options: [], range: marker)
        guard box.location != NSNotFound else { return }
        let state = NSRange(location: box.location + 1, length: 1)
        let done = text.substring(with: state).lowercased() == "x"
        let selection = selectedRange()
        MarkdownFormat.replace([(state, done ? " " : "x")], in: self, select: selection)
    }

    // MARK: Text size

    /// The fonts changed: the note is styled again, its tables laid out
    /// again in the new size.
    @objc private func textSizeChanged() {
        tableLayouts.removeAll()
        MarkdownStyler.style(self)
    }

    @objc private func sourceShownOrHidden() {
        MarkdownStyler.style(self)
    }

    // MARK: Outline

    /// View › Go to Heading (⇧⌘O): the note's headings in a menu at the
    /// caret, each indented by its level; one picked takes the caret there.
    @objc func showOutline(_ sender: Any?) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let text = string as NSString
        for stop in MarkdownSpeech.stops(.headings, in: text) {
            let line = text.lineRange(for: NSRange(location: stop.range.location, length: 0))
            let level = text.substring(with: line).prefix { $0 == "#" }.count
            let item = NSMenuItem(title: text.substring(with: stop.range), action: #selector(goToHeading(_:)), keyEquivalent: "")
            item.target = self
            item.indentationLevel = max(0, level - 1)
            item.representedObject = stop.range.location
            menu.addItem(item)
        }
        if menu.items.isEmpty {
            let item = NSMenuItem(title: String(localized: "No Headings"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        let caret = rect(for: NSRange(location: min(selectedRange().location, max(0, text.length - 1)), length: 1))
        let point = caret.map { NSPoint(x: max($0.minX, visibleRect.minX + textContainerInset.width), y: lineRect($0).maxY + 4) }
            ?? NSPoint(x: visibleRect.minX + textContainerInset.width, y: visibleRect.minY + 40)
        menu.popUp(positioning: nil, at: point, in: self)
    }

    @objc private func goToHeading(_ item: NSMenuItem) {
        guard let location = item.representedObject as? Int, location <= (string as NSString).length else { return }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: location, length: 0))
        scrollRangeToVisible(NSRange(location: location, length: 0))
    }

    // MARK: Folding

    /// View › Fold Section (⌥⌘←): the section the caret is in, or the
    /// `<details>` block on its line.
    @objc func foldSection(_ sender: Any?) {
        guard let storage = textStorage,
              let owner = folds.owner(at: selectedRange().location, in: storage, orSection: true) else { return NSSound.beep() }
        toggleFold(owner, folded: true)
    }

    /// View › Unfold Section (⌥⌘→).
    @objc func unfoldSection(_ sender: Any?) {
        guard let storage = textStorage,
              let owner = folds.owner(at: selectedRange().location, in: storage, orSection: true) else { return NSSound.beep() }
        toggleFold(owner, folded: false)
    }

    /// View › Unfold All (⌥⇧⌘→).
    @objc func unfoldAll(_ sender: Any?) {
        guard let storage = textStorage else { return }
        folds.unfoldAll(in: storage)
        foldsChanged()
    }

    private func toggleFold(_ owner: Int, folded: Bool?) {
        guard let storage = textStorage else { return }
        folds.setFolded(folded, owner, in: storage)
        // A caret folded away goes to the line it folds under: there, it
        // would open the fold again at the next key.
        if folds.isHidden(selectedRange().location, in: storage) {
            let line = (string as NSString).lineRange(for: NSRange(location: owner, length: 0))
            setSelectedRange(NSRange(location: owner, length: 0))
            scrollRangeToVisible(line)
        }
        foldsChanged()
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    private func foldsChanged() {
        needsDisplay = true
        layoutTables()
    }

    /// The fold whose chevron, in the margin, is at `point`.
    private func foldChevron(at point: NSPoint) -> Int? {
        guard let storage = textStorage, storage.length > 0, point.x < textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5),
              let owner = folds.chevronOwner(at: characterIndexForInsertion(at: point), in: storage) else { return nil }
        var marks = decorator(storage)
        marks.showsOpenChevron = { _ in true }
        guard let chevron = marks.chevron(at: owner), chevron.rect.insetBy(dx: -8, dy: -8).contains(point) else { return nil }
        return owner
    }

    /// Shows the chevron of the heading under the pointer.
    private func updateHoveredFold(_ point: NSPoint?) {
        var hovered: Int?
        if let point, let storage = textStorage, storage.length > 0 {
            hovered = folds.chevronOwner(at: characterIndexForInsertion(at: point), in: storage)
        }
        guard hovered != hoveredFold else { return }
        hoveredFold = hovered
        needsDisplay = true
    }

    /// A code block's colors are ready: the code blocks are styled again,
    /// not the whole note.
    @objc private func codeHighlighted() {
        // Several blocks are colored at once: styled again once for all.
        guard !isCodeStylePending else { return }
        isCodeStylePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isCodeStylePending = false
            let blocks = MarkdownStyler.codeBlocks(in: string as NSString)
            if !blocks.isEmpty { MarkdownStyler.style(self, lines: blocks) }
        }
    }

    private var isCodeStylePending = false

    // MARK: VoiceOver

    /// The rotors' searches, kept here: a rotor keeps its own weakly.
    private var rotors: [EditorRotor] = []
    private var hasTaskAction = false

    /// Headings, links and tables in VoiceOver's rotor, with to-dos.
    func setUpAccessibility() {
        guard rotors.isEmpty else { return }
        rotors = MarkdownSpeech.Rotor.allCases.map { EditorRotor($0, textView: self) }
        setAccessibilityCustomRotors(rotors.map(\.rotor))
    }

    /// The text as it reads, without the syntax hidden off the line being
    /// edited: VoiceOver reads "Dune", not "**Dune**", "To-do", not "- [ ]".
    override func accessibilityString(for range: NSRange) -> String? {
        guard let textStorage else { return super.accessibilityString(for: range) }
        return MarkdownSpeech.text(of: textStorage, in: range)
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        guard let textStorage else { return super.accessibilityAttributedString(for: range) }
        return NSAttributedString(string: MarkdownSpeech.text(of: textStorage, in: range))
    }

    /// On a to-do's line, VoiceOver's actions check or uncheck it. Only
    /// while VoiceOver runs.
    func updateTaskAction() {
        guard NSWorkspace.shared.isVoiceOverEnabled || hasTaskAction else { return }
        let isTask = MarkdownSpeech.taskState(onLineAt: selectedRange().location, in: string as NSString) != nil
        guard isTask != hasTaskAction else { return }
        hasTaskAction = isTask
        setAccessibilityCustomActions(isTask
            ? [NSAccessibilityCustomAction(name: Spoken.toggleTask, target: self, selector: #selector(toggleTaskAtCaret))] : [])
    }

    @objc private func toggleTaskAtCaret() -> Bool {
        let text = string as NSString
        guard let state = MarkdownSpeech.taskState(onLineAt: selectedRange().location, in: text) else { return false }
        MarkdownFormat.replace([(state, text.substring(with: state) == " " ? "x" : " ")], in: self, select: selectedRange())
        return true
    }

    // MARK: Images

    /// Finds an image in the note's base, at the width of the page, or at
    /// the width written after a bar, as Obsidian's `![[photo.png|300]]`.
    var imageLayout: MarkdownStyler.ImageLayout? {
        guard imageBase != nil else { return nil }
        let width = max(80, (textContainer?.size.width ?? 600) - 2 * (textContainer?.lineFragmentPadding ?? 5))
        return { [weak self] source in
            let (name, wanted) = MarkdownStyler.imageWidth(in: source)
            guard let self, let image = image(named: name) else { return nil }
            // Its pixels, as on the iPhone: a picture saved at 144 dpi
            // would otherwise show at half the width it has.
            let pixels = image.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
            let natural = pixels.map { $0.width > 0 && $0.height > 0 ? $0 : image.size } ?? image.size
            guard let size = MarkdownStyler.imageSize(natural, wanted: wanted, width: width) else { return nil }
            return (image, size)
        }
    }

    /// Whether a vault image is small enough to decode while the note is
    /// styled: under 1.5 MB, as every image Agate saves (ImageShrink).
    private static func decodesNow(_ url: URL) -> Bool {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size < 1_500_000
    }

    /// The image a source names, from the vault or the web. A web image
    /// shows once it is downloaded, which styles the text again.
    private func image(named name: String) -> NSImage? {
        if let cached = images[name] { return cached }
        guard let imageBase,
              let url = resolveImage?(name) ?? ImageSource.resolve(name, base: imageBase, vault: nil, byName: [:])
        else { return nil }
        // A small file is decoded right away, so the note opens at its
        // final layout; a large one (a photo saved as it came from a
        // camera) would hold the window for tens of milliseconds each,
        // and is decoded aside like a web image.
        if url.isFileURL, Self.decodesNow(url) {
            // At the page's size, not the photo's: a 12-megapixel one
            // takes 48 MB at full size.
            guard let loaded = CoverCache.shared.imageNow(url, maxPixel: Self.imagePixels) else { return nil }
            images[name] = loaded
            return loaded
        }
        if let cached = CoverCache.shared.cached(url, maxPixel: Self.imagePixels) {
            images[name] = cached
            return cached
        }
        guard !CoverCache.shared.hasFailed(url), loadingImages.insert(name).inserted else { return nil }
        Task { [weak self] in
            let image = await CoverCache.shared.load(url, maxPixel: Self.imagePixels)
            guard let self else { return }
            loadingImages.remove(name)
            if let image { images[name] = image }
            // One restyle once every image on its way is here, not one each.
            if loadingImages.isEmpty, !images.isEmpty { MarkdownStyler.style(self) }
        }
        return nil
    }

    /// Images are decoded no larger: twice the widest page.
    private static let imagePixels = 1600

    /// Picks an image file, copies it into the base and links it.
    func chooseImage() {
        guard let saveImage, let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url, let data = try? Data(contentsOf: url),
                  let markdown = saveImage(data, url.pathExtension.lowercased()) else { return }
            insertText(markdown, replacementRange: selectedRange())
        }
    }

    // MARK: Tables

    /// One view per table of the note, in order, over its hidden Markdown,
    /// each with the Markdown it was last given, so a table that did not
    /// change is not read again at every key typed elsewhere, and where
    /// its Markdown started when last placed.
    private var tableViews: [(view: TableBlockView, markdown: String, location: Int)] = []
    /// The tables laid out for the page's width, which the styler makes
    /// room for and the views draw.
    let tableLayouts = TableGrids()

    /// Placing the tables away from the screen, after a key typed: one
    /// table placed lays the text out down to it, so they wait for typing
    /// to pause, or for a scroll.
    private var pendingTableLayout: Task<Void, Never>?

    /// The width tables are laid out in: the page's, without its margins.
    func prepareTableLayouts() {
        let padding = textContainer?.lineFragmentPadding ?? 5
        tableLayouts.width = (textContainer?.size.width ?? bounds.width) - 2 * padding
    }

    /// Puts each table's view over its Markdown, after the text was styled
    /// or laid out again. Near the screen only, after a key typed; the
    /// others follow when typing pauses.
    func layoutTables(nearScreenOnly: Bool = false) {
        guard let storage = textStorage else { return }
        pendingTableLayout?.cancel()
        pendingTableLayout = nil
        let near = nearScreenOnly ? charactersNearScreen() : nil
        var isDeferred = false
        let text = storage.string as NSString
        let blocks = MarkdownScan.of(storage).contains(.pipe) ? TableEditorModel.blocks(in: storage) : []
        while tableViews.count > blocks.count {
            tableViews.removeLast().view.removeFromSuperview()
        }
        let padding = textContainer?.lineFragmentPadding ?? 5
        let left = textContainerOrigin.x + padding
        var markdowns: Set<String> = []
        let shownRange = near ?? charactersNearScreen()
        for (index, block) in blocks.enumerated() {
            let isNew = index >= tableViews.count
            // Away from the screen after a key: left for later before its
            // Markdown is even read (H1 in docs/perf/HOTSPOTS.md).
            if let near, !isNew, NSIntersectionRange(near, block).length == 0 {
                isDeferred = true
                continue
            }
            let markdown = text.substring(with: block)
            markdowns.insert(markdown)
            if isNew {
                guard let model = TableEditorModel(markdown: markdown) else { continue }
                let view = TableBlockView(model: model)
                addSubview(view)
                tableViews.append((view, markdown, block.location))
            } else if tableViews[index].markdown != markdown {
                tableViews[index].view.model.update(from: markdown)
                tableViews[index].markdown = markdown
            }
            tableViews[index].location = block.location
            let view = tableViews[index].view
            view.model.write = { [weak self, weak view] markdown in
                guard let self, let view else { return }
                writeTable(markdown, of: view)
            }
            guard let layout = tableLayouts.layout(for: markdown) else { continue }
            // Where the text is laid out now, without laying it out: text
            // laid out here, away from the screen's own layout, moved the
            // marks drawn on screen off their lines. A table the screen
            // has not reached keeps its place until it does (`placeTables`).
            // Until then it is hidden: placed where TextKit only estimates
            // its Markdown, it would cover the text on screen.
            let top = laidOutTop(of: block.location)
            let indent = view.model.quote.isEmpty ? 0 : TableGrids.quoteIndent
            view.frame = NSRect(x: left + indent, y: top ?? view.frame.minY, width: tableLayouts.width - indent, height: layout.size.height)
            view.tableLayout = layout
            show(view, top != nil && !folds.isHidden(block.location, in: storage)
                && shownRange.map { NSLocationInRange(block.location, $0) } ?? true)
        }
        if near == nil { tableLayouts.keep(only: markdowns) }
        if isDeferred {
            pendingTableLayout = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                self?.layoutTables()
            }
        }
        layoutDiagrams()
    }

    // MARK: Diagrams

    private var diagramViews: [MermaidView] = []

    /// The column a diagram fits in.
    private var columnWidth: CGFloat {
        max(80, (textContainer?.size.width ?? 600) - 2 * (textContainer?.lineFragmentPadding ?? 5))
    }

    /// The size each ```mermaid block's diagram shows at, once drawn.
    var diagramLayout: MarkdownStyler.DiagramLayout {
        let width = columnWidth
        return { source in MermaidDiagrams.shared.diagram(for: source).map { MermaidDiagrams.size(of: $0, in: width) } }
    }

    /// A view for each diagram shown, under the first line of its block.
    private func layoutDiagrams() {
        guard let storage = textStorage else { return }
        var blocks: [(location: Int, source: String)] = []
        if storage.length > 0, MarkdownScan.of(storage).contains(.mermaid) {
            storage.enumerateAttribute(.markdownDiagram, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if let source = value as? String { blocks.append((range.location, source)) }
            }
        }
        while diagramViews.count > blocks.count {
            diagramViews.removeLast().removeFromSuperview()
        }
        for (index, block) in blocks.enumerated() {
            if index >= diagramViews.count {
                let view = MermaidView()
                view.edit = { [weak self] location in self?.editDiagram(at: location) }
                addSubview(view)
                diagramViews.append(view)
            }
            let view = diagramViews[index]
            view.location = block.location
            guard let diagram = MermaidDiagrams.shared.diagram(for: block.source) else {
                view.isHidden = true
                continue
            }
            view.show(diagram.svg)
            let size = MermaidDiagrams.size(of: diagram, in: columnWidth)
            let left = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5)
            view.frame = NSRect(x: left + (columnWidth - size.width) / 2, y: view.frame.minY, width: size.width, height: size.height)
        }
        placeDiagrams()
    }

    /// Each diagram on its block, where TextKit laid it out.
    private func placeDiagrams() {
        guard !diagramViews.isEmpty, let storage = textStorage else { return }
        for view in diagramViews where view.frame.width > 0 {
            guard view.location < storage.length, let top = laidOutTop(of: view.location),
                  !folds.isHidden(view.location, in: storage) else {
                view.isHidden = true
                continue
            }
            if view.frame.minY != top + 6 { view.setFrameOrigin(NSPoint(x: view.frame.minX, y: top + 6)) }
            view.isHidden = false
        }
    }

    /// A diagram clicked: the caret goes into its code, which shows.
    private func editDiagram(at location: Int) {
        let text = string as NSString
        guard location < text.length else { return }
        window?.makeFirstResponder(self)
        setSelectedRange(NSRange(location: NSMaxRange(text.lineRange(for: NSRange(location: location, length: 0))), length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// Places the tables left waiting at once, before they scroll into view.
    func layoutWaitingTables() {
        if pendingTableLayout != nil { layoutTables() }
    }

    /// Each time TextKit lays out the page on screen, the tables move onto
    /// their Markdown where it now is: a table first placed while the text
    /// above it was only estimated would otherwise stay there, over the
    /// headings and paragraphs laid out since.
    ///
    /// NSTextView declares this delegate method only in the newer SDKs; with
    /// an older one, TextKit lays the page out from the view's own layout.
    #if compiler(>=6.4)
    override func textViewportLayoutControllerDidLayout(_ textViewportLayoutController: NSTextViewportLayoutController) {
        super.textViewportLayoutControllerDidLayout(textViewportLayoutController)
        #if DEBUG || SCRIPTED_RUNS
        ChangeLog.layoutAsked(of: "MarkdownTextView", "layout")
        #endif
        placeTables()
        placeDiagrams()
    }
    #else
    override func layout() {
        super.layout()
        placeTables()
        placeDiagrams()
    }
    #endif

    /// Moves the tables near the screen to where their Markdown is laid
    /// out, laying out nothing more. Each is found where it was last
    /// placed, not by reading the note again at every key; one whose
    /// Markdown moved since waits for `layoutTables`.
    private func placeTables() {
        guard !tableViews.isEmpty, let storage = textStorage else { return }
        let near = charactersNearScreen()
        for table in tableViews {
            guard near.map({ NSLocationInRange(table.location, $0) }) ?? true else {
                show(table.view, false)
                continue
            }
            var run = NSRange()
            guard table.location < storage.length,
                  storage.attribute(.markdownTable, at: table.location, effectiveRange: &run) != nil, run.location == table.location
            else { continue }
            guard let top = laidOutTop(of: table.location) else {
                show(table.view, false)
                continue
            }
            if table.view.frame.minY != top { table.view.setFrameOrigin(NSPoint(x: table.view.frame.minX, y: top)) }
            show(table.view, true)
        }
    }

    /// Shows a table's view, or takes it out of the text view while it is
    /// hidden or away from the screen: each view in the text view, even
    /// hidden, is measured again by Auto Layout when SwiftUI sizes the
    /// editor, which it did several times at each key typed (H1 in
    /// docs/perf/HOTSPOTS.md). A table being edited stays.
    private func show(_ table: TableBlockView, _ isShown: Bool) {
        if isShown {
            table.isHidden = false
            if table.superview !== self { addSubview(table) }
        } else {
            table.isHidden = true
            if table.superview === self, !isEditing(in: table) { table.removeFromSuperview() }
        }
    }

    private func isEditing(in view: NSView) -> Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: view)
    }

    /// The top of the line a character is on, once TextKit has laid it
    /// out; nil while its place is only estimated, which can be thousands
    /// of points off in a long note.
    private func laidOutTop(of location: Int) -> CGFloat? {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager,
              let start = tcm.location(tcm.documentRange.location, offsetBy: location),
              tlm.textLayoutFragment(for: start)?.state == .layoutAvailable else { return nil }
        return rect(for: NSRange(location: location, length: 1), layingOut: false)?.minY
    }

    /// The text on screen, with a screen's worth either side; nil before
    /// the text is laid out.
    private func charactersNearScreen() -> NSRange? {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager,
              let viewport = tlm.textViewportLayoutController.viewportRange else { return nil }
        let start = tcm.offset(from: tcm.documentRange.location, to: viewport.location)
        let end = tcm.offset(from: tcm.documentRange.location, to: viewport.endLocation)
        let margin = max(2000, end - start)
        return NSRange(location: max(0, start - margin), length: end - start + 2 * margin)
    }

    /// Writes a table's new Markdown in place of its old one, as one step
    /// of Undo, the caret staying where it was.
    private func writeTable(_ markdown: String, of view: TableBlockView) {
        guard let storage = textStorage, let index = tableViews.firstIndex(where: { $0.view === view }) else { return }
        let blocks = TableEditorModel.blocks(in: storage)
        guard index < blocks.count else { return }
        let range = blocks[index]
        let caret = selectedRange()
        let delta = (markdown as NSString).length - range.length
        let select = caret.location > NSMaxRange(range) ? NSRange(location: caret.location + delta, length: 0) : caret
        MarkdownFormat.replace([(range, markdown)], in: self, select: select)
    }

    // MARK: Drawing

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        #if DEBUG || SCRIPTED_RUNS
        if newSize != frame.size { ChangeLog.layoutAsked(of: "MarkdownTextView", "setFrameSize") }
        #endif
        super.setFrameSize(newSize)
        guard widthChanged else { return }
        layoutHeader()
        // Images, tables and diagrams fit the page's new width, once the
        // window is no longer being resized: they are styled again, not
        // the whole note, which a note opening did twice (H2 in
        // docs/perf/HOTSPOTS.md).
        if (imageBase != nil && string.contains("![")) || string.contains("|") || string.contains("mermaid") {
            if inLiveResize { needsStyleAfterResize = true } else { styleWidthDependentBlocks() }
        }
        layoutTables()
    }

    private var needsStyleAfterResize = false

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        if needsStyleAfterResize {
            needsStyleAfterResize = false
            styleWidthDependentBlocks()
        }
    }

    /// Styles again what is laid out for the page's width: the lines with
    /// images, the tables and the diagrams.
    private func styleWidthDependentBlocks() {
        guard let storage = textStorage, storage.length > 0 else { return }
        let text = storage.string as NSString
        let all = NSRange(location: 0, length: storage.length)
        var ranges: [NSRange] = []
        for key in [NSAttributedString.Key.markdownTable, .markdownDiagram] {
            storage.enumerateAttribute(key, in: all) { value, range, _ in
                if value != nil { ranges.append(text.lineRange(for: range)) }
            }
        }
        // Every image's line, sized or not yet.
        if imageBase != nil {
            var found = text.range(of: "![", options: .literal)
            while found.location != NSNotFound {
                let line = text.lineRange(for: found)
                ranges.append(line)
                let rest = NSMaxRange(line)
                guard rest < text.length else { break }
                found = text.range(of: "![", options: .literal, range: NSRange(location: rest, length: text.length - rest))
            }
        }
        guard !ranges.isEmpty else { return }
        MarkdownStyler.style(self, lines: ranges)
    }

    /// Bullets, task boxes, quote bars, lines across the page and images,
    /// drawn over their Markdown, which keeps its place in the text.
    /// True while drawing, when the layout is done already.
    private var isDrawing = false

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        isDrawing = true
        defer { isDrawing = false }
        guard let storage = textStorage, storage.length > 0 else { return }
        decorator(storage).draw(in: visibleCharacterRange())
    }

    private func decorator(_ storage: NSTextStorage) -> MarkdownDecorator {
        let padding = textContainer?.lineFragmentPadding ?? 5
        let width = textContainer?.size.width ?? bounds.width
        let layout = imageLayout
        let text = storage.string as NSString
        return MarkdownDecorator(
            storage: storage, rect: { [unowned self] in rect(for: $0) },
            left: textContainerOrigin.x + padding, right: textContainerOrigin.x + width - padding,
            imageSize: { location in MarkdownStyler.sourceOfImage(at: location, in: text).flatMap { layout?($0)?.size } },
            drawBox: { box, done in CellDrawing.box(isOn: done, in: box) },
            showsOpenChevron: { [unowned self] in $0 == hoveredFold })
    }

    /// The characters on screen, with a margin.
    private func visibleCharacterRange() -> NSRange {
        let length = (string as NSString).length
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager else {
            return NSRange(location: 0, length: length)
        }
        let rect = visibleRect.insetBy(dx: 0, dy: -400)
        let top = tlm.textLayoutFragment(for: NSPoint(x: 0, y: max(0, rect.minY - textContainerOrigin.y)))
        let bottom = tlm.textLayoutFragment(for: NSPoint(x: 0, y: rect.maxY - textContainerOrigin.y))
        let start = top.map { tcm.offset(from: tcm.documentRange.location, to: $0.rangeInElement.location) } ?? 0
        let end = bottom.map { tcm.offset(from: tcm.documentRange.location, to: $0.rangeInElement.endLocation) } ?? length
        return NSRange(location: min(start, length), length: max(0, min(end, length) - min(start, length)))
    }

    /// Where the characters of `range` are drawn, in the view; laid out
    /// first unless `layingOut` is false.
    func rect(for range: NSRange, layingOut: Bool = true) -> NSRect? {
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager,
              let start = tcm.location(tcm.documentRange.location, offsetBy: range.location),
              let end = tcm.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return nil }
        if layingOut, !isDrawing { tlm.ensureLayout(for: textRange) }
        var result: NSRect?
        tlm.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            result = result.map { $0.union(frame) } ?? frame
            return false
        }
        return result?.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// A character's rect without the spacing under its line.
    func lineRect(_ rect: NSRect) -> NSRect {
        let font = MarkdownStyler.bodyFont
        return NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.height, font.ascender - font.descender + 4))
    }

    /// A pasted image is saved in the base's `.assets` folder and linked
    /// from the note.
    override func paste(_ sender: Any?) {
        if let saveImage, let image = Self.image(on: .general), let markdown = saveImage(image.0, image.1) {
            insertText(markdown, replacementRange: selectedRange())
            return
        }
        super.paste(sender)
    }

    static func image(on pasteboard: NSPasteboard) -> (Data, String)? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let url = urls.first, VaultLayout.imageExtensions.contains(url.pathExtension.lowercased()),
           let data = try? Data(contentsOf: url) {
            return (data, url.pathExtension.lowercased())
        }
        if let png = pasteboard.data(forType: .png) { return (png, "png") }
        if let tiff = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return (png, "png")
        }
        return nil
    }

    override var rangeForUserCompletion: NSRange {
        MarkdownStyler.openLinkRange(in: string as NSString, caret: selectedRange().location) ?? super.rangeForUserCompletion
    }

    override func complete(_ sender: Any?) {
        isCompleting = true
        super.complete(sender)
        isCompleting = false
    }

    /// A chosen title is closed with "]]".
    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        isCompleting = true
        defer { isCompleting = false }
        let string = self.string as NSString
        let inLink = MarkdownStyler.openLinkRange(in: string, caret: NSMaxRange(charRange))?.location == charRange.location
        let after = NSMaxRange(charRange) + 2 <= string.length
            ? string.substring(with: NSRange(location: NSMaxRange(charRange), length: 2)) : ""
        if flag, inLink, movement != NSTextMovement.cancel.rawValue, after != "]]", !word.isEmpty {
            super.insertCompletion(word + "]]", forPartialWordRange: charRange, movement: movement, isFinal: flag)
        } else {
            super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        }
    }

    override func insertNewline(_ sender: Any?) {
        let nsString = string as NSString
        let caret = selectedRange().location
        let lineRange = nsString.lineRange(for: NSRange(location: caret, length: 0))
        let line = nsString.substring(with: NSRange(location: lineRange.location, length: max(0, caret - lineRange.location)))

        if let prefix = MarkdownStyler.continuationPrefix(for: line) {
            if line.trimmingCharacters(in: .whitespaces) == prefix.trimmingCharacters(in: .whitespaces) {
                // Empty item: remove the marker and stop the list.
                let markerRange = NSRange(location: lineRange.location, length: (line as NSString).length)
                if shouldChangeText(in: markerRange, replacementString: "") {
                    replaceCharacters(in: markerRange, with: "")
                    didChangeText()
                }
                return
            }
            super.insertNewline(sender)
            insertText(prefix, replacementRange: selectedRange())
            return
        }
        super.insertNewline(sender)
    }
}

/// The editor's Undo: the typing done in the note shown, then what the
/// window can undo, such as a note moved to the Trash. The text view
/// registers its typing with an object of its own, which stays in Undo
/// once another note shows and then does nothing: the editor's Undo is
/// cleared instead.
final class EditorUndoManager: UndoManager {
    /// The window's Undo.
    weak var window: UndoManager?
    /// Whether the last undo was the window's, which redo takes back first.
    private var undidWindow = false

    private var undoesWindow: Bool { !super.canUndo }
    private var redoesWindow: Bool { window?.canRedo == true && (undidWindow || !super.canRedo) }

    override var canUndo: Bool { super.canUndo || window?.canUndo == true }
    override var canRedo: Bool { super.canRedo || window?.canRedo == true }

    override var undoActionName: String {
        undoesWindow ? window?.undoActionName ?? "" : super.undoActionName
    }

    override var redoActionName: String {
        redoesWindow ? window?.redoActionName ?? "" : super.redoActionName
    }

    override var undoMenuItemTitle: String {
        undoesWindow ? window?.undoMenuItemTitle ?? super.undoMenuItemTitle : super.undoMenuItemTitle
    }

    override var redoMenuItemTitle: String {
        redoesWindow ? window?.redoMenuItemTitle ?? super.redoMenuItemTitle : super.redoMenuItemTitle
    }

    override func undo() {
        undidWindow = undoesWindow
        if undidWindow { window?.undo() } else { super.undo() }
    }

    override func redo() {
        if redoesWindow { window?.redo() } else { super.redo() }
    }
}

/// One of the editor's rotors: finds the next heading, to-do, link or
/// table from where VoiceOver is, in the note as it is now.
@MainActor
final class EditorRotor: NSObject {
    private let kind: MarkdownSpeech.Rotor
    private weak var textView: NSTextView?
    private(set) var rotor: NSAccessibilityCustomRotor!

    init(_ kind: MarkdownSpeech.Rotor, textView: NSTextView) {
        self.kind = kind
        self.textView = textView
        super.init()
        rotor = switch kind {
        case .headings: NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: self)
        case .links: NSAccessibilityCustomRotor(rotorType: .link, itemSearchDelegate: self)
        case .tables: NSAccessibilityCustomRotor(rotorType: .table, itemSearchDelegate: self)
        case .tasks: NSAccessibilityCustomRotor(label: Spoken.todos, itemSearchDelegate: self)
        }
    }
}

extension EditorRotor: @preconcurrency NSAccessibilityCustomRotorItemSearchDelegate {
    func rotor(_ rotor: NSAccessibilityCustomRotor,
               resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? {
        guard let textView else { return nil }
        let current = searchParameters.currentItem?.targetRange
        let from = current.flatMap { $0.location == NSNotFound ? nil : $0.location } ?? textView.selectedRange().location
        guard let stop = MarkdownSpeech.stop(
            in: MarkdownSpeech.stops(kind, in: textView.string as NSString), from: from,
            forward: searchParameters.searchDirection == .next, including: current == nil, matching: searchParameters.filterString)
        else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: textView)
        result.targetRange = stop.range
        result.customLabel = stop.label
        return result
    }
}
