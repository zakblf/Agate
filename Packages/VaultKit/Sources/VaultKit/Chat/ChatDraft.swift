import Foundation

/// A base or a note named in a question with “@”.
public struct ChatMention: Codable, Sendable, Hashable, Identifiable {
    /// Its path in the vault: the base's folder, or the note's file.
    public var id: String
    public var name: String
    public var isBase: Bool

    public init(id: String, name: String, isBase: Bool) {
        self.id = id
        self.name = name
        self.isBase = isBase
    }
}

/// A question being written: its text, and the bases and notes named in it
/// as `@Name`. Offsets are in UTF-16, as a text view counts.
public struct ChatDraft: Sendable, Equatable {
    public var text: String
    /// All that was named, so what comes back with Undo is known again.
    private var known: [ChatMention]

    public init(text: String = "", mentions: [ChatMention] = []) {
        self.text = text
        known = mentions
    }

    /// The question before it is written: `mention`, then a space.
    public init(mention: ChatMention) {
        self.init(text: "@" + mention.name + " ", mentions: [mention])
    }

    /// `draft`, which knows `mention` before its text names it.
    public init(naming mention: ChatMention, in draft: ChatDraft) {
        self.init(text: draft.text, mentions: draft.known + [mention])
    }

    /// What the text names, in its order, once each.
    public var mentions: [ChatMention] {
        var seen = Set<String>()
        return ranges.map(\.mention).filter { seen.insert($0.id).inserted }
    }

    /// Where the text names something: `@` and the whole name.
    public var ranges: [(mention: ChatMention, range: NSRange)] {
        ChatMention.ranges(of: known, in: text)
    }

    public var isEmpty: Bool { text.isEmpty }

    /// Whether it says more than what it is about.
    public var hasQuestion: Bool {
        let rest = NSMutableString(string: text)
        for (_, range) in ranges.reversed() { rest.deleteCharacters(in: range) }
        return !(rest as String).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The name being typed after an `@` that ends at `caret`, and where
    /// it is, `@` included; nil anywhere else.
    public func query(at caret: Int) -> (text: String, range: NSRange)? {
        let string = text as NSString
        guard caret > 0, caret <= string.length else { return nil }
        let at = string.range(of: "@", options: .backwards, range: NSRange(location: 0, length: caret))
        guard at.location != NSNotFound, !ranges.contains(where: { $0.range.location == at.location }) else { return nil }
        // Not an email address.
        if at.location > 0, let before = Unicode.Scalar(string.character(at: at.location - 1)),
           !CharacterSet.whitespacesAndNewlines.contains(before), !CharacterSet.punctuationCharacters.contains(before) {
            return nil
        }
        let query = string.substring(with: NSRange(location: at.location + 1, length: caret - at.location - 1))
        guard query.count <= 40, !query.hasPrefix(" "), !query.contains(where: \.isNewline) else { return nil }
        return (query, NSRange(location: at.location, length: caret - at.location))
    }

    /// What Backspace takes at `caret`: the whole name there, with the
    /// space after it; nil where it takes one character.
    public func mentionBehind(_ caret: Int) -> NSRange? {
        let string = text as NSString
        guard caret > 0, caret <= string.length else { return nil }
        for (_, range) in ranges {
            let end = range.location + range.length
            if end == caret { return range }
            if end + 1 == caret, string.character(at: end) == 0x20 {
                return NSRange(location: range.location, length: range.length + 1)
            }
        }
        return nil
    }

    /// Writes `mention` in place of `range`, a space after it; gives where
    /// the caret goes.
    public mutating func insert(_ mention: ChatMention, at range: NSRange) -> Int {
        let string = text as NSString
        let end = range.location + range.length
        let isSpaced = end < string.length && string.character(at: end) == 0x20
        let name = "@" + mention.name
        if !known.contains(mention) { known.append(mention) }
        text = string.replacingCharacters(in: range, with: isSpaced ? name : name + " ")
        return range.location + (name as NSString).length + 1
    }
}

extension ChatMention {
    /// Where `text` names one of `mentions`: the longest name that is
    /// there, so “@Dune Messiah” is never “@Dune”.
    public static func ranges(of mentions: [ChatMention], in text: String) -> [(mention: ChatMention, range: NSRange)] {
        guard !mentions.isEmpty else { return [] }
        let string = text as NSString
        let longest = mentions.filter { !$0.name.isEmpty }.sorted { $0.name.utf16.count > $1.name.utf16.count }
        var found: [(mention: ChatMention, range: NSRange)] = []
        var start = 0
        while start < string.length {
            let at = string.range(of: "@", range: NSRange(location: start, length: string.length - start))
            guard at.location != NSNotFound else { break }
            start = at.location + 1
            for mention in longest {
                let range = NSRange(location: at.location, length: mention.name.utf16.count + 1)
                let end = range.location + range.length
                guard end <= string.length, string.substring(with: range) == "@" + mention.name else { continue }
                if end < string.length, let next = Unicode.Scalar(string.character(at: end)),
                   CharacterSet.alphanumerics.contains(next) { continue }
                found.append((mention, range))
                start = end
                break
            }
        }
        return found
    }
}
