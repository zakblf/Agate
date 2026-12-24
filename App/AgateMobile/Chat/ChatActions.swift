import SwiftUI
import VaultKit

/// What the chat asks of what is around it, the same on both devices: here
/// the app.
typealias ChatHost = MobileModel

extension MobileModel {
    /// The note open, else the base, as the chat names it; nil on Home,
    /// and for what is locked, which no AI reads.
    var chatMention: ChatMention? { chatPages.last?.mention }

    /// The bases and notes the page the chat is about went through, the
    /// last one shown.
    private var chatPages: [MentionPicker.Option] {
        guard let store else { return [] }
        return (router?.path ?? []).compactMap { route in
            switch route {
            case .recent: return nil
            case .base(let id):
                guard let base = node(id: id), base.kind == .base else { return nil }
                return MentionPicker.Option(base)
            case .note(let path):
                let url = store.url(forRelativePath: movedPath(path))
                let path = store.relativePath(of: url)
                let baseID = (path as NSString).deletingLastPathComponent
                guard let kind = ItemKind(fileExtension: url.pathExtension), kind != .locked,
                      baseID.isEmpty || node(id: baseID)?.kind == .base else { return nil }
                return MentionPicker.Option(
                    mention: ChatMention(id: path, name: store.title(of: url), isBase: false), icon: .symbol(kind.symbol))
            }
        }
    }

    /// Where the chat asks its questions; nil with no vault open.
    var chatPlace: ChatPlace? {
        guard let store, let index = session?.index else { return nil }
        let base = chatMention.flatMap { $0.isBase ? node(id: $0.id) : nil }
        return ChatPlace(store: store, index: index, library: chats, shownView: base.map { ($0.id, currentView(of: $0).name) })
    }

    /// What a question can name: the note open and its base, then every
    /// base.
    var chatNames: ChatNames {
        ChatNames(open: chatPages.reversed(), bases: allBases.filter { $0.kind == .base }) { [weak self] in
            await self?.search($0) ?? []
        }
    }

    func openNote(titled title: String) {
        guard let store, let index = session?.index, !title.isEmpty else { return }
        Task {
            guard let found = try? await runInBackground({ try index.item(titled: title, in: store) }) else { return }
            openFromChat(found.id)
        }
    }

    /// Shows a note on the page behind the chat, which goes back in the
    /// bar: opened again, it is about that note.
    private func openFromChat(_ path: String) {
        showsChat = false
        if router?.path.last == .note(path) { tab = .home } else { open(.note(path)) }
    }

    /// Deletes a chat, a new one in its place where it showed; Undo puts it
    /// back.
    func deleteChat(_ conversation: ChatConversation) {
        if chat.conversation.id == conversation.id { chat.startNew() }
        guard let chats else { return }
        chats.delete(conversation.id)
        offerUndo(String(localized: "Deleted the chat “\(conversation.displayTitle)”")) { [weak chats] in
            chats?.save(conversation)
        }
    }

    func deleteShortcut(_ shortcut: ChatShortcut) {
        guard let putBack = ChatShortcuts.shared.delete(shortcut) else { return }
        offerUndo(String(localized: "Deleted the shortcut “\(shortcut.title)”")) { putBack() }
    }

    /// Keeps a chat as a note, then opens it.
    func saveAsNote(_ conversation: ChatConversation) {
        guard let place = chatPlace else { return }
        chat.saveAsNote(conversation, in: place) { [weak self] path in self?.openFromChat(path) }
    }

    // MARK: Renamed and moved

    /// A base or a note renamed or moved: the shortcuts that name it
    /// follow, and what the chat says is open.
    func pathMoved(from old: String, to new: String) {
        guard old != new else { return }
        moves.append((old, new))
        // While the old name can't be another note's yet.
        updatePages()
        ChatShortcuts.shared.remapPaths { Self.path($0, movedFrom: old, to: new) }
    }

    /// Where a note a screen was opened on is now.
    func movedPath(_ path: String) -> String {
        guard !moves.isEmpty, let store,
              !FileManager.default.fileExists(atPath: store.url(forRelativePath: path).path) else { return path }
        // A name can have been taken again since: the last note to leave it
        // is the one meant.
        return moves[(moves.lastIndex { $0.old == path } ?? 0)...]
            .reduce(path) { Self.path($0, movedFrom: $1.old, to: $1.new) }
    }

    private static func path(_ path: String, movedFrom old: String, to new: String) -> String {
        if path == old { return new }
        return path.hasPrefix(old + "/") ? new + path.dropFirst(old.count) : path
    }
}

extension BaseIcon {
    /// A base the chat can name, never a locked one.
    init(base: SidebarNode, size: CGFloat) {
        self.init(color: BaseColor(name: base.config?.color).color, icon: base.config?.icon, size: size)
    }
}
