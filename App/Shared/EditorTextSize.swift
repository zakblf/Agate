#if os(macOS)
import AppKit
import Observation

/// The size of the editor's text on the Mac, in points: 15 unless changed
/// in Settings or with ⌘+, ⌘− and ⌘0. The iPhone follows the system's
/// text size instead (Dynamic Type).
@MainActor @Observable
final class EditorTextSize {
    static let shared = EditorTextSize()
    static let standard: CGFloat = 15
    static let range: ClosedRange<CGFloat> = 11...28
    /// Posted once the new fonts are made: each editor styles its note again.
    static let didChange = Notification.Name("AgateEditorTextSizeDidChange")
    private static let key = "editorTextSize"

    var size: CGFloat {
        didSet {
            let clamped = min(max(size.rounded(), Self.range.lowerBound), Self.range.upperBound)
            // Set within its own observer, the size is not observed again.
            if clamped != size { size = clamped }
            guard size != oldValue else { return }
            UserDefaults.standard.set(Double(size), forKey: Self.key)
            MarkdownStyler.setBodySize(size)
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    private init() {
        let saved = CGFloat(UserDefaults.standard.double(forKey: Self.key))
        size = Self.range.contains(saved) ? saved.rounded() : Self.standard
    }

    var canGrow: Bool { size < Self.range.upperBound }
    var canShrink: Bool { size > Self.range.lowerBound }

    func grow() { size += 1 }
    func shrink() { size -= 1 }
    func reset() { size = Self.standard }
}

/// Whether the Mac's editors show their notes as plain Markdown, every
/// mark in sight, in the code font: View › Show Markdown Source (⌥⌘U).
@MainActor @Observable
final class MarkdownSource {
    static let shared = MarkdownSource()
    static let didChange = Notification.Name("AgateMarkdownSourceDidChange")

    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    private init() {}
}
#endif
