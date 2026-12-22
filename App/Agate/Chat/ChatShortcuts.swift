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

    /// Those that can be asked about `mention`, in what the window shows.
    func proposed(about mention: ChatMention?, in window: WindowModel) -> [ChatShortcut] {
        all.filter { $0.isProposed(about: mention, in: window.selectedBaseID) }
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
                         question: String(localized: "Which notes of @This are missing a value?"), place: .tables),
            ChatShortcut(id: "field", title: String(localized: "Add a Field"), icon: "tag",
                         question: String(localized: "Suggest a field that would help to sort @This"), place: .tables),
            ChatShortcut(id: "writing", title: String(localized: "Improve Writing"), icon: "pencil.line",
                         question: String(localized: "Improve the writing of @This, without changing what it says"), place: .notes),
            ChatShortcut(id: "fill", title: String(localized: "Fill In Fields"), icon: "tag",
                         question: String(localized: "Fill in the empty fields of @This from what it says"), place: .notes),
            ChatShortcut(id: "week", title: String(localized: "This Week"), icon: "calendar",
                         question: String(localized: "What did I write about this week?"), place: .home),
            ChatShortcut(id: "forgotten", title: String(localized: "Forgotten Notes"), icon: "clock",
                         question: String(localized: "Find notes I haven't touched in a month"), place: .home),
        ]
    }
}

extension ChatShortcut.Place {
    var title: String {
        switch self {
        case .everywhere: String(localized: "Everywhere")
        case .tables: String(localized: "Tables")
        case .notes: String(localized: "Notes")
        case .home: String(localized: "Home")
        case .base(_, let name): name
        }
    }
}

extension WindowModel {
    /// What a shortcut made here can be kept to: the base open, or Home;
    /// nil in a locked base.
    var shortcutPlace: ChatShortcut.Place? {
        guard let id = selectedBaseID else { return .home }
        guard let base = selectedBase, base.kind == .base else { return nil }
        return .base(id: id, name: base.name)
    }
}

/// The list of shortcuts over the field: those “/” finds, or all of them,
/// to manage.
@MainActor
@Observable
final class ShortcutPicker {
    /// What is typed after “/”; nil when there is none.
    private(set) var query: String?
    private(set) var isManaging = false
    /// Whether the pills are being put in order, edited and deleted where
    /// they are, as the icons of an iPhone.
    var isArranging = false
    /// The row the arrows are on.
    var selection = 0
    /// What the question being written is about.
    private(set) var about: ChatMention?
    /// Escape was pressed: closed until another “/”.
    @ObservationIgnored private var isDismissed = false

    func options(in window: WindowModel) -> [ChatShortcut] {
        let shortcuts = ChatShortcuts.shared
        if isManaging { return shortcuts.all }
        guard let query else { return [] }
        return shortcuts.proposed(about: about, in: window)
            .filter { query.isEmpty || $0.title.localizedStandardContains(query) }
    }

    /// Shown with nothing in it only for “/” alone, to make the first.
    func isShown(in window: WindowModel) -> Bool {
        isManaging || query == "" || !options(in: window).isEmpty
    }

    /// Follows the text and its caret; nil when text is selected.
    func update(_ draft: ChatDraft, caret: Int?, window: WindowModel) {
        if isManaging { isManaging = false }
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

    func selected(in window: WindowModel) -> ChatShortcut? {
        let options = options(in: window)
        return options.indices.contains(selection) ? options[selection] : nil
    }

    func move(_ step: Int, in window: WindowModel) {
        let count = options(in: window).count
        guard count > 0 else { return }
        // None yet, in the list to manage them.
        let from = selection < 0 && step < 0 ? 0 : selection
        selection = (from + step + count) % count
    }

    /// Shows them all, those not proposed here too.
    func manage() {
        query = nil
        selection = -1
        isManaging = true
    }

    /// Escape, or a click outside.
    func dismiss() {
        isDismissed = query != nil
        clear()
    }

    func clear() {
        query = nil
        isManaging = false
        selection = 0
    }
}

/// A shortcut being made or changed.
struct ShortcutEdit: Identifiable {
    let shortcut: ChatShortcut
    let isNew: Bool
    var id: String { shortcut.id }
}

extension ChatSession {
    /// An empty one, about what is open.
    func newShortcut(in window: WindowModel) {
        edit(ChatShortcut(question: window.chatMention == nil ? "" : "@This "), isNew: true)
    }

    /// A question already asked, kept for the base it was about.
    func keep(_ message: ChatMessage, in window: WindowModel) {
        let mentions = message.mentions ?? []
        let named = ChatMention.ranges(of: mentions, in: message.text).first?.mention
        let place: ChatShortcut.Place = if let named, named.isBase {
            .base(id: named.id, name: named.name)
        } else {
            .everywhere
        }
        edit(ChatShortcut(keeping: message.text, mentions: mentions, place: place), isNew: true)
    }

    func edit(_ shortcut: ChatShortcut, isNew: Bool = false) {
        // What was typed to look for it is no question.
        if draft.shortcutQuery(at: draft.text.utf16.count) != nil { resetDraft() }
        shortcuts.clear()
        picker.clear()
        editing = ShortcutEdit(shortcut: shortcut, isNew: isNew)
    }

    /// Asks it at once.
    func use(_ shortcut: ChatShortcut, about mention: ChatMention?, in model: AppModel, window: WindowModel) {
        shortcuts.clear()
        draft = shortcut.draft(about: mention)
        send(in: model, window: window)
    }
}
