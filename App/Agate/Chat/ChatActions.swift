import SwiftUI
import VaultKit

/// What the chat asks of what is around it, the same on both devices: here
/// the window it is in.
typealias ChatHost = WindowModel

extension WindowModel {
    /// The note open, else the base, as the chat names it; nil on Home,
    /// and for what is locked, which no AI reads.
    var chatMention: ChatMention? {
        guard let base = selectedBase, base.kind == .base else { return nil }
        if let item = selectedItem {
            return item.isLocked ? nil : ChatMention(id: item.id, name: item.title, isBase: false)
        }
        return ChatMention(id: base.id, name: base.name, isBase: true)
    }

    /// Where the chat asks its questions; nil with no vault open.
    var chatPlace: ChatPlace? {
        guard let store = app.store, let index = app.index else { return nil }
        let view = currentView.flatMap { view in selectedBaseID.map { (base: $0, view: view.name) } }
        return ChatPlace(store: store, index: index, library: app.chats, shownView: view)
    }

    /// What a question can name: the note open and its base, those of the
    /// other tabs, then every base.
    var chatNames: ChatNames {
        let places = [place] + tabs.filter { $0.id != activeTabID }.map(\.place)
        let open = places.flatMap { place -> [MentionPicker.Option] in
            var options: [MentionPicker.Option] = []
            if let path = place.itemID, let item = app.item(atPath: path), !item.isLocked { options.append(.init(item)) }
            if let id = place.baseID, let base = app.base(id: id), base.isBase { options.append(.init(base)) }
            return options
        }
        return ChatNames(open: open, bases: app.sidebar.flatMap(\.allBases).filter(\.isBase)) { [app] in await app.search($0) }
    }

    func openNote(titled title: String) {
        guard let store = app.store, let index = app.index, !title.isEmpty else { return }
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                try? index.item(titled: title, in: store)
            }.value
            if let found { app.open(found) }
        }
    }

    /// Of the base the note at `path` is in.
    func config(forItemAt path: String) -> BaseConfig? {
        app.base(id: (path as NSString).deletingLastPathComponent)?.config
    }

    func tagColor(_ tag: String) -> Color { app.tagColor(tag) }

    /// Deletes a chat, a new one in its place where it showed; Undo puts it
    /// back.
    func deleteChat(_ conversation: ChatConversation) {
        if chat.conversation.id == conversation.id { chat.startNew() }
        guard let chats = app.chats else { return }
        chats.delete(conversation.id)
        app.offerUndo(String(localized: "Deleted the chat “\(conversation.displayTitle)”"), action: String(localized: "Delete Chat")) { [weak chats] _ in
            chats?.save(conversation)
        }
    }

    func deleteShortcut(_ shortcut: ChatShortcut) {
        guard let putBack = ChatShortcuts.shared.delete(shortcut) else { return }
        app.offerUndo(
            String(localized: "Deleted the shortcut “\(shortcut.title)”"), action: String(localized: "Delete Shortcut")
        ) { _ in putBack() }
    }

    /// Keeps a chat as a note, then opens it.
    func saveAsNote(_ conversation: ChatConversation) {
        guard let place = chatPlace else { return }
        chat.saveAsNote(conversation, in: place) { [app] path in
            if let item = app.item(atPath: path) { app.open(item) }
        }
    }
}
