import AppKit
import SwiftUI
import VaultKit

/// A monospaced text view with every automatic substitution off, so "---"
/// stays three hyphens and quotes stay straight (SwiftUI's TextEditor turns
/// them into an em dash and curly quotes, which breaks the frontmatter).
struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// Puts text where the cursor is, from a button beside the editor.
    var inserter: TextInserter?

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView()
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        textView.string = text
        Carets.paint(textView)
        inserter?.textView = textView
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.quietScrollers()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }

    /// Types text at the cursor of the editor it is given to, as if typed,
    /// so Undo takes it back.
    @MainActor
    final class TextInserter {
        fileprivate weak var textView: NSTextView?

        func insert(_ text: String) {
            guard let textView else { return }
            textView.window?.makeFirstResponder(textView)
            textView.insertText(text, replacementRange: textView.selectedRange())
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
