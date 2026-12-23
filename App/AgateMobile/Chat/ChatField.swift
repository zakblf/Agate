import SwiftUI
import UIKit
import VaultKit

/// The text of the question, the names after “@” in the accent, each taken
/// out whole by Backspace. As tall as its text, up to six lines. Return
/// starts a line; with a keyboard attached, the keys are the Mac's.
struct ChatField: UIViewRepresentable {
    enum Key { case up, down, tab, escape, enter }

    @Binding var draft: ChatDraft
    /// Over and under the text.
    let inset: CGFloat
    let handle: Handle
    /// As soon as it shows, the keyboard with it.
    let takesFocus: Bool
    /// Where the caret is, as it moves or the text changes; nil when text
    /// is selected.
    let moved: (Int?) -> Void
    /// A key the chat may take; true when it did.
    let pressed: (Key) -> Bool

    /// `Theme.chat`, no larger than its capsule holds.
    static var font: UIFont {
        UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16), maximumPointSize: 22)
    }
    static var lineHeight: CGFloat { ceil(font.lineHeight) }
    private static let maxLines: CGFloat = 6

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let textView = FieldTextView()
        textView.takesFocus = takesFocus
        textView.pressed = { context.coordinator.parent.pressed($0) }
        textView.delegate = context.coordinator
        textView.backgroundColor = .clear
        textView.textContainer.lineFragmentPadding = 0
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.alwaysBounceVertical = false
        textView.showsVerticalScrollIndicator = false
        textView.accessibilityLabel = String(localized: "Question")
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        handle.textView = textView
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        let insets = UIEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        if textView.textContainerInset != insets { textView.textContainerInset = insets }
        textView.tintColor = AccentChoice.current.color
        if textView.text != draft.text, textView.markedTextRange == nil {
            context.coordinator.isUpdating = true
            textView.text = draft.text
            textView.selectedRange = NSRange(location: (draft.text as NSString).length, length: 0)
            context.coordinator.isUpdating = false
        }
        Self.color(textView, draft: draft)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width < .infinity else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let one = Self.lineHeight + inset * 2
        return CGSize(width: width, height: min(max(ceil(height), one), one + Self.lineHeight * (Self.maxLines - 1)))
    }

    /// The names in the accent.
    fileprivate static func color(_ textView: UITextView, draft: ChatDraft) {
        // What an input method is composing keeps its own look.
        guard textView.markedTextRange == nil else { return }
        let plain: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
        let text = textView.textStorage
        text.beginEditing()
        text.setAttributes(plain, range: NSRange(location: 0, length: text.length))
        if textView.text == draft.text {
            for (_, range) in draft.ranges { text.addAttribute(.foregroundColor, value: AccentChoice.current.color, range: range) }
        }
        text.endEditing()
        textView.typingAttributes = plain
    }

    /// The field's text view, for what is done to it from outside.
    @MainActor
    final class Handle {
        fileprivate weak var textView: UITextView?

        func focus() { textView?.becomeFirstResponder() }
        func leave() { textView?.resignFirstResponder() }

        /// Names something in the text, the caret after it.
        func insert(_ mention: ChatMention, at range: NSRange, in draft: Binding<ChatDraft>) {
            guard let textView else { return }
            var written = draft.wrappedValue
            guard range.location + range.length <= (written.text as NSString).length else { return }
            let caret = written.insert(mention, at: range)
            textView.text = written.text
            textView.selectedRange = NSRange(location: caret, length: 0)
            draft.wrappedValue = written
            focus()
        }
    }

    private final class FieldTextView: UITextView {
        var pressed: (Key) -> Bool = { _ in false }
        var takesFocus = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard takesFocus, window != nil else { return }
            takesFocus = false
            // Past the update that shows it, which the caret would change.
            DispatchQueue.main.async { [weak self] in self?.becomeFirstResponder() }
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if markedTextRange == nil, let key = presses.first?.key.flatMap(Self.key), pressed(key) { return }
            super.pressesBegan(presses, with: event)
        }

        private static func key(_ key: UIKey) -> Key? {
            switch key.keyCode {
            case .keyboardUpArrow: .up
            case .keyboardDownArrow: .down
            case .keyboardTab: .tab
            case .keyboardEscape: .escape
            // Shift-Return starts a line.
            case .keyboardReturnOrEnter where !key.modifierFlags.contains(.shift): .enter
            default: nil
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ChatField
        /// While the text is set from the draft, not typed.
        var isUpdating = false

        init(_ parent: ChatField) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            guard !isUpdating else { return }
            parent.draft.text = textView.text
            ChatField.color(textView, draft: parent.draft)
            report(textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            // Told again once the text has changed.
            guard !isUpdating, textView.text == parent.draft.text else { return }
            report(textView)
        }

        private func report(_ textView: UITextView) {
            let selection = textView.selectedRange
            parent.moved(selection.length == 0 ? selection.location : nil)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Backspace behind a name takes all of it.
            guard text.isEmpty, range.length == 1, textView.selectedRange.length == 0, textView.markedTextRange == nil,
                  let name = parent.draft.mentionBehind(range.location + range.length),
                  let start = textView.position(from: textView.beginningOfDocument, offset: name.location),
                  let end = textView.position(from: start, offset: name.length),
                  let whole = textView.textRange(from: start, to: end) else { return true }
            textView.replace(whole, withText: "")
            textViewDidChange(textView)
            return false
        }
    }
}
