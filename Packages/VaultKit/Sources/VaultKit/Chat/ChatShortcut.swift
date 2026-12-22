import Foundation

/// A question kept to be asked again in one click: a pill of the empty
/// chat, a row of the list “/” opens.
public struct ChatShortcut: Codable, Sendable, Hashable, Identifiable {
    /// Where it is proposed.
    public enum Place: Codable, Sendable, Hashable {
        case everywhere
        /// Any base, any note, or neither.
        case tables, notes, home
        /// One base and its notes.
        case base(id: String, name: String)
    }

    public var id: String
    public var title: String
    /// An emoji or a symbol's name, as a base's icon.
    public var icon: String
    /// What is asked, “@This” where what is open is named.
    public var question: String
    /// What else the question names.
    public var mentions: [ChatMention]
    public var place: Place

    public init(
        id: String = UUID().uuidString, title: String = "", icon: String = "star", question: String = "",
        mentions: [ChatMention] = [], place: Place = .everywhere
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.question = question
        self.mentions = mentions
        self.place = place
    }

    /// A question already asked: what it names first is now “@This”.
    public init(keeping question: String, mentions: [ChatMention], place: Place) {
        let named = ChatMention.ranges(of: mentions, in: question)
        guard let first = named.first?.mention else {
            self.init(question: question, place: place)
            return
        }
        self.init(
            question: Self.replacing(first, with: .this, in: question, naming: mentions),
            mentions: mentions.filter { $0.id != first.id }, place: place)
    }

    /// The question as it is written again: “@This” is a name as another.
    public var draft: ChatDraft { ChatDraft(text: question, mentions: [.this] + mentions) }

    /// The question about `shown`.
    public func draft(about shown: ChatMention?) -> ChatDraft {
        guard let shown else { return ChatDraft(text: question, mentions: mentions) }
        return ChatDraft(
            text: Self.replacing(.this, with: shown, in: question, naming: [.this] + mentions),
            mentions: [shown] + mentions)
    }

    /// Whether it can be asked about `shown`, in the base `baseID`: one
    /// that names “@This” needs something open.
    public func isProposed(about shown: ChatMention?, in baseID: String?) -> Bool {
        if shown == nil, draft.mentions.contains(.this) { return false }
        switch place {
        case .everywhere: return true
        case .tables: return shown?.isBase == true
        case .notes: return shown?.isBase == false
        case .home: return shown == nil
        case .base(let id, _): return id == baseID
        }
    }

    /// Follows a base or a note renamed or moved.
    public func following(_ path: (String) -> String) -> ChatShortcut {
        var shortcut = self
        if case .base(let id, _) = place, path(id) != id {
            let new = path(id)
            shortcut.place = .base(id: new, name: (new as NSString).lastPathComponent)
        }
        shortcut.mentions = mentions.map { mention in
            let new = path(mention.id)
            guard new != mention.id else { return mention }
            let file = (new as NSString).lastPathComponent
            let renamed = ChatMention(id: new, name: mention.isBase ? file : (file as NSString).deletingPathExtension, isBase: mention.isBase)
            shortcut.question = Self.replacing(mention, with: renamed, in: shortcut.question, naming: [.this] + mentions)
            return renamed
        }
        return shortcut
    }

    private static func replacing(
        _ old: ChatMention, with new: ChatMention, in text: String, naming known: [ChatMention]
    ) -> String {
        let written = NSMutableString(string: text)
        for (mention, range) in ChatMention.ranges(of: known, in: text).reversed() where mention.id == old.id {
            written.replaceCharacters(in: range, with: "@" + new.name)
        }
        return written as String
    }
}

extension ChatMention {
    /// In a shortcut, what is open when it is asked.
    public static let this = ChatMention(id: "@this", name: "This", isBase: false)
}

extension ChatDraft {
    /// What is typed after the “/” a question starts with, up to `caret`:
    /// the shortcut looked for. Names before it don't count.
    public func shortcutQuery(at caret: Int) -> String? {
        let string = text as NSString
        guard caret > 0, caret <= string.length else { return nil }
        let start = NSMutableString(string: string.substring(to: caret))
        for (_, range) in ranges.reversed() where range.location + range.length <= caret { start.deleteCharacters(in: range) }
        let typed = (start as String).trimmingCharacters(in: .whitespaces)
        guard typed.hasPrefix("/"), typed.count <= 40, !typed.contains(where: \.isNewline) else { return nil }
        return typed.dropFirst().trimmingCharacters(in: .whitespaces)
    }
}
