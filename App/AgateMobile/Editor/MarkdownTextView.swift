import SwiftUI
import UIKit
import VaultKit

/// A plain-text Markdown editor styled as the Mac's: syntax shows on the
/// line being edited and hides elsewhere, lists, boxes, images and tables
/// are drawn over their Markdown. The text is never changed by the
/// styling, so what is saved is exactly what was typed.
struct MarkdownTextView<Header: View>: UIViewRepresentable {
    /// The note shown. A key typed tells it, without copying the text
    /// (`NoteDocument.typed`); a change from elsewhere comes back through
    /// `NoteDocument.watchText`. Bound to its text, each key copied the
    /// whole note and made SwiftUI update the editor and its header.
    let document: NoteDocument
    /// Shown above the text and scrolled with it, as the note's title and
    /// properties.
    var header: Header
    /// How far the text has scrolled, from the top of the header.
    /// Saves pasted image data (PNG or JPEG, with its extension) and
    /// returns the Markdown to insert, or nil to insert nothing.
    var pasteImage: (Data, String) async -> String?
    /// The folder image paths in the note start from: the note's base.
    /// Nil shows no images, as in a locked note.
    var imageBase: URL?
    /// The file or web address an image source names.
    var resolveImage: ((String) -> URL?)?
    /// Opens the note a tapped `[[link]]` names, given the text inside.
    var openLink: ((String) -> Void)?
    /// Note titles a `[[link]]` being typed completes to.
    var completeLink: ((String) -> [String])?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PastingTextView {
        let view = PastingTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = MarkdownStyler.bodyFont
        view.textColor = .label
        // The caret and the selection take the accent, and follow it when it
        // changes (`AccentChoice.apply`).
        view.tintColor = AccentChoice.current.color
        view.autocapitalizationType = .sentences
        view.smartDashesType = .no
        view.smartQuotesType = .no
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.topEdgeEffect.isHidden = true
        view.bottomEdgeEffect.isHidden = true
        view.textContainerInset = UIEdgeInsets(top: 12, left: 16, bottom: 120, right: 16)
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        // Find and replace in the note, from the bar's magnifier or ⌘F.
        view.isFindInteractionEnabled = true
        view.onPasteImage = { [weak coordinator = context.coordinator] data, ext in
            coordinator?.insertPastedImage(data, extension: ext)
        }
        view.text = document.untrackedText
        context.coordinator.followEdits(of: view.textStorage)
        view.resolveImage = resolveImage
        view.imageBase = imageBase
        view.onOpenLink = { [weak coordinator = context.coordinator] url in coordinator?.open(url) }
        view.folds.attach(to: view.textLayoutManager?.textContentManager)
        MarkdownStyler.style(view)
        view.setUpAccessibility()
        let accessory = KeyboardAccessoryView(frame: CGRect(x: 0, y: 0, width: 0, height: 50))
        accessory.model.perform = { [weak coordinator = context.coordinator] action in coordinator?.perform(action) }
        view.inputAccessoryView = accessory
        context.coordinator.accessory = accessory
        context.coordinator.textView = view
        context.coordinator.show(document)
        let host = HeaderHost(rootView: TopPinned(content: header))
        host.view.backgroundColor = .clear
        host.sizingOptions = [.intrinsicContentSize, .preferredContentSize]
        host.onResize = { [weak view] in view?.setNeedsLayout() }
        view.setHeader(host)
        return view
    }

    func updateUIView(_ view: PastingTextView, context: Context) {
        context.coordinator.parent = self
        view.resolveImage = resolveImage
        if view.imageBase != imageBase {
            view.imageBase = imageBase
            MarkdownStyler.style(view)
        }
        (view.header as? HeaderHost<Header>)?.rootView = TopPinned(content: header)
        view.setNeedsLayout()
        // Another note: its text replaces the one shown.
        if document !== context.coordinator.document {
            context.coordinator.show(document)
            view.forgetImages()
            context.coordinator.replaceText(with: document.untrackedText, isOtherNote: true)
        }
    }

    static func dismantleUIView(_ view: PastingTextView, coordinator: Coordinator) {
        coordinator.show(nil)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MarkdownTextView
        weak var textView: UITextView?
        weak var accessory: KeyboardAccessoryView?
        /// Where the "/" that opened the blocks is.
        private var slashAnchor: Int?
        /// Whether the last change was a "/" typed.
        private var typedSlash = false
        /// Where the text being typed or pasted lands, to restyle only there.
        private var editedRange: NSRange?
        /// The line last styled with its syntax visible.
        private var activeLine: NSRange?
        /// Where the caret was, to step over a table the way it moved.
        private var lastCaret = 0
        /// The note shown, which is told of each key typed.
        private(set) var document: NoteDocument?
        /// Where the text changed since it was last styled, as the text
        /// storage saw it: for an edit that did not ask first.
        private var storageEdit: NSRange?
        nonisolated(unsafe) private var storageObserver: NSObjectProtocol?
        private weak var followedStorage: NSTextStorage?
        private let photoPicker = PhotoPicker()

        init(_ parent: MarkdownTextView) {
            self.parent = parent
        }

        deinit {
            if let storageObserver { NotificationCenter.default.removeObserver(storageObserver) }
        }

        /// Shows `next`'s text as it changes elsewhere: a reload, a merge,
        /// or another editor showing the same note. Nil stops, and reads
        /// what was typed last.
        func show(_ next: NoteDocument?) {
            guard next !== document else { return }
            document?.stopWatchingText(self)
            document = next
            next?.watchText(self) { [weak self] text in
                guard let self, let textView = self.textView, textView.text != text else { return }
                self.replaceText(with: text)
            }
        }

        /// Replaces the text shown with `text`, from elsewhere or another
        /// note's.
        func replaceText(with text: String, isOtherNote: Bool = false) {
            guard let textView else { return }
            let caret = isOtherNote ? 0
                : MarkdownFormat.caret(textView.selectedRange.location, from: (textView.text ?? "") as NSString, to: text as NSString)
            if isOtherNote {
                // Set as a string, it would take the first character's
                // attributes: a first heading folded, all of it folded.
                textView.attributedText = NSAttributedString(string: text, attributes: MarkdownStyler.baseAttributes)
            } else {
                textView.text = text
            }
            // Steps made on the old text, replayed on this one, would
            // change the wrong places.
            textView.undoManager?.removeAllActions()
            closeBlocks()
            lastCaret = caret
            textView.selectedRange = NSRange(location: caret, length: 0)
            editedRange = nil
            storageEdit = nil
            MarkdownStyler.style(textView)
            activeLine = MarkdownStyler.activeLine(of: textView)
            if isOtherNote { textView.setContentOffset(CGPoint(x: 0, y: -textView.adjustedContentInset.top), animated: false) }
        }

        /// Notes where `storage`'s characters change, however they do.
        func followEdits(of storage: NSTextStorage) {
            followedStorage = storage
            // Posted on the thread that edits, the main one for a text view.
            storageObserver = NotificationCenter.default.addObserver(
                forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.storageEdited() }
            }
        }

        private func storageEdited() {
            guard let storage = followedStorage, storage.editedMask.contains(.editedCharacters) else { return }
            let range = storage.editedRange
            guard range.location != NSNotFound else { return }
            storageEdit = storageEdit.map { NSUnionRange($0, range) } ?? range
        }

        /// A [[link]] opens its note; a web or mail link opens in its app.
        func open(_ url: URL) {
            if let target = MarkdownStyler.linkTarget(from: url) {
                parent.openLink?(target)
            } else if MarkdownStyler.opensOnClick(url) {
                UIApplication.shared.open(url)
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            self.textView = textView
            // An edit that did not ask first (dictation, a text view's own
            // insertText, undo) is found where the text storage saw it:
            // styled whole, a long note took 100 ms a key on an iPhone 14
            // Pro. A long one styles the whole note, as before.
            if editedRange == nil, let edit = storageEdit, edit.length <= 2000 { editedRange = edit }
            storageEdit = nil
            // The note reads the text only when it needs it, to write it or
            // show it in another editor: copying a long note at each key
            // took an eighth of the key's time. The copy is in Swift's own
            // form: the text view's is read through Objective-C.
            document?.typed(by: self) { [textView] in
                var copy = textView.text ?? ""
                copy.makeContiguousUTF8()
                return copy
            }
            // Leave text being composed (Japanese, Chinese…) alone.
            // Without a known edit (undo, for one), the whole note is restyled.
            if textView.markedTextRange == nil {
                let line = MarkdownStyler.activeLine(of: textView)
                MarkdownStyler.style(textView, lines: editedRange.map { [$0] + [activeLine, line].compactMap { $0 } })
                editedRange = nil
                activeLine = line
            }
            (textView as? PastingTextView)?.updateTaskAction()
            (textView as? PastingTextView)?.didType()
            // "/" at the start of a line or after a space shows the blocks.
            let caret = textView.selectedRange.location
            if typedSlash, caret >= 1 {
                let string = textView.text as NSString
                let before = caret == 1 ? "\n" : string.substring(with: NSRange(location: caret - 2, length: 1))
                if before == "\n" || before == " " || before == "\t" {
                    slashAnchor = caret - 1
                }
            }
            typedSlash = false
            updateBlocks()
            updateLinkTitles()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            // A table's Markdown is edited in its editor, never as text.
            defer { lastCaret = textView.selectedRange.location }
            if let outside = TableEditorModel.caretOutsideTables(textView.selectedRange, previous: lastCaret, in: textView.textStorage) {
                textView.selectedRange = outside
                return
            }
            // Moving to another line shows its syntax and hides the
            // previous one's.
            let line = MarkdownStyler.activeLine(of: textView)
            if line != activeLine, textView.markedTextRange == nil {
                MarkdownStyler.style(textView, lines: [activeLine, line].compactMap { $0 })
                activeLine = line
                (textView as? PastingTextView)?.updateTaskAction()
            }
            updateBlocks()
            updateLinkTitles()
            accessory?.model.block = MarkdownFormat.block(at: textView.selectedRange.location, in: textView.text as NSString)
        }

        /// While a `[[link]]` is typed, the notes it can name show over the
        /// bar.
        private func updateLinkTitles() {
            guard let textView, let accessory else { return }
            var titles: [String] = []
            if textView.selectedRange.length == 0, let complete = parent.completeLink,
               let range = MarkdownStyler.openLinkRange(in: textView.text as NSString, caret: textView.selectedRange.location) {
                titles = complete((textView.text as NSString).substring(with: range))
            }
            accessory.showLinkTitles(titles)
        }

        /// Filters the blocks by what was typed after "/", or hides them
        /// once the caret left it or nothing matches.
        private func updateBlocks() {
            guard let anchor = slashAnchor, let textView, let accessory else { return }
            let text = textView.text as NSString
            let caret = textView.selectedRange
            guard anchor < text.length, text.character(at: anchor) == 47 /* / */, caret.length == 0, caret.location > anchor
            else { return closeBlocks() }
            let query = text.substring(with: NSRange(location: anchor + 1, length: caret.location - anchor - 1))
            let items = SlashItem.all.filter { $0.matches(query.trimmingCharacters(in: .whitespaces)) }
            guard !query.contains("\n"), query.count <= 24, !items.isEmpty else { return closeBlocks() }
            accessory.showBlocks(items)
        }

        private func closeBlocks() {
            slashAnchor = nil
            if accessory?.model.isShowingBlocks == true { accessory?.showBlocks(nil) }
        }

        /// What the keyboard bar asks for.
        func perform(_ action: KeyboardBarAction) {
            guard let textView else { return }
            switch action {
            case .toggleBlocks:
                if accessory?.model.isShowingBlocks == true {
                    closeBlocks()
                } else {
                    slashAnchor = nil
                    accessory?.showBlocks(SlashItem.all)
                }
            case .choose(let item):
                if let anchor = slashAnchor {
                    let caret = textView.selectedRange.location
                    slashAnchor = nil
                    MarkdownFormat.replace([(NSRange(location: anchor, length: max(0, caret - anchor)), "")], in: textView,
                                           select: NSRange(location: anchor, length: 0))
                }
                closeBlocks()
                if case .image = item.action {
                    pickImage()
                } else {
                    MarkdownFormat.perform(item.action, in: textView)
                }
            case .setBlock(let block):
                MarkdownFormat.set(block, in: textView)
            case .toggle(let style):
                MarkdownFormat.toggle(style, in: textView)
            case .linkToNote:
                MarkdownFormat.link(toNote: true, in: textView)
            case .webLink:
                MarkdownFormat.link(toNote: false, in: textView)
            case .completeLink(let title):
                let text = textView.text as NSString
                let caret = textView.selectedRange.location
                guard let range = MarkdownStyler.openLinkRange(in: text, caret: caret) else { break }
                // The closing brackets, unless they follow already.
                let closes = caret + 2 <= text.length && text.substring(with: NSRange(location: caret, length: 2)) == "]]"
                let end = range.location + (title as NSString).length + 2
                MarkdownFormat.replace([(range, closes ? title : title + "]]")], in: textView,
                                       select: NSRange(location: end, length: 0))
                accessory?.showLinkTitles([])
            case .image:
                pickImage()
            case .indent(let outdent):
                if !MarkdownFormat.indent(outdent: outdent, in: textView), !outdent {
                    textView.insertText("\t")
                }
            case .find:
                closeBlocks()
                textView.findInteraction?.presentFindNavigator(showingReplace: false)
            case .outline:
                closeBlocks()
                showOutline(of: textView)
            case .dismiss:
                closeBlocks()
                textView.resignFirstResponder()
            }
            accessory?.model.block = MarkdownFormat.block(at: textView.selectedRange.location, in: textView.text as NSString)
        }

        /// The note's headings, each indented by its level; one picked
        /// takes the caret there.
        private func showOutline(of textView: UITextView) {
            let text = textView.textStorage.string as NSString
            let stops = MarkdownSpeech.stops(.headings, in: text)
            let sheet = UIAlertController(title: String(localized: "Go to Heading"),
                                          message: stops.isEmpty ? String(localized: "No Headings") : nil, preferredStyle: .actionSheet)
            for stop in stops {
                let line = text.lineRange(for: NSRange(location: stop.range.location, length: 0))
                let level = text.substring(with: line).prefix { $0 == "#" }.count
                let title = String(repeating: "   ", count: max(0, level - 1)) + text.substring(with: stop.range)
                sheet.addAction(UIAlertAction(title: title, style: .default) { [weak textView] _ in
                    (textView as? PastingTextView)?.go(to: stop.range)
                })
            }
            sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
            textView.window?.front?.present(sheet, animated: true)
        }

        private func pickImage() {
            guard let textView else { return }
            photoPicker.present(from: textView) { [weak self] data, ext in
                self?.insertPastedImage(data, extension: ext)
            }
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            self.textView = textView
            restyleActiveLine(of: textView)
        }

        /// With the keyboard down, no line shows its syntax.
        func textViewDidEndEditing(_ textView: UITextView) {
            restyleActiveLine(of: textView)
        }

        private func restyleActiveLine(of textView: UITextView) {
            let line = MarkdownStyler.activeLine(of: textView)
            MarkdownStyler.style(textView, lines: [activeLine, line].compactMap { $0 })
            activeLine = line
        }

        /// Continues lists and checkboxes on Return.
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            // Backspace just after a list's marker takes all of it.
            if replacement.isEmpty, range.length == 1, textView.markedTextRange == nil,
               textView.selectedRange == NSRange(location: NSMaxRange(range), length: 0),
               MarkdownFormat.deleteMarker(in: textView) {
                return false
            }
            typedSlash = replacement == "/" && range.length == 0
            let edit = NSRange(location: range.location, length: (replacement as NSString).length)
            editedRange = editedRange.map { NSUnionRange($0, edit) } ?? edit
            // The facts kept about the whole note follow this edit from
            // the text around it, not from the whole note again.
            MarkdownScan.of(textView.textStorage).willEdit(range, replacement: replacement)
            guard replacement == "\n", textView.markedTextRange == nil else { return true }
            let text = textView.text as NSString
            let line = text.substring(with: text.lineRange(for: NSRange(location: range.location, length: 0)))
                .trimmingCharacters(in: .newlines)
            guard let prefix = MarkdownStyler.continuationPrefix(for: line) else { return true }
            if line.trimmingCharacters(in: .whitespaces) == prefix.trimmingCharacters(in: .whitespaces) {
                // Return on an empty item ends the list.
                let lineRange = text.lineRange(for: NSRange(location: range.location, length: 0))
                let start = textView.position(from: textView.beginningOfDocument, offset: lineRange.location)
                let end = textView.position(from: textView.beginningOfDocument, offset: range.location)
                if let start, let end, let span = textView.textRange(from: start, to: end) {
                    textView.replace(span, withText: "")
                }
                return false
            }
            textView.insertText("\n" + prefix)
            return false
        }

        func insertPastedImage(_ data: Data, extension ext: String) {
            Task { @MainActor [weak self, document] in
                guard let self, let markdown = await self.parent.pasteImage(data, ext) else { return }
                // Another note may show by the time the image is saved.
                guard let textView = self.textView, self.document === document else { return }
                textView.insertText(markdown)
                self.textViewDidChange(textView)
            }
        }
    }
}

/// The header's host, which has the text view lay it out again as soon as
/// it gets taller or shorter, as when Properties opens: in the same
/// frame, not the next.
final class HeaderHost<Header: View>: UIHostingController<TopPinned<Header>> {
    var onResize: () -> Void = {}

    override var preferredContentSize: CGSize {
        didSet {
            if preferredContentSize.height != oldValue.height { onResize() }
        }
    }
}

/// A text view that hands pasted images to the app instead of dropping
/// them.
final class PastingTextView: UITextView {
    var onPasteImage: ((Data, String) -> Void)?
    /// Sections and `<details>` folded away.
    let folds = MarkdownFolds()
    /// The view above the text, scrolling with it: the text starts below
    /// it, at the height it needs for the view's width.
    private(set) var header: UIViewController?
    private static let textTop: CGFloat = 4

    // MARK: VoiceOver

    /// Headings, links and tables in VoiceOver's rotor, with to-dos; the
    /// note styled again when the system's text size changes, its code
    /// blocks once their colors are ready.
    func setUpAccessibility() {
        guard !isSetUp else { return }
        isSetUp = true
        // After the system's own: a text view comes with some.
        accessibilityCustomRotors = (accessibilityCustomRotors ?? []) + MarkdownSpeech.Rotor.allCases.map(rotor(for:))
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self], action: #selector(textSizeChanged))
        NotificationCenter.default.addObserver(self, selector: #selector(codeHighlighted), name: CodeHighlighter.didHighlight, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(codeHighlighted), name: MermaidDiagrams.didRender, object: nil)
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
            let blocks = MarkdownStyler.codeBlocks(in: textStorage.string as NSString)
            if !blocks.isEmpty { MarkdownStyler.style(self, lines: blocks) }
        }
    }

    private var isSetUp = false
    private var isCodeStylePending = false

    @objc private func textSizeChanged() {
        tableLayouts.removeAll()
        MarkdownStyler.style(self)
    }

    private func rotor(for kind: MarkdownSpeech.Rotor) -> UIAccessibilityCustomRotor {
        let search: UIAccessibilityCustomRotor.Search = { [weak self] predicate in
            guard let self else { return nil }
            let current = predicate.currentItem.targetRange.map { offset(from: beginningOfDocument, to: $0.start) }
            guard let stop = MarkdownSpeech.stop(
                in: MarkdownSpeech.stops(kind, in: textStorage.string as NSString), from: current ?? selectedRange.location,
                forward: predicate.searchDirection == .next, including: current == nil),
                let start = position(from: beginningOfDocument, offset: stop.range.location),
                let end = position(from: start, offset: stop.range.length),
                let range = textRange(from: start, to: end)
            else { return nil }
            return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: range)
        }
        return switch kind {
        case .headings: UIAccessibilityCustomRotor(systemType: .heading, itemSearch: search)
        case .links: UIAccessibilityCustomRotor(systemType: .link, itemSearch: search)
        case .tables: UIAccessibilityCustomRotor(systemType: .table, itemSearch: search)
        case .tasks: UIAccessibilityCustomRotor(name: Spoken.todos, itemSearch: search)
        }
    }

    /// With the keyboard down, VoiceOver reads the note as it shows: "Dune",
    /// not "**Dune**", "To-do", not "- [ ]". While it is edited, the text
    /// as it is.
    override var accessibilityValue: String? {
        get {
            guard !isFirstResponder else { return super.accessibilityValue }
            return MarkdownSpeech.text(of: textStorage, in: NSRange(location: 0, length: textStorage.length))
        }
        set { super.accessibilityValue = newValue }
    }

    private var hasTaskAction = false

    /// On a to-do's line, VoiceOver's actions check or uncheck it. Only
    /// while VoiceOver runs.
    func updateTaskAction() {
        guard UIAccessibility.isVoiceOverRunning || hasTaskAction else { return }
        let isTask = MarkdownSpeech.taskState(onLineAt: selectedRange.location, in: textStorage.string as NSString) != nil
        guard isTask != hasTaskAction else { return }
        hasTaskAction = isTask
        accessibilityCustomActions = isTask
            ? [UIAccessibilityCustomAction(name: Spoken.toggleTask, target: self, selector: #selector(toggleTaskAtCaret))] : nil
    }

    @objc private func toggleTaskAtCaret() -> Bool {
        let text = textStorage.string as NSString
        guard let state = MarkdownSpeech.taskState(onLineAt: selectedRange.location, in: text) else { return false }
        MarkdownFormat.replace([(state, text.substring(with: state) == " " ? "x" : " ")], in: self, select: selectedRange)
        return true
    }

    /// A new accent: the links and the checked boxes are drawn again in it.
    override func tintColorDidChange() {
        super.tintColorDidChange()
        guard let manager = textLayoutManager else { return }
        manager.invalidateLayout(for: manager.documentRange)
    }

    func setHeader(_ controller: UIViewController) {
        header?.view.removeFromSuperview()
        header = controller
        addSubview(controller.view)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let view = header?.view {
            let width = bounds.width
            let height = ceil(view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            view.frame = CGRect(x: 0, y: 0, width: width, height: height)
            let top = height + Self.textTop
            if textContainerInset.top != top {
                let shift = textContainerInset.top - top
                textContainerInset.top = top
                decorationsChanged()
                // Only as the header shrinks on screen, as Properties
                // closes: the text slides up into the room. As it grows,
                // the text goes down at once; not as the note opens or
                // the page turns.
                if shift > 0, headerWidth == width, window != nil { slideText(by: shift) }
            }
            headerWidth = width
        }
        // Images, tables and diagrams fit the page's new width.
        if bounds.width != styledWidth {
            styledWidth = bounds.width
            let lines = MarkdownStyler.linesFittingTheWidth(in: textStorage, images: imageBase != nil)
            if !lines.isEmpty { MarkdownStyler.style(self, lines: lines) }
            decorationsChanged()
        }
        placeDecorations()
        if tablesNeedLayout {
            tablesNeedLayout = false
            let nearScreenOnly = typedSinceTableLayout
            typedSinceTableLayout = false
            layoutTables(nearScreenOnly: nearScreenOnly)
        }
        placeTables()
        placeDiagrams()
    }

    /// A tap or press on the header is the header's, not a caret in the
    /// text; scrolling still starts anywhere. A tap on a task's box checks
    /// it, without moving the caret.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let point = recognizer.location(in: self)
        if recognizer !== panGestureRecognizer, let view = header?.view, view.frame.contains(point) {
            return false
        }
        // A table's cells are its editor's.
        if recognizer !== panGestureRecognizer, tableViews.contains(where: { $0.view.frame.contains(point) }) {
            return false
        }
        if recognizer !== panGestureRecognizer, recognizer is UITapGestureRecognizer, taskBox(at: point) != nil {
            return false
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    // MARK: Drawing

    /// The width the text was last styled for.
    private var styledWidth: CGFloat = 0
    /// The width the header was last placed at.
    private var headerWidth: CGFloat = 0

    /// Shows the text coming from where it was, `shift` points away, to
    /// where it now starts, as the header above it grows or shrinks, on
    /// the app's one spring, as the header's own change: the text has
    /// already moved, so only how it is drawn slides.
    private func slideText(by shift: CGFloat) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let spring = Theme.spring
        for view in subviews where view !== header?.view {
            let slide = CASpringAnimation(keyPath: "transform.translation.y")
            slide.mass = spring.mass
            slide.stiffness = spring.stiffness
            slide.damping = spring.damping
            slide.duration = spring.settlingDuration
            slide.fromValue = shift
            slide.toValue = 0
            slide.isAdditive = true
            view.layer.add(slide, forKey: "slideText")
        }
    }
    /// Bullets, boxes, quote bars, lines, images and tables, drawn over
    /// the part of the page on screen and a margin around it.
    private lazy var decorations: DecorationView = {
        let view = DecorationView()
        view.drawing = { [weak self] in self?.drawDecorations() }
        return view
    }()
    private var drawnArea = CGRect.null
    /// Where the text was when its marks were last drawn.
    private var drawnPlaces: MarkdownDecorator.DrawnPlaces?
    private var isDrawing = false
    /// Plain rounded views behind the text and selection, one per visible
    /// code block: solid color layers keep no bitmap backing store.
    private lazy var codeBackdrop: UIView = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.accessibilityElementsHidden = true
        return view
    }()
    private var codeBlockViews: [UIView] = []

    /// Draws the marks again, after the text was styled.
    func decorationsChanged() {
        drawnArea = .null
        tablesNeedLayout = true
        setNeedsLayout()
    }

    private func placeDecorations() {
        if codeBackdrop.superview !== self {
            insertSubview(codeBackdrop, at: 0)
        } else if subviews.first !== codeBackdrop {
            sendSubviewToBack(codeBackdrop)
        }
        if decorations.superview !== self { addSubview(decorations) }
        // Drawn already, and the text has not moved since.
        if drawnArea.contains(bounds), drawnArea.width == bounds.width, let drawnPlaces,
           NSMaxRange(drawnPlaces.range) <= textStorage.length, decorator.places(of: drawnPlaces.range) == drawnPlaces { return }
        let area = CGRect(x: 0, y: max(0, bounds.minY - bounds.height / 2), width: bounds.width, height: bounds.height * 2)
        // The text under the area laid out. Its characters run to the
        // note's end where TextKit has not laid out yet, so a long note
        // is laid out whole as it opens: laid out only by place, the text
        // moved under the marks as TextKit replaced its estimates, and
        // bullets showed lines away from their items while scrolling.
        let range = characterRange(in: area)
        if let tlm = textLayoutManager, let textRange = textRange(for: range, in: tlm) {
            tlm.ensureLayout(for: textRange)
        }
        drawnArea = area
        let drawn = characterRange(in: area)
        placeCodeBlocks(in: drawn, clip: area)
        drawnPlaces = decorator.places(of: drawn)
        decorations.frame = area
        decorations.setNeedsDisplay()
    }

    private func placeCodeBlocks(in range: NSRange, clip: CGRect) {
        let scan = MarkdownScan.of(textStorage)
        let cards = textStorage.length > 0 && (scan.contains(.backticks) || scan.contains(.tildes))
            ? decorator.codeBlockCards(in: range, clip: clip) : []
        while codeBlockViews.count > cards.count {
            codeBlockViews.removeLast().removeFromSuperview()
        }
        for (index, card) in cards.enumerated() {
            if index >= codeBlockViews.count {
                let view = UIView()
                view.isUserInteractionEnabled = false
                view.backgroundColor = Palette.card
                view.layer.cornerRadius = Theme.cardRadius
                view.layer.cornerCurve = .continuous
                codeBackdrop.addSubview(view)
                codeBlockViews.append(view)
            }
            if codeBlockViews[index].frame != card {
                codeBlockViews[index].frame = card
            }
        }
    }

    private func drawDecorations() {
        guard textStorage.length > 0, let context = UIGraphicsGetCurrentContext() else { return }
        isDrawing = true
        defer { isDrawing = false }
        context.translateBy(x: -decorations.frame.minX, y: -decorations.frame.minY)
        decorator.draw(in: characterRange(in: decorations.frame))
    }

    private var decorator: MarkdownDecorator {
        let layout = imageLayout
        let text = textStorage.string as NSString
        let padding = textContainer.lineFragmentPadding
        return MarkdownDecorator(
            storage: textStorage, rect: { [unowned self] in rect(for: $0) },
            laidOutLineRect: { [unowned self] in
                MarkdownDecorator.laidOutLineRect(
                    at: $0, in: textLayoutManager, origin: CGPoint(x: textContainerInset.left, y: textContainerInset.top))
            },
            left: textContainerInset.left + padding, right: bounds.width - textContainerInset.right - padding,
            imageSize: { location in MarkdownStyler.sourceOfImage(at: location, in: text).flatMap { layout?($0)?.size } },
            drawBox: { box, done in Self.drawBox(in: box, done: done) })
    }

    /// The app's square box, drawn as `CheckBox` draws it: a gray outline,
    /// or filled with the accent color and checked.
    private static func drawBox(in rect: CGRect, done: Bool) {
        let path = UIBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 4 * rect.width / 14)
        guard done else {
            Palette.tertiaryText.setStroke()
            path.lineWidth = 1.5
            path.stroke()
            return
        }
        MarkdownStyler.accentColor.setFill()
        path.fill()
        let unit = rect.width / 15
        let check = UIBezierPath()
        check.move(to: CGPoint(x: rect.minX + 4 * unit, y: rect.midY + 0.5 * unit))
        check.addLine(to: CGPoint(x: rect.minX + 6.5 * unit, y: rect.midY + 3 * unit))
        check.addLine(to: CGPoint(x: rect.maxX - 3.5 * unit, y: rect.midY - 3 * unit))
        check.lineWidth = 1.8 * unit
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        MarkdownStyler.onAccentColor.setStroke()
        check.stroke()
    }

    private func textRange(for range: NSRange, in tlm: NSTextLayoutManager) -> NSTextRange? {
        guard let tcm = tlm.textContentManager,
              let start = tcm.location(tcm.documentRange.location, offsetBy: range.location),
              let end = tcm.location(start, offsetBy: range.length) else { return nil }
        return NSTextRange(location: start, end: end)
    }

    /// Where the characters of `range` are drawn, in the view; laid out
    /// first unless `layingOut` is false.
    func rect(for range: NSRange, layingOut: Bool = true) -> CGRect? {
        guard let tlm = textLayoutManager, let textRange = textRange(for: range, in: tlm) else { return nil }
        if layingOut, !isDrawing { tlm.ensureLayout(for: textRange) }
        var result: CGRect?
        tlm.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            result = result.map { $0.union(frame) } ?? frame
            return false
        }
        return result?.offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
    }

    /// The characters in `area`, in the view.
    private func characterRange(in area: CGRect) -> NSRange {
        let length = textStorage.length
        guard let tlm = textLayoutManager, let tcm = tlm.textContentManager else {
            return NSRange(location: 0, length: length)
        }
        let top = tlm.textLayoutFragment(for: CGPoint(x: 0, y: max(0, area.minY - textContainerInset.top)))
        let bottom = tlm.textLayoutFragment(for: CGPoint(x: 0, y: area.maxY - textContainerInset.top))
        let start = top.map { tcm.offset(from: tcm.documentRange.location, to: $0.rangeInElement.location) } ?? 0
        let end = bottom.map { tcm.offset(from: tcm.documentRange.location, to: $0.rangeInElement.endLocation) } ?? length
        return NSRange(location: min(start, length), length: max(0, min(end, length) - min(start, length)))
    }

    // MARK: Tables

    /// One view per table of the note, in order, over its hidden Markdown,
    /// each with the Markdown it was last given, so a table that did not
    /// change is not read again at every key typed elsewhere, and where
    /// its Markdown started when last placed.
    private var tableViews: [(view: TableBlockView, markdown: String, location: Int)] = []
    /// Set when the text was styled or resized: the tables move then, not
    /// at each step of a scroll.
    private var tablesNeedLayout = true
    /// The tables laid out for the page's width, which the styler makes
    /// room for and the views draw.
    let tableLayouts = TableGrids()

    /// The width tables are laid out in: the page's, without its margins.
    func prepareTableLayouts() {
        let padding = textContainer.lineFragmentPadding
        tableLayouts.width = bounds.width - textContainerInset.left - textContainerInset.right - 2 * padding
    }

    /// Set by a key typed: the tables are laid out again near the screen
    /// only, the others when typing pauses. Reading each table's Markdown
    /// at each key took a tenth of it in a long note.
    private var typedSinceTableLayout = false
    private var pendingTableLayout: Task<Void, Never>?

    /// A key was typed.
    func didType() {
        typedSinceTableLayout = true
    }

    /// Puts each table's view over its Markdown: near the screen only,
    /// after a key typed.
    private func layoutTables(nearScreenOnly: Bool = false) {
        pendingTableLayout?.cancel()
        pendingTableLayout = nil
        let text = textStorage.string as NSString
        var blocks = MarkdownScan.of(textStorage).contains(.pipe) ? TableEditorModel.blocks(in: textStorage) : []
        #if DEBUG || SCRIPTED_RUNS
        if MarkdownStyler.benchmarkTables == "no-views" { blocks = [] }
        #endif
        // A table added or removed: all of them, in their order.
        let near = nearScreenOnly && blocks.count == tableViews.count
            ? characterRange(in: bounds.insetBy(dx: 0, dy: -bounds.height)) : nil
        while tableViews.count > blocks.count {
            tableViews.removeLast().view.removeFromSuperview()
        }
        let padding = textContainer.lineFragmentPadding
        let left = textContainerInset.left + padding
        var markdowns: Set<String> = []
        for (place, block) in blocks.enumerated() {
            // One that can't be read as a table takes no view.
            let index = min(place, tableViews.count)
            if let near, NSIntersectionRange(block, near).length == 0, !NSLocationInRange(block.location, near) {
                tableViews[index].location = block.location
                continue
            }
            let markdown = text.substring(with: block)
            markdowns.insert(markdown)
            if index == tableViews.count {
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
            // laid out here, away from the screen's own layout, put tables
            // over the paragraph before them. A table the screen has not
            // reached keeps its place until it does (`placeTables`).
            // Until then it is hidden: placed where TextKit only estimates
            // its Markdown, it would cover the text on screen.
            let top = laidOutTop(of: block.location)
            let indent = view.model.quote.isEmpty ? 0 : TableGrids.quoteIndent
            view.frame = CGRect(x: left + indent, y: top ?? view.frame.minY, width: tableLayouts.width - indent, height: layout.size.height)
            view.isHidden = top == nil || folds.isHidden(block.location, in: textStorage)
            let key = "\(tableLayouts.generation)\n\(markdown)"
            if view.layoutKey != key {
                view.layoutKey = key
                view.tableLayout = layout
            }
        }
        if near != nil {
            pendingTableLayout = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.layoutTables()
            }
        } else {
            tableLayouts.keep(only: markdowns)
        }
        // Over the marks drawn on the page.
        for table in tableViews { bringSubviewToFront(table.view) }
        layoutDiagrams()
    }

    // MARK: Diagrams

    private let diagrams = DiagramViews()

    /// The column a diagram fits in.
    private var columnWidth: CGFloat {
        max(80, bounds.width - textContainerInset.left - textContainerInset.right - 2 * textContainer.lineFragmentPadding)
    }

    /// The size each ```mermaid block's diagram shows at, once drawn.
    var diagramLayout: MarkdownStyler.DiagramLayout {
        let width = columnWidth
        return { source in MermaidDiagrams.shared.diagram(for: source).map { MermaidDiagrams.size(of: $0, in: width) } }
    }

    private func layoutDiagrams() {
        let left = textContainerInset.left + textContainer.lineFragmentPadding
        diagrams.layout(textStorage, on: self, left: left, width: columnWidth) { [weak self] in self?.editDiagram(at: $0) }
        placeDiagrams()
    }

    private func placeDiagrams() {
        diagrams.place(textStorage) { folds.isHidden($0, in: textStorage) ? nil : laidOutTop(of: $0) }
    }

    /// A diagram tapped: the caret goes into its code, which shows.
    private func editDiagram(at location: Int) {
        let text = textStorage.string as NSString
        guard location < text.length else { return }
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        if !isFirstResponder { becomeFirstResponder() }
        go(to: NSRange(location: NSMaxRange(line), length: 0))
    }

    /// Moves the tables near the screen to where their Markdown is laid
    /// out, laying out nothing more: at each step of a scroll, as the text
    /// above them is laid out for real. Each is found where it was last
    /// placed; one whose Markdown moved since waits for `layoutTables`.
    private func placeTables() {
        guard !tableViews.isEmpty else { return }
        let near = characterRange(in: bounds.insetBy(dx: 0, dy: -bounds.height))
        // Drawn by where each table is, not by the characters near the
        // screen: those run to the note's end while TextKit has laid out
        // only the screen, and every table was drawn as the note opened.
        let drawn = bounds.insetBy(dx: 0, dy: -bounds.height)
        for table in tableViews {
            if NSLocationInRange(table.location, near) { place(table) }
            table.view.isDrawn = !table.view.isHidden && table.view.frame.intersects(drawn)
        }
    }

    private func place(_ table: (view: TableBlockView, markdown: String, location: Int)) {
        var run = NSRange()
        guard table.location < textStorage.length,
              textStorage.attribute(.markdownTable, at: table.location, effectiveRange: &run) != nil, run.location == table.location
        else { return }
        // A folded section's table stays away with it.
        guard !folds.isHidden(table.location, in: textStorage), let top = laidOutTop(of: table.location) else {
            table.view.isHidden = true
            return
        }
        if table.view.frame.minY != top { table.view.frame.origin.y = top }
        table.view.isHidden = false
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

    /// Writes a table's new Markdown in place of its old one, as one step
    /// of Undo, the caret staying where it was.
    private func writeTable(_ markdown: String, of view: TableBlockView) {
        guard let index = tableViews.firstIndex(where: { $0.view === view }) else { return }
        let blocks = TableEditorModel.blocks(in: textStorage)
        guard index < blocks.count else { return }
        let range = blocks[index]
        let caret = selectedRange
        let delta = (markdown as NSString).length - range.length
        let select = caret.location > NSMaxRange(range) ? NSRange(location: caret.location + delta, length: 0) : caret
        MarkdownFormat.replace([(range, markdown)], in: self, select: select)
    }

    // MARK: Taps on the marks

    /// What a tap acts on, with no caret.
    private enum Mark {
        /// The `[ ]` of a task, by its box.
        case box(NSRange)
        /// A fold, by its chevron in the margin.
        case fold(Int)
        case link(URL)
    }

    private func mark(at point: CGPoint) -> Mark? {
        taskBox(at: point).map(Mark.box) ?? foldChevron(at: point).map(Mark.fold) ?? link(at: point).map(Mark.link)
    }

    private lazy var markTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedMark(_:)))
        tap.delegate = markTapDelegate
        addGestureRecognizer(tap)
        return tap
    }()

    /// Lets the tap begin only on a mark. Without it, the text's own tap
    /// waits for this one to fail, which it never does off a mark, and a
    /// tap in the text shows no caret.
    private lazy var markTapDelegate = MarkTapDelegate { [unowned self] point in mark(at: point) != nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        _ = markTap
    }

    @objc private func tappedMark(_ tap: UITapGestureRecognizer) {
        let point = tap.location(in: self)
        switch mark(at: point) {
        case .box(let marker):
            toggleTask(marker)
        case .fold(let owner):
            toggleFold(owner, folded: nil)
            UISelectionFeedbackGenerator().selectionChanged()
        case .link(let url):
            open(url, tappedAt: point)
        case nil:
            break
        }
    }

    // MARK: Folding

    /// The fold whose chevron, in the margin, is at `point`.
    private func foldChevron(at point: CGPoint) -> Int? {
        guard textStorage.length > 0, point.x < textContainerInset.left + textContainer.lineFragmentPadding,
              let position = closestPosition(to: point),
              let owner = folds.chevronOwner(at: offset(from: beginningOfDocument, to: position), in: textStorage),
              let chevron = decorator.chevron(at: owner), chevron.rect.insetBy(dx: -12, dy: -10).contains(point) else { return nil }
        return owner
    }

    /// Folds or unfolds `owner`; nil turns it over.
    func toggleFold(_ owner: Int, folded: Bool?) {
        folds.setFolded(folded, owner, in: textStorage)
        // A caret folded away goes to the line it folds under: there, it
        // would open the fold again at the next key.
        if isFirstResponder, folds.isHidden(selectedRange.location, in: textStorage) {
            selectedRange = NSRange(location: owner, length: 0)
            delegate?.textViewDidChangeSelection?(self)
        }
        decorationsChanged()
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + [
            UIKeyCommand(title: String(localized: "Fold Section"), action: #selector(foldSection),
                         input: UIKeyCommand.inputLeftArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Unfold Section"), action: #selector(unfoldSection),
                         input: UIKeyCommand.inputRightArrow, modifierFlags: [.command, .alternate]),
            UIKeyCommand(title: String(localized: "Unfold All"), action: #selector(unfoldAll),
                         input: UIKeyCommand.inputRightArrow, modifierFlags: [.command, .alternate, .shift]),
        ]
    }

    @objc private func foldSection() {
        if let owner = folds.owner(at: selectedRange.location, in: textStorage, orSection: true) { toggleFold(owner, folded: true) }
    }

    @objc private func unfoldSection() {
        if let owner = folds.owner(at: selectedRange.location, in: textStorage, orSection: true) { toggleFold(owner, folded: false) }
    }

    @objc private func unfoldAll() {
        folds.unfoldAll(in: textStorage)
        decorationsChanged()
    }

    // MARK: Links

    /// Called with the address of a link tapped off the line being edited.
    var onOpenLink: ((URL) -> Void)?

    /// The address of the link under `point`.
    private func link(at point: CGPoint) -> URL? {
        let text = textStorage.string as NSString
        guard text.length > 0, let position = closestPosition(to: point) else { return nil }
        let index = min(offset(from: beginningOfDocument, to: position), text.length - 1)
        // The position nearest the point is on either side of it.
        for candidate in [index, index - 1] where candidate >= 0 {
            guard let url = textStorage.attribute(MarkdownStyler.linkKey, at: candidate, effectiveRange: nil) as? URL,
                  let rect = rect(for: NSRange(location: candidate, length: 1)),
                  rect.insetBy(dx: -4, dy: -6).contains(point) else { continue }
            return url
        }
        return nil
    }

    private func open(_ url: URL, tappedAt point: CGPoint) {
        if let position = closestPosition(to: point),
           let jump = MarkdownStyler.footnoteJump(for: url, at: offset(from: beginningOfDocument, to: position),
                                                  in: textStorage.string as NSString) {
            go(to: jump)
        } else {
            onOpenLink?(url)
        }
    }

    /// Shows `range`; while the note is being edited, the caret goes there.
    func go(to range: NSRange) {
        if isFirstResponder {
            selectedRange = NSRange(location: range.location, length: 0)
            // Set from code, the selection tells no one: the lines restyle.
            delegate?.textViewDidChangeSelection?(self)
        }
        // Where TextKit lays it out, not where it estimates it: off the
        // keyboard, `scrollRangeToVisible` left a footnote's note unseen.
        if let target = rect(for: NSRange(location: range.location, length: min(1, max(0, textStorage.length - range.location)))) {
            let top = max(-adjustedContentInset.top, min(target.minY - bounds.height / 3, contentSize.height - bounds.height + adjustedContentInset.bottom))
            setContentOffset(CGPoint(x: contentOffset.x, y: top), animated: true)
            flash(rect(for: range) ?? target)
        } else {
            scrollRangeToVisible(range)
        }
    }

    /// Shows where a jump landed, as the Mac's find indicator: the text
    /// lit with the accent a moment, even when it was on screen already.
    private func flash(_ rect: CGRect) {
        let light = UIView(frame: rect.insetBy(dx: -3, dy: -1))
        light.backgroundColor = MarkdownStyler.accentColor.withAlphaComponent(0.3)
        light.layer.cornerRadius = 4
        light.isUserInteractionEnabled = false
        addSubview(light)
        UIView.animate(withDuration: 0.6, delay: 0.5, options: [.curveEaseOut]) {
            light.alpha = 0
        } completion: { _ in
            light.removeFromSuperview()
        }
    }

    /// The `[ ]` of the task whose box is at `point`.
    private func taskBox(at point: CGPoint) -> NSRange? {
        let text = textStorage.string as NSString
        guard text.length > 0, let position = closestPosition(to: point) else { return nil }
        let index = min(offset(from: beginningOfDocument, to: position), text.length - 1)
        let line = text.lineRange(for: NSRange(location: max(0, index), length: 0))
        var found: NSRange?
        let decorator = decorator
        textStorage.enumerateAttribute(.markdownDecoration, in: line) { value, range, stop in
            guard let kind = value as? String, kind == "todo" || kind == "done",
                  let box = decorator.boxRect(for: range), box.insetBy(dx: -10, dy: -10).contains(point) else { return }
            found = range
            stop.pointee = true
        }
        return found
    }

    private func toggleTask(_ marker: NSRange) {
        let text = textStorage.string as NSString
        let box = text.range(of: "[", options: [], range: marker)
        guard box.location != NSNotFound else { return }
        let state = NSRange(location: box.location + 1, length: 1)
        let done = text.substring(with: state).lowercased() == "x"
        let selection = selectedRange
        MarkdownFormat.replace([(state, done ? " " : "x")], in: self, select: selection)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: Images

    /// The folder image paths start from; nil shows no images.
    var imageBase: URL? {
        didSet { if imageBase != oldValue { forgetImages() } }
    }
    var resolveImage: ((String) -> URL?)?
    /// The note's images, loaded.
    private var images: [URL: UIImage] = [:]
    /// Those on their way.
    private var loadingImages: Set<URL> = []
    private static let imagePixels = 1600

    func forgetImages() {
        images = [:]
        loadingImages = []
    }

    /// Finds an image at the width of the page, or at the width written
    /// after a bar, as Obsidian's `![[photo.png|300]]`.
    var imageLayout: MarkdownStyler.ImageLayout? {
        guard imageBase != nil else { return nil }
        let width = max(80, bounds.width - textContainerInset.left - textContainerInset.right - 2 * textContainer.lineFragmentPadding)
        return { [weak self] source in
            let (name, wanted) = MarkdownStyler.imageWidth(in: source)
            guard let self, let image = image(named: name),
                  let size = MarkdownStyler.imageSize(image.size, wanted: wanted, width: width) else { return nil }
            return (image, size)
        }
    }

    /// The image a source names, from the vault, iCloud or the web. One
    /// not read yet shows once it is, which styles the text again.
    private func image(named name: String) -> UIImage? {
        guard let url = resolveImage?(name) else { return nil }
        if let loaded = images[url] { return loaded }
        if let cached = CoverCache.shared.cached(url, maxPixel: Self.imagePixels) {
            images[url] = cached
            return cached
        }
        guard loadingImages.insert(url).inserted else { return nil }
        Task { [weak self] in
            let image = await CoverCache.shared.load(url, maxPixel: Self.imagePixels)
            // For another note since: that one loads its own.
            guard let self, loadingImages.remove(url) != nil else { return }
            guard let image else { return }
            images[url] = image
            MarkdownStyler.style(self)
        }
        return nil
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), UIPasteboard.general.hasImages {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        if pasteboard.hasImages, !pasteboard.hasStrings, let onPasteImage {
            if let png = pasteboard.data(forPasteboardType: "public.png") {
                onPasteImage(png, "png")
                return
            }
            if let jpeg = pasteboard.data(forPasteboardType: "public.jpeg") {
                onPasteImage(jpeg, "jpg")
                return
            }
            if let image = pasteboard.image, let jpeg = image.jpegData(compressionQuality: 0.85) {
                onPasteImage(jpeg, "jpg")
                return
            }
        }
        super.paste(sender)
    }
}

/// Decides whether a tap is on a mark.
@MainActor
private final class MarkTapDelegate: NSObject, UIGestureRecognizerDelegate {
    let isOnMark: (CGPoint) -> Bool

    init(isOnMark: @escaping (CGPoint) -> Bool) {
        self.isOnMark = isOnMark
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        isOnMark(recognizer.location(in: recognizer.view))
    }
}

/// Draws the marks of the text over it; touches go through to the text.
private final class DecorationView: UIView {
    var drawing: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        drawing?()
    }
}

/// The iPhone's side of `MarkdownStyler`: while the keyboard is up, the
/// line holding the caret keeps its syntax visible; with it down, none
/// does.
extension MarkdownStyler {
    static func activeLine(of textView: UITextView) -> NSRange? {
        guard textView.isFirstResponder else { return nil }
        let text = textView.textStorage.string as NSString
        let caret = textView.selectedRange.location
        return text.length == 0 ? NSRange(location: 0, length: 0)
            : text.lineRange(for: NSRange(location: min(caret, max(0, text.length - 1)), length: 0))
    }

    #if DEBUG || SCRIPTED_RUNS
    /// How many times the whole note was styled, for the benchmark.
    static var wholeNoteStyles = 0
    #endif

    /// Styles the whole text, or only `lines` and what must go with them.
    static func style(_ textView: UITextView, lines: [NSRange]? = nil) {
        let storage = textView.textStorage
        let targets = targets(for: lines, in: storage)
        #if DEBUG || SCRIPTED_RUNS
        if targets.contains(where: { $0.length == storage.length && $0.length > 0 }) { wholeNoteStyles += 1 }
        #endif
        let active = activeLine(of: textView)
        let editor = textView as? PastingTextView
        let images = editor?.imageLayout
        let diagrams = editor?.diagramLayout
        editor?.prepareTableLayouts()
        storage.beginEditing()
        for target in targets {
            apply(to: storage, in: target, activeLine: active, images: images, tables: editor?.tableLayouts, diagrams: diagrams)
        }
        editor?.folds.refresh(storage, caretLine: active)
        storage.endEditing()
        textView.typingAttributes = baseAttributes
        (textView as? PastingTextView)?.decorationsChanged()
    }
}
