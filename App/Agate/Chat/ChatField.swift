import AppKit
import SwiftUI
import VaultKit

/// The text of the question, the names after “@” in the accent, each taken
/// out whole by Backspace. As tall as its text, up to eight lines.
struct ChatField: NSViewRepresentable {
    enum Key { case up, down, tab, escape, enter }

    @Binding var draft: ChatDraft
    /// Over and under the text.
    let inset: CGFloat
    let handle: Handle
    /// As soon as it shows.
    let takesFocus: Bool
    /// Where the caret is, as it moves or the text changes; nil when text
    /// is selected.
    let moved: (Int?) -> Void
    /// A key the chat may take; true when it did.
    let pressed: (Key) -> Bool

    static let font = NSFont.systemFont(ofSize: Theme.chatSize)
    static let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
    private static let maxLines: CGFloat = 8

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1, for its temporary attributes: the names are colored
        // without touching the text, nor what Undo keeps.
        let textView = FieldTextView(usingTextLayoutManager: false)
        textView.takesFocus = takesFocus
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.font = Self.font
        textView.textColor = .labelColor
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: inset)
        textView.setAccessibilityLabel(String(localized: "Question"))
        Carets.paint(textView)
        handle.textView = textView
        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.verticalScrollElasticity = .none
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.textContainerInset.height != inset { textView.textContainerInset.height = inset }
        if textView.string != draft.text, !textView.hasMarkedText() {
            context.coordinator.isUpdating = true
            textView.string = draft.text
            textView.setSelectedRange(NSRange(location: (draft.text as NSString).length, length: 0))
            context.coordinator.undo.removeAllActions()
            context.coordinator.isUpdating = false
        }
        Self.color(textView, draft: draft)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width < .infinity else { return nil }
        let text = draft.text.isEmpty || draft.text.hasSuffix("\n") ? draft.text + " " : draft.text
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.font])
        let lines = max(1, (bounds.height / Self.lineHeight).rounded())
        return CGSize(width: width, height: min(lines, Self.maxLines) * Self.lineHeight + inset * 2)
    }

    /// The names in the accent.
    fileprivate static func color(_ textView: NSTextView, draft: ChatDraft) {
        guard let layout = textView.layoutManager else { return }
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        guard textView.string == draft.text else { return }
        for (_, range) in draft.ranges {
            layout.addTemporaryAttribute(.foregroundColor, value: AccentChoice.current.color, forCharacterRange: range)
        }
    }

    /// The field's text view, for what is done to it from outside.
    @MainActor
    final class Handle {
        fileprivate weak var textView: NSTextView?

        func focus() {
            guard let textView else { return }
            textView.window?.makeFirstResponder(textView)
        }

        /// Names something in the text, as if typed, so Undo takes it back.
        func insert(_ mention: ChatMention, at range: NSRange, in draft: Binding<ChatDraft>) {
            guard let textView else { return }
            var written = draft.wrappedValue
            guard range.location + range.length <= (written.text as NSString).length else { return }
            let caret = written.insert(mention, at: range)
            let whole = NSRange(location: 0, length: (textView.string as NSString).length)
            // Known before the text view says it changed.
            draft.wrappedValue = ChatDraft(naming: mention, in: draft.wrappedValue)
            guard textView.shouldChangeText(in: whole, replacementString: written.text) else { return }
            textView.textStorage?.replaceCharacters(in: whole, with: written.text)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: caret, length: 0))
            focus()
        }
    }

    private final class FieldTextView: NSTextView {
        /// Takes the keys as soon as it is in the window.
        var takesFocus = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if takesFocus { window?.makeFirstResponder(self) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatField
        /// While the text is set from the draft, not typed.
        var isUpdating = false
        /// The field's own: what is typed here is not the page's to undo.
        let undo = UndoManager()

        init(_ parent: ChatField) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView else { return }
            parent.draft.text = textView.string
            ChatField.color(textView, draft: parent.draft)
            report(textView)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView,
                  // Told again once the text has changed.
                  textView.string == parent.draft.text else { return }
            report(textView)
        }

        private func report(_ textView: NSTextView) {
            let selection = textView.selectedRange()
            parent.moved(selection.length == 0 ? selection.location : nil)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // The keys of an input method are its own.
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                return parent.pressed(.up)
            case #selector(NSResponder.moveDown(_:)):
                return parent.pressed(.down)
            case #selector(NSResponder.insertTab(_:)):
                if !parent.pressed(.tab) { textView.window?.selectNextKeyView(nil) }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.pressed(.escape)
            case #selector(NSResponder.insertNewline(_:)):
                // Shift-Return starts a line.
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
                return parent.pressed(.enter)
            case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteWordBackward(_:)):
                let selection = textView.selectedRange()
                guard selection.length == 0, let range = parent.draft.mentionBehind(selection.location) else { return false }
                textView.insertText("", replacementRange: range)
                return true
            default:
                return false
            }
        }
    }
}
