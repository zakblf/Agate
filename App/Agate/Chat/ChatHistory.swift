import SwiftUI
import VaultKit

/// Every chat of the vault: whether its list shows, and what is searched
/// in it.
@MainActor
@Observable
final class ChatHistory {
    private(set) var isShown = false
    var query = ""
    /// The row lit: under the pointer, or where the arrows are.
    var selection: UUID?
    /// The row the arrows went to last, for the list to scroll to it.
    private(set) var reached: UUID?

    func toggle() {
        isShown.toggle()
        query = ""
        selection = nil
    }

    func close() {
        if isShown { toggle() }
    }

    /// The chats with what is searched in their title or in what was said.
    func matches(in chats: [ChatConversation]) -> [ChatConversation] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return chats }
        return chats.filter { chat in
            chat.displayTitle.localizedStandardContains(text)
                || chat.messages.contains { $0.text.localizedStandardContains(text) }
        }
    }

    func move(_ step: Int, in chats: [ChatConversation]) {
        guard !chats.isEmpty else { return }
        if let index = chats.firstIndex(where: { $0.id == selection }) {
            selection = chats[(index + step + chats.count) % chats.count].id
        } else {
            selection = step > 0 ? chats.first?.id : chats.last?.id
        }
        reached = selection
    }

    /// The chats of one stretch of time, under its name.
    struct Section: Identifiable {
        let title: String
        var chats: [ChatConversation]
        var id: String { title }
    }

    /// `chats`, newest first, by day, then by week, month and year.
    static func sections(of chats: [ChatConversation], now: Date = Date()) -> [Section] {
        var sections: [Section] = []
        for chat in chats {
            let title = heading(for: chat.updated, now: now)
            if sections.last?.title == title {
                sections[sections.count - 1].chats.append(chat)
            } else {
                sections.append(Section(title: title, chats: [chat]))
            }
        }
        return sections
    }

    private static func heading(for date: Date, now: Date) -> String {
        let calendar = Calendar.current
        switch days(from: date, to: now) {
        case ...0: return String(localized: "Today")
        case 1: return String(localized: "Yesterday")
        case ...7: return String(localized: "Previous 7 Days")
        case ...30: return String(localized: "Previous 30 Days")
        default:
            return calendar.isDate(date, equalTo: now, toGranularity: .year)
                ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.year())
        }
    }

    /// The hour of today's and yesterday's, the day of the week's, the date
    /// of the others.
    static func time(of date: Date, now: Date = Date()) -> String {
        switch days(from: date, to: now) {
        case ...1: date.formatted(date: .omitted, time: .shortened)
        case ...6: date.formatted(.dateTime.weekday(.wide))
        default: date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    private static func days(from date: Date, to now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}

/// Every chat, newest first, under the day they were had. In the card, in
/// the conversation's place, over a search where the question is otherwise
/// written; as a page, a menu of glass under its button, its search on top.
struct ChatHistoryView: View {
    @Environment(AppModel.self) private var model
    let chat: ChatSession
    var isMenu = false
    @FocusState private var isSearching: Bool

    /// As a menu.
    private static let width: CGFloat = 320
    private static let mostHeight: CGFloat = 400
    private static let rowHeight: CGFloat = 35
    private static let titleHeight: CGFloat = 34

    var body: some View {
        let history = chat.history
        let all = model.chats?.conversations ?? []
        let chats = history.matches(in: all)
        let sections = ChatHistory.sections(of: chats)
        if isMenu {
            let height = CGFloat(chats.count) * Self.rowHeight + CGFloat(sections.count) * Self.titleHeight
            VStack(spacing: 0) {
                search(chats)
                    .padding(.horizontal, 10)
                    .frame(height: Self.rowHeight)
                list(sections, isEmpty: all.isEmpty)
                    .frame(height: chats.isEmpty ? 80 : min(height, Self.mostHeight))
            }
            .padding(6)
            .frame(width: Self.width)
            .background(OutsideEvents(close: history.close))
            .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(String(localized: "All Chats"))
        } else {
            VStack(spacing: 10) {
                list(sections, isEmpty: all.isEmpty)
                search(chats)
                    .padding(.horizontal, 13)
                    .frame(height: ChatComposer.height)
                    .glassEffect(.regular, in: .capsule)
            }
            .padding([.horizontal, .bottom], 12)
        }
    }

    @ViewBuilder
    private func list(_ sections: [ChatHistory.Section], isEmpty: Bool) -> some View {
        let history = chat.history
        if sections.isEmpty {
            Text(isEmpty ? String(localized: "No Chats Yet") : String(localized: "No Results"))
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            Text(section.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.tertiaryText)
                                .padding(.horizontal, 10)
                                .padding(.bottom, 5)
                                .frame(height: Self.titleHeight, alignment: .bottomLeading)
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
            height: Self.rowHeight,
            isOpen: chat.conversation.id == conversation.id,
            isLit: history.selection == conversation.id,
            // One row lit at a time: the chat shown, until another is.
            isFilled: (history.selection ?? chat.conversation.id) == conversation.id,
            open: { open(conversation) },
            delete: { delete(conversation) })
            .onHover { inside in
                if inside {
                    history.selection = conversation.id
                } else if history.selection == conversation.id {
                    history.selection = nil
                }
            }
            .contextMenu {
                Button(String(localized: "Save as Note")) { chat.saveAsNote(conversation, in: model) }
                Button(String(localized: "Delete Chat"), role: .destructive) { delete(conversation) }
            }
            .id(conversation.id)
    }

    private func search(_ chats: [ChatConversation]) -> some View {
        @Bindable var history = chat.history
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Theme.tertiaryText)
            TextField(String(localized: "Search Chats"), text: $history.query)
                .textFieldStyle(.plain)
                .font(.system(size: ChatField.fontSize))
                .focused($isSearching)
                .onChange(of: history.query) { history.selection = nil }
                .onKeyPress(.upArrow) { history.move(-1, in: chats); return .handled }
                .onKeyPress(.downArrow) { history.move(1, in: chats); return .handled }
                .onSubmit {
                    if let picked = chats.first(where: { $0.id == history.selection }) ?? chats.first { open(picked) }
                }
                .onExitCommand { history.close() }
        }
        .contentShape(.rect)
        .onTapGesture { isSearching = true }
        .onAppear { isSearching = true }
    }

    private func open(_ conversation: ChatConversation) {
        chat.open(conversation)
        chat.history.close()
    }

    /// Deleted at once, and put back by Undo.
    private func delete(_ conversation: ChatConversation) {
        model.deleteChat(conversation, shownIn: chat)
    }
}

private struct ChatHistoryRow: View {
    let conversation: ChatConversation
    let height: CGFloat
    /// The chat shown.
    let isOpen: Bool
    /// Under the pointer, or where the arrows are.
    let isLit: Bool
    let isFilled: Bool
    let open: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(conversation.displayTitle)
                .font(.system(size: 13.5))
                .lineLimit(1)
            Spacer(minLength: 0)
            if isLit {
                Button(action: delete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Delete Chat"))
                .accessibilityLabel(String(localized: "Delete Chat"))
            } else {
                Text(ChatHistory.time(of: conversation.updated))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize()
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, isLit ? 4 : 10)
        .frame(height: height)
        .background(isFilled ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open() }
        .accessibilityAction(named: Text("Delete Chat"), delete)
    }
}

extension AppModel {
    /// Deletes a chat, a new one in its place where it showed; Undo puts it
    /// back.
    func deleteChat(_ conversation: ChatConversation, shownIn chat: ChatSession) {
        if chat.conversation.id == conversation.id { chat.startNew() }
        guard let chats else { return }
        chats.delete(conversation.id)
        offerUndo(String(localized: "Deleted the chat “\(conversation.displayTitle)”"), action: String(localized: "Delete Chat")) { [weak chats] _ in
            chats?.save(conversation)
        }
    }
}

/// Agate's stone, in the three tones of the accent; in Ink, one color with
/// its band cut out.
struct Stone: View {
    let size: CGFloat

    var body: some View {
        let accent = AccentChoice.current
        ZStack {
            layer("stone").foregroundStyle(Theme.accent)
            layer("stone-band").foregroundStyle(accent.isMonochrome ? Theme.page : accent.iconBand)
            layer("stone-core").foregroundStyle(accent.isMonochrome ? Theme.accent : accent.iconCore)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func layer(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
    }
}
