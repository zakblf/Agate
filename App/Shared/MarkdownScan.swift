import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Facts about a note's whole text that the styling and the editor ask for
/// at each key: whether it has a code fence, math, a table, a diagram or a
/// fold, and where its code and math blocks are. Reading a 100 KB note for
/// each of them took about 5 ms a key (H1 in docs/perf/HOTSPOTS.md).
///
/// The facts are kept for each text storage and brought up to date by the
/// edits the editor announces before they land (`willEdit`), which only
/// read the text around the edit. Any other edit, or one that may open or
/// close a block, forgets them: they are read again when next asked, as
/// they were before at every key.
@MainActor
final class MarkdownScan {
    enum Needle: String, CaseIterable {
        case backticks = "```"
        case tildes = "~~~"
        case dollars = "$$"
        case pipe = "|"
        case details = "<details"
        case mermaid = "mermaid"

        var options: NSString.CompareOptions {
            self == .details || self == .mermaid ? [.literal, .caseInsensitive] : .literal
        }
        var length: Int { (rawValue as NSString).length }
    }

    private static let scans = NSMapTable<NSTextStorage, MarkdownScan>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)

    /// The facts of `storage`'s text.
    static func of(_ storage: NSTextStorage) -> MarkdownScan {
        if let scan = scans.object(forKey: storage) { return scan }
        let scan = MarkdownScan(storage)
        scans.setObject(scan, forKey: storage)
        return scan
    }

    private weak var storage: NSTextStorage?
    /// Whether each needle is in the text, for those asked about.
    private var found: [Needle: Bool] = [:]
    /// The lines that open or close a code block.
    private var fenceCount: Int?
    /// The code and math blocks.
    private var blockRanges: [NSRange]?
    private var announced: Announced?
    nonisolated(unsafe) private var observer: NSObjectProtocol?

    /// An edit about to land, and what it may change.
    private struct Announced {
        var range: NSRange
        var delta: Int
        /// Needles found before that the edit may remove.
        var touched: Set<Needle>
        /// The lines edited and the new text have no "`", "~" or "$": the
        /// blocks stay as they are, moved by the edit.
        var keepsBlocks: Bool
    }

    private init(_ storage: NSTextStorage) {
        self.storage = storage
        // Posted on the thread that edits, the main one for a text view.
        observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.edited() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Facts

    func contains(_ needle: Needle) -> Bool {
        forgetWhileEditing()
        if let value = found[needle] { return value }
        guard let storage else { return false }
        let value = (storage.string as NSString).range(of: needle.rawValue, options: needle.options).location != NSNotFound
        found[needle] = value
        return value
    }

    /// The lines that open or close a code block, counted by `count` when
    /// not known.
    func fences(_ count: () -> Int) -> Int {
        forgetWhileEditing()
        if let fenceCount { return fenceCount }
        let value = count()
        fenceCount = value
        return value
    }

    /// The code and math blocks, found by `find` when not known.
    func blocks(_ find: () -> [NSRange]) -> [NSRange] {
        forgetWhileEditing()
        if let blockRanges { return blockRanges }
        let value = find()
        blockRanges = value
        return value
    }

    #if DEBUG || SCRIPTED_RUNS
    /// The facts kept that differ from the text read again: none when the
    /// edits followed were followed right. For the benchmark's check.
    func staleFacts(fences count: () -> Int, blocks find: () -> [NSRange]) -> [String] {
        guard let storage else { return [] }
        let text = storage.string as NSString
        var stale: [String] = []
        for (needle, value) in found
        where (text.range(of: needle.rawValue, options: needle.options).location != NSNotFound) != value {
            stale.append(needle.rawValue)
        }
        if let fenceCount, fenceCount != count() { stale.append("fence count") }
        if let blockRanges, blockRanges != find() { stale.append("blocks") }
        return stale
    }
    #endif

    // MARK: Edits

    /// Called by the editor before an edit lands, while the text it
    /// replaces is still there.
    func willEdit(_ range: NSRange, replacement: String) {
        guard let storage else { return }
        let text = storage.string as NSString
        guard NSMaxRange(range) <= text.length else {
            announced = nil
            return
        }
        var touched = Set<Needle>()
        for needle in Needle.allCases where found[needle] == true {
            let window = Self.window(around: range, margin: needle.length - 1, length: text.length)
            if text.range(of: needle.rawValue, options: needle.options, range: window).location != NSNotFound {
                touched.insert(needle)
            }
        }
        let line = text.lineRange(for: range)
        announced = Announced(
            range: range, delta: (replacement as NSString).length - range.length, touched: touched,
            keepsBlocks: !Self.mayMakeBlocks(text, in: line) && !Self.mayMakeBlocks(replacement as NSString, in: nil))
    }

    private func edited() {
        guard let storage, storage.editedMask.contains(.editedCharacters) else { return }
        let edit = announced
        announced = nil
        guard let edit, storage.editedRange.location == edit.range.location, storage.changeInLength == edit.delta else {
            forget()
            return
        }
        let text = storage.string as NSString
        for needle in Needle.allCases {
            guard let was = found[needle] else { continue }
            if edit.touched.contains(needle) {
                found[needle] = nil
            } else if !was {
                let window = Self.window(around: storage.editedRange, margin: needle.length - 1, length: text.length)
                if text.range(of: needle.rawValue, options: needle.options, range: window).location != NSNotFound {
                    found[needle] = true
                }
            }
        }
        if edit.keepsBlocks {
            blockRanges = blockRanges?.map { Self.move($0, by: edit) }
        } else {
            fenceCount = nil
            blockRanges = nil
        }
    }

    /// Asked between an edit of the characters and its end, the facts
    /// kept are older than the text: they are read from the text instead.
    private func forgetWhileEditing() {
        if storage?.editedMask.contains(.editedCharacters) == true { forget() }
    }

    private func forget() {
        found = [:]
        fenceCount = nil
        blockRanges = nil
    }

    /// `range` widened by `margin` on each side, within the text.
    private static func window(around range: NSRange, margin: Int, length: Int) -> NSRange {
        let start = max(0, range.location - margin)
        let end = min(length, NSMaxRange(range) + margin)
        return NSRange(location: start, length: max(0, end - start))
    }

    private static let blockMarks = CharacterSet(charactersIn: "`~$")

    /// Whether `text`, or its `range`, has a character that can open or
    /// close a code or math block. Searched in place: walked as Swift
    /// characters, a long line took as long as styling it at each key.
    private static func mayMakeBlocks(_ text: NSString, in range: NSRange?) -> Bool {
        let range = range ?? NSRange(location: 0, length: text.length)
        return text.rangeOfCharacter(from: blockMarks, options: .literal, range: range).location != NSNotFound
    }

    /// A block after an edit that kept it: moved when after the edit,
    /// longer or shorter when the edit is inside it.
    private static func move(_ block: NSRange, by edit: Announced) -> NSRange {
        if block.location >= NSMaxRange(edit.range) {
            return NSRange(location: block.location + edit.delta, length: block.length)
        }
        if NSMaxRange(block) <= edit.range.location { return block }
        return NSRange(location: block.location, length: max(0, block.length + edit.delta))
    }
}
