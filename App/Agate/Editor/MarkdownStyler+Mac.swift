import AppKit

/// The Mac's side of `MarkdownStyler`: the line holding the caret keeps
/// its syntax visible, and only the lines that changed are styled again.
extension MarkdownStyler {
    /// The line holding the caret, where Markdown syntax stays visible.
    static func activeLine(of textView: NSTextView) -> NSRange {
        let text = textView.string as NSString
        let caret = textView.selectedRange().location
        return text.length == 0 ? NSRange(location: 0, length: 0)
            : text.lineRange(for: NSRange(location: min(caret, max(0, text.length - 1)), length: 0))
    }

    /// Styles the whole text, or only `lines` and the code blocks and
    /// tables they are in: every other syntax stays on one line, so
    /// restyling the lines that changed is enough and typing stays fast in
    /// long notes.
    static func style(_ textView: NSTextView, lines: [NSRange]? = nil) {
        guard let storage = textView.textStorage else { return }
        let targets = targets(for: lines, in: storage)
        #if DEBUG || SCRIPTED_RUNS
        if BenchmarkMode.isActive {
            print("BENCH-STYLE \(lines == nil ? "whole note" : "\(lines!.count) lines"): \(targets.count) ranges, "
                + "\(targets.reduce(0) { $0 + $1.length }) characters")
        }
        #endif
        // Plain Markdown: nothing hidden, nothing drawn over the text.
        if MarkdownSource.shared.isShown {
            storage.beginEditing()
            for target in targets { storage.setAttributes(sourceAttributes, range: target) }
            (textView as? MarkdownTextView)?.folds.refresh(storage, caretLine: nil, isShown: false)
            storage.endEditing()
            textView.typingAttributes = sourceAttributes
            textView.setNeedsDisplay(textView.visibleRect)
            (textView as? MarkdownTextView)?.layoutTables()
            return
        }
        let active = activeLine(of: textView)
        let editor = textView as? MarkdownTextView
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
        // Bullets, boxes, lines and images are drawn by the text view;
        // tables have their editors, placed near the screen first after a
        // key typed.
        textView.setNeedsDisplay(textView.visibleRect)
        (textView as? MarkdownTextView)?.layoutTables(nearScreenOnly: lines != nil)
    }
}
