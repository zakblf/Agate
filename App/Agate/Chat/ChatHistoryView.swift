import SwiftUI
import VaultKit

/// Every chat, newest first, under the day they were had, its search on
/// top. In the card, in the conversation's place; as a page, a menu of
/// glass under its button.
struct ChatHistoryView: View {
    @Environment(AppModel.self) private var model
    let chat: ChatSession
    var isMenu = false

    /// As a menu.
    private static let mostHeight: CGFloat = 400
    /// Between two rows, so the one under the pointer never touches the
    /// chat shown.
    private static let gap: CGFloat = 2

    var body: some View {
        let history = chat.history
        let all = model.chats?.conversations ?? []
        let chats = history.matches(in: all)
        let sections = ChatHistory.sections(of: chats)
        let height = CGFloat(chats.count) * (GlassMenu.rowHeight + Self.gap) + CGFloat(sections.count) * GlassMenu.titleHeight
        // The same in both: a menu is only as tall as what it lists.
        let content = VStack(spacing: 0) {
            search(chats)
            list(sections, isEmpty: all.isEmpty)
                .frame(height: isMenu ? (chats.isEmpty ? 80 : min(height, Self.mostHeight)) : nil)
        }
        if isMenu {
            content
                .glassMenuPanel(width: GlassMenu.searchWidth, radius: GlassMenu.searchRadius)
                .background(OutsideEvents(close: history.close))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(String(localized: "All Chats"))
        } else {
            content
                .padding([.horizontal, .bottom], 12)
        }
    }

    @ViewBuilder
    private func list(_ sections: [ChatHistory.Section], isEmpty: Bool) -> some View {
        let history = chat.history
        if sections.isEmpty {
            Text(isEmpty ? String(localized: "No Chats Yet") : String(localized: "No Results"))
                .font(Theme.chat)
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            Text(section.title).glassMenuTitle()
                            ForEach(section.chats) { row($0) }
                        }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: history.reached) {
                    if let reached = history.reached { proxy.scrollTo(reached) }
                }
            }
        }
    }

    private func row(_ conversation: ChatConversation) -> some View {
        let history = chat.history
        return ChatHistoryRow(
            conversation: conversation,
            isOpen: chat.conversation.id == conversation.id,
            isLit: history.selection == conversation.id,
            open: { open(conversation) },
            // At once, and put back by Undo.
            delete: { model.deleteChat(conversation, shownIn: chat) })
            .padding(.vertical, Self.gap / 2)
            .onHover { inside in
                if inside {
                    history.selection = conversation.id
                } else if history.selection == conversation.id {
                    history.selection = nil
                }
            }
            .contextMenu { ChatMenu(conversation: conversation, chat: chat) }
            .id(conversation.id)
    }

    private func search(_ chats: [ChatConversation]) -> some View {
        @Bindable var history = chat.history
        return GlassSearch(
            prompt: String(localized: "Search Chats"), text: $history.query,
            move: { history.move($0, in: chats) },
            pick: { if let picked = chats.first(where: { $0.id == history.selection }) ?? chats.first { open(picked) } },
            close: history.close)
            .onChange(of: history.query) { history.selection = nil }
    }

    private func open(_ conversation: ChatConversation) {
        chat.open(conversation)
        chat.history.close()
    }
}

private struct ChatHistoryRow: View {
    let conversation: ChatConversation
    /// The chat shown.
    let isOpen: Bool
    /// Under the pointer, or where the arrows are.
    let isLit: Bool
    let open: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(conversation.displayTitle)
            Spacer(minLength: 0)
            if isLit {
                RowButton(symbol: "trash", help: String(localized: "Delete Chat"), action: delete)
            } else {
                Text(ChatHistory.time(of: conversation.updated))
                    .font(Theme.chatSmall)
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize()
            }
        }
        // The chat shown keeps its gray; the pointer's is lighter.
        .glassMenuRow(isLit: isOpen, isHovered: isLit, endsWithButton: isLit)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: Text("Delete Chat"), delete)
    }
}

/// What a right click on a chat offers, in the list as in the sidebar.
struct ChatMenu: View {
    @Environment(AppModel.self) private var model
    let conversation: ChatConversation
    let chat: ChatSession

    var body: some View {
        Button(String(localized: "Save as Note"), systemImage: "doc.text") { model.saveAsNote(conversation, of: chat) }
        Button(String(localized: "Delete Chat"), systemImage: "trash", role: .destructive) {
            model.deleteChat(conversation, shownIn: chat)
        }
    }
}
