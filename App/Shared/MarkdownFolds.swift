#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Sections under a heading and `<details>` blocks folded away, the same on
/// the Mac and the iPhone. Their lines stay in the note and are left out of
/// the layout: TextKit skips the paragraphs this delegate refuses, so a
/// folded section costs nothing to draw however long it is.
///
/// A fold is kept on its heading's or `<details>` line, as `.markdownFolded`
/// (set by the reader, kept by `MarkdownStyler` as it styles) and moves with
/// the text as it is edited. A `<details>` block is folded until opened,
/// unless written `<details open>`. The lines folded away carry
/// `.markdownFoldedAway`, which TextKit reads off each paragraph: set or
/// cleared, the lines are laid out again, and only they.
@MainActor
final class MarkdownFolds: NSObject {
    /// Until a heading is folded, a note without `<details>` has nothing
    /// to work out as it is typed.
    private var mayHaveFoldedHeadings = false
    private var hasHidden = false

    /// What folds at a line, set by `MarkdownStyler` on the line's first
    /// character.
    enum Kind: String {
        case heading, details, openDetails
        /// A ```mermaid block showing its diagram: its code is folded away
        /// until the caret is in it (`MarkdownStyler`), whatever the reader did.
        case diagram
    }

    /// TextKit asks it which paragraphs to lay out.
    func attach(to manager: NSTextContentManager?) {
        (manager as? NSTextContentStorage)?.delegate = self
    }

    // MARK: Folding

    /// The heading or `<details>` line that `location` folds with: its own
    /// line, or else the heading of the section it is in (`orSection`).
    func owner(at location: Int, in storage: NSTextStorage, orSection: Bool) -> Int? {
        let text = storage.string as NSString
        guard text.length > 0 else { return nil }
        if let own = chevronOwner(at: location, in: storage) { return own }
        guard orSection else { return nil }
        let line = text.lineRange(for: NSRange(location: min(location, text.length - 1), length: 0))
        return marks(in: storage, range: NSRange(location: 0, length: line.location)).last { $0.kind == .heading }?.location
    }

    /// The fold whose chevron is beside the line at `location`: the line's
    /// own, or the `<details>` over a `<summary>` line.
    func chevronOwner(at location: Int, in storage: NSTextStorage) -> Int? {
        let text = storage.string as NSString
        guard text.length > 0 else { return nil }
        let line = text.lineRange(for: NSRange(location: min(location, text.length - 1), length: 0))
        if let own = marks(in: storage, range: line).first { return own.kind == .diagram ? nil : own.location }
        guard line.location > 0 else { return nil }
        let above = text.lineRange(for: NSRange(location: line.location - 1, length: 0))
        guard let mark = marks(in: storage, range: above).first, mark.kind != .diagram,
              Self.titleLine(of: mark.location, in: text) == line else { return nil }
        return mark.location
    }

    func isFolded(_ owner: Int, in storage: NSTextStorage) -> Bool {
        guard owner < storage.length, let kind = kind(at: owner, in: storage) else { return false }
        return Self.isFolded(kind, storage.attribute(.markdownFolded, at: owner, effectiveRange: nil) as? Bool)
    }

    /// Folds or unfolds `owner`'s section or block; nil turns it over.
    func setFolded(_ folded: Bool?, _ owner: Int, in storage: NSTextStorage) {
        guard owner < storage.length, let kind = kind(at: owner, in: storage) else { return }
        let value = folded ?? !isFolded(owner, in: storage)
        if kind == .heading, value { mayHaveFoldedHeadings = true }
        storage.beginEditing()
        storage.addAttribute(.markdownFolded, value: value, range: NSRange(location: owner, length: 1))
        refresh(storage, caretLine: nil, isShown: true)
        storage.endEditing()
    }

    /// Opens every fold.
    func unfoldAll(in storage: NSTextStorage) {
        storage.beginEditing()
        for mark in marks(in: storage, range: NSRange(location: 0, length: storage.length)) {
            storage.addAttribute(.markdownFolded, value: false, range: NSRange(location: mark.location, length: 1))
        }
        refresh(storage, caretLine: nil, isShown: true)
        storage.endEditing()
    }

    /// Whether `location` is folded away.
    func isHidden(_ location: Int, in storage: NSTextStorage) -> Bool {
        hasHidden && location < storage.length && storage.attribute(.markdownFoldedAway, at: location, effectiveRange: nil) != nil
    }

    // MARK: Keeping up with the text

    /// Brings the lines folded away up to date with the text, after it is
    /// styled and in the same editing. A fold the caret's line is in opens,
    /// so what Find, VoiceOver or the arrows reach is shown; with the
    /// Markdown source shown (`isShown` false), nothing is folded.
    func refresh(_ storage: NSTextStorage, caretLine: NSRange?, isShown: Bool = true) {
        let text = storage.string as NSString
        let full = NSRange(location: 0, length: text.length)
        let scan = MarkdownScan.of(storage)
        let hasDetails = scan.contains(.details) || scan.contains(.mermaid)
        guard isShown, mayHaveFoldedHeadings || hasDetails else {
            if hasHidden { storage.removeAttribute(.markdownFoldedAway, range: full) }
            hasHidden = false
            return
        }
        var hidden = hiddenRanges(in: storage)
        // The caret's line opens its fold, and the folds it is under.
        if let caretLine, caretLine.location < text.length {
            var opened = false
            for (body, owner) in hidden where NSLocationInRange(caretLine.location, body) && kind(at: owner, in: storage) != .diagram {
                storage.addAttribute(.markdownFolded, value: false, range: NSRange(location: owner, length: 1))
                opened = true
            }
            if opened { hidden = hiddenRanges(in: storage) }
        }
        if !hidden.contains(where: { kind(at: $0.owner, in: storage) == .heading }) { mayHaveFoldedHeadings = false }
        // Only what changed is set, as each change lays its lines out again.
        let wanted = merged(hidden.map { $0.body })
        var present: [NSRange] = []
        if hasHidden {
            storage.enumerateAttribute(.markdownFoldedAway, in: full) { value, range, _ in
                if value != nil { present.append(range) }
            }
        }
        guard present != wanted else { return }
        for range in present { storage.removeAttribute(.markdownFoldedAway, range: range) }
        for range in wanted { storage.addAttribute(.markdownFoldedAway, value: true, range: range) }
        hasHidden = !wanted.isEmpty
    }

    private struct Mark {
        let location: Int
        let kind: Kind
    }

    private func marks(in storage: NSTextStorage, range: NSRange) -> [Mark] {
        var marks: [Mark] = []
        storage.enumerateAttribute(.markdownFoldable, in: range) { value, run, _ in
            guard let raw = value as? String, let kind = Kind(rawValue: raw) else { return }
            marks.append(Mark(location: run.location, kind: kind))
        }
        return marks
    }

    private func kind(at location: Int, in storage: NSTextStorage) -> Kind? {
        (storage.attribute(.markdownFoldable, at: location, effectiveRange: nil) as? String).flatMap(Kind.init(rawValue:))
    }

    private static func isFolded(_ kind: Kind, _ value: Bool?) -> Bool {
        kind == .diagram || (value ?? (kind == .details))
    }

    private static let detailsEnd = try! NSRegularExpression(
        pattern: "^[ \\t]*</details>[ \\t]*$", options: [.anchorsMatchLines, .caseInsensitive])
    private static let summaryLine = try! NSRegularExpression(pattern: "^[ \\t]*<summary>", options: [.caseInsensitive])

    /// Every folded body, with the line it folds under.
    private func hiddenRanges(in storage: NSTextStorage) -> [(body: NSRange, owner: Int)] {
        let text = storage.string as NSString
        let all = marks(in: storage, range: NSRange(location: 0, length: text.length))
        var hidden: [(body: NSRange, owner: Int)] = []
        for (index, mark) in all.enumerated() {
            let value = storage.attribute(.markdownFolded, at: mark.location, effectiveRange: nil) as? Bool
            guard Self.isFolded(mark.kind, value) else { continue }
            var header = text.lineRange(for: NSRange(location: mark.location, length: 0))
            let end: Int
            switch mark.kind {
            case .heading:
                // To the next heading of the same level or higher.
                let level = Self.level(at: mark.location, in: text)
                end = all[(index + 1)...].first { $0.kind == .heading && Self.level(at: $0.location, in: text) <= level }?
                    .location ?? text.length
            case .diagram:
                // The rest of the block, which `.markdownDiagram` covers.
                var block = NSRange()
                guard storage.attribute(.markdownDiagram, at: mark.location, longestEffectiveRange: &block,
                                        in: NSRange(location: 0, length: text.length)) != nil else { continue }
                end = NSMaxRange(text.lineRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0)))
            case .details, .openDetails:
                // Under the summary, through `</details>`.
                header = NSUnionRange(header, Self.titleLine(of: mark.location, in: text))
                let rest = NSRange(location: NSMaxRange(header), length: text.length - NSMaxRange(header))
                guard let close = Self.detailsEnd.firstMatch(in: text as String, range: rest) else { continue }
                end = NSMaxRange(text.lineRange(for: close.range))
            }
            let body = NSRange(location: NSMaxRange(header), length: max(0, end - NSMaxRange(header)))
            if body.length > 0 { hidden.append((body: body, owner: mark.location)) }
        }
        return hidden
    }

    /// The line a fold's chevron sits beside: its own, or for a
    /// `<details>` line without its summary, the `<summary>` line under it.
    static func titleLine(of owner: Int, in text: NSString) -> NSRange {
        let line = text.lineRange(for: NSRange(location: owner, length: 0))
        guard NSMaxRange(line) < text.length,
              text.character(at: owner) != 35 /* # */,
              text.range(of: "<summary", options: [.literal, .caseInsensitive], range: line).location == NSNotFound else { return line }
        let next = text.lineRange(for: NSRange(location: NSMaxRange(line), length: 0))
        return summaryLine.firstMatch(in: text as String, options: .anchored, range: next) == nil ? line : next
    }

    private static func level(at location: Int, in text: NSString) -> Int {
        var level = 0
        while location + level < text.length, text.character(at: location + level) == 35 /* # */ { level += 1 }
        return level
    }

    /// Ranges in order, those that touch or overlap made one.
    private func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }
}

extension MarkdownFolds: @preconcurrency NSTextContentStorageDelegate {
    /// A paragraph folded away is not laid out.
    func textContentManager(_ textContentManager: NSTextContentManager, shouldEnumerate textElement: NSTextElement,
                            options: NSTextContentManager.EnumerationOptions = []) -> Bool {
        guard hasHidden, let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0 else { return true }
        return paragraph.attributedString.attribute(.markdownFoldedAway, at: 0, effectiveRange: nil) == nil
    }
}
