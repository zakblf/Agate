import Foundation
import Observation
import VaultKit

/// The person's shortcuts, in their order, the same in every vault. Agate
/// starts with a few, changed and deleted as the others.
@MainActor
@Observable
final class ChatShortcuts {
    static let shared = ChatShortcuts()

    private(set) var all: [ChatShortcut] {
        didSet {
            guard !ScriptedRun.isActive, all != oldValue, let data = try? JSONEncoder().encode(all) else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    private static let key = "chatShortcuts"

    private init() {
        let data = ScriptedRun.isActive ? nil : UserDefaults.standard.data(forKey: Self.key)
        all = data.flatMap { try? JSONDecoder().decode([ChatShortcut].self, from: $0) } ?? Self.first
    }

    /// Those that can be asked about `mention`: with nothing open, not
    /// those about This.
    func proposed(about mention: ChatMention?) -> [ChatShortcut] {
        mention == nil ? all.filter { !$0.isAboutThis } : all
    }

    /// In its place when it is there already, else first, so it is a pill
    /// at once.
    func save(_ shortcut: ChatShortcut) {
        if let index = all.firstIndex(where: { $0.id == shortcut.id }) {
            all[index] = shortcut
        } else {
            all.insert(shortcut, at: 0)
        }
    }

    func delete(_ shortcut: ChatShortcut, in model: AppModel) {
        guard let index = all.firstIndex(where: { $0.id == shortcut.id }) else { return }
        all.remove(at: index)
        model.offerUndo(
            String(localized: "Deleted the shortcut “\(shortcut.title)”"), action: String(localized: "Delete Shortcut")
        ) { [weak self] _ in
            guard let self, !all.contains(where: { $0.id == shortcut.id }) else { return }
            all.insert(shortcut, at: min(index, all.count))
        }
    }

    /// Puts the shortcut `id` before or after another.
    func move(_ id: String, to target: String, after: Bool) -> Bool {
        var order = all
        guard id != target, let from = order.firstIndex(where: { $0.id == id }) else { return false }
        let moved = order.remove(at: from)
        guard let index = order.firstIndex(where: { $0.id == target }) else { return false }
        order.insert(moved, at: after ? index + 1 : index)
        all = order
        return true
    }

    /// Follows a base or a note renamed or moved.
    func remapPaths(_ map: (String) -> String) {
        let mapped = all.map { $0.following(map) }
        if mapped != all { all = mapped }
    }

    private static var first: [ChatShortcut] {
        [
            ChatShortcut(id: "summarize", title: String(localized: "Summarize"), icon: "text.alignleft",
                         question: String(localized: "Summarize @This")),
            ChatShortcut(id: "missing", title: String(localized: "Find Missing Values"), icon: "magnifyingglass",
                         question: String(localized: "Which fields of @This are missing a value?")),
            ChatShortcut(id: "spelling", title: String(localized: "Fix Spelling"), icon: "checkmark.circle",
                         question: String(localized: "Fix the spelling in @This, without changing what it says")),
            ChatShortcut(id: "week", title: String(localized: "This Week"), icon: "calendar",
                         question: String(localized: "What did I write about this week?")),
            ChatShortcut(id: "forgotten", title: String(localized: "Forgotten Notes"), icon: "clock",
                         question: String(localized: "Find notes I haven't touched in a month")),
        ]
    }
}

/// The list of shortcuts “/” opens over the field, and whether the pills
/// are being arranged.
@MainActor
@Observable
final class ShortcutPicker {
    /// What is typed after “/”; nil when there is none.
    private(set) var query: String?
    /// Whether the pills are being put in order, edited and deleted where
    /// they are, as the icons of an iPhone.
    var isArranging = false
    /// The row the arrows are on.
    var selection = 0
    /// What the question being written is about.
    private(set) var about: ChatMention?
    /// Escape was pressed: closed until another “/”.
    @ObservationIgnored private var isDismissed = false

    var options: [ChatShortcut] {
        guard let query else { return [] }
        return ChatShortcuts.shared.proposed(about: about)
            .filter { query.isEmpty || $0.title.localizedStandardContains(query) }
    }

    /// Shown with nothing in it only for “/” alone, to make the first.
    var isShown: Bool { query == "" || !options.isEmpty }

    /// Follows the text and its caret; nil when text is selected.
    func update(_ draft: ChatDraft, caret: Int?, window: WindowModel) {
        if isArranging, draft.hasQuestion { isArranging = false }
        guard let caret, let typed = draft.shortcutQuery(at: caret) else {
            isDismissed = false
            if query != nil { query = nil }
            return
        }
        guard !isDismissed, typed != query else { return }
        about = draft.mentions.first ?? window.chatMention
        query = typed
        selection = 0
    }

    var selected: ChatShortcut? {
        let options = options
        return options.indices.contains(selection) ? options[selection] : nil
    }

    func move(_ step: Int) {
        let count = options.count
        guard count > 0 else { return }
        selection = (selection + step + count) % count
    }

    /// Escape.
    func dismiss() {
        isDismissed = true
        clear()
    }

    func clear() {
        query = nil
        selection = 0
    }
}

extension ChatSession {
    /// An empty one, about what is open.
    func newShortcut(in window: WindowModel) {
        edit(ChatShortcut(question: window.chatMention == nil ? "" : "@This "))
    }

    /// A question already asked, kept.
    func keep(_ message: ChatMessage) {
        edit(ChatShortcut(keeping: message.text, mentions: message.mentions ?? []))
    }

    /// In the field's place, until it is saved or left.
    func edit(_ shortcut: ChatShortcut) {
        // What was typed to look for it is no question.
        if draft.shortcutQuery(at: draft.text.utf16.count) != nil { resetDraft() }
        shortcuts.clear()
        picker.clear()
        editing = shortcut
    }

    /// Asks it at once.
    func use(_ shortcut: ChatShortcut, about mention: ChatMention?, in model: AppModel, window: WindowModel) {
        shortcuts.clear()
        draft = shortcut.draft(about: mention)
        send(in: model, window: window)
    }
}
