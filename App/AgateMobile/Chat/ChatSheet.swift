import SwiftUI
import VaultKit

/// The way to the chat, over the tab bar while AI is on: it names what is
/// open, and shrinks beside the tabs as the page scrolls.
struct ChatAccessory: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isShown) { ChatBar() }
        } else if isShown {
            content.tabViewBottomAccessory { ChatBar() }
        } else {
            content
        }
    }
}

private struct ChatBar: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        Button { model.showsChat = true } label: {
            HStack(spacing: 10) {
                Image("robot")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20)
                Text(model.chatMention.map { String(localized: "Ask about \($0.name)") } ?? String(localized: "Ask anything"))
                    .font(Theme.chatControl)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            // What scrolls under the glass would be read through the words.
            .background(Theme.page.opacity(0.6), in: .capsule)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

/// The chat, over the page it is about: what was asked and answered, then
/// where to write. Before the first question, Agate's stone and the
/// shortcuts. The list of every chat is a page of it.
struct ChatSheet: View {
    @Environment(MobileModel.self) private var model
    /// What the lists over the field can take: the keyboard leaves less.
    @State private var room = CGSize.zero

    var body: some View {
        @Bindable var model = model
        let chat = model.chat
        NavigationStack {
            conversation(chat)
                .safeAreaInset(edge: .bottom, spacing: 0) { writing(chat) }
                .background(Theme.page)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        CloseButton { model.showsChat = false }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        NewChatButton(chat: chat)
                            .disabled(chat.isEmpty)
                        Button(action: chat.showAll) { Image(systemName: "clock") }
                            .accessibilityLabel("All Chats")
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                .navigationDestination(isPresented: Binding(
                    get: { chat.history.isShown }, set: { if !$0 { chat.history.close() } })) {
                    ChatHistoryScreen(chat: chat)
                }
        }
        .tint(Color.primary)
        .presentationDragIndicator(.visible)
        .modifier(ToastOverlay())
        .modifier(ErrorAlert())
        .sheet(isPresented: $model.showsAISettings) { SettingsScreen(opensOn: .ai) }
        .task { await AISettings.shared.loadModels() }
    }

    private func conversation(_ chat: ChatSession) -> some View {
        // The conversation steps back while a shortcut is written.
        let isEditing = chat.editing != nil
        return ZStack(alignment: .bottomLeading) {
            // A tap on nothing puts the keyboard and the lists away.
            Color.clear
                .contentShape(.rect)
                .onTapGesture {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            if !chat.isEmpty || chat.isRunning {
                ChatMessages(chat: chat)
                    .opacity(isEditing ? 0.3 : 1)
                    .padding(.bottom, isEditing ? ShortcutEditor.pillRoom : 0)
            } else if !AISettings.shared.isReady {
                ConnectModel()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            } else {
                Stone(size: 88)
                    // Glass would show it through a list.
                    .opacity(chat.showsList ? 0 : isEditing ? 0.3 : 1)
                    .animation(Theme.quick, value: chat.showsList)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                ShortcutPills(chat: chat, rowWidth: room.width)
                    .padding(.horizontal, Theme.margin)
                    .padding(.bottom, 6)
                    .dynamicTypeSize(...Theme.controlTypeLimit)
            }
            if chat.models.isShown {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture(perform: chat.models.close)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: {
            room = CGSize(width: $0.width - Theme.margin * 2, height: $0.height)
        }
        .animation(Theme.motion, value: chat.isEmpty)
    }

    private func writing(_ chat: ChatSession) -> some View {
        ZStack(alignment: .bottom) {
            if let shortcut = chat.editing {
                ShortcutEditor(shortcut: shortcut) { chat.editing = nil }
                    .id(shortcut.id)
                    .transition(.opacity)
            } else {
                ChatComposer(chat: chat, room: room)
                    .transition(.opacity)
            }
        }
        .animation(Theme.quick, value: chat.editing?.id)
        .padding(.horizontal, Theme.margin)
        .padding(.vertical, 8)
        // Its circles and its lists have one size.
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

private struct NewChatButton: View {
    let chat: ChatSession

    var body: some View {
        Button {
            chat.startNew()
            chat.history.close()
        } label: {
            Image(systemName: "square.and.pencil")
        }
        .accessibilityLabel("New Chat")
    }
}

// MARK: All Chats

/// Every chat, newest first, under the day they were had. The search is at
/// the bottom, where iOS puts it, near the thumb.
private struct ChatHistoryScreen: View {
    @Environment(MobileModel.self) private var model
    let chat: ChatSession

    var body: some View {
        @Bindable var history = chat.history
        let all = model.chats?.conversations ?? []
        let sections = ChatHistory.sections(of: history.matches(in: all))
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.chats) { row($0) }
                } header: {
                    SectionTitle(section.title)
                }
            }
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .pageBackground()
        .overlay {
            if sections.isEmpty {
                Text(all.isEmpty ? String(localized: "No Chats Yet") : String(localized: "No Results"))
                    .font(Theme.chat)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .searchable(text: $history.query, prompt: "Search Chats")
        .navigationTitle("All Chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { NewChatButton(chat: chat) }
                .sharedBackgroundVisibility(.hidden)
        }
    }

    private func row(_ conversation: ChatConversation) -> some View {
        let isOpen = chat.conversation.id == conversation.id
        return Button {
            chat.open(conversation)
            chat.history.close()
        } label: {
            HStack(spacing: 10) {
                Text(conversation.displayTitle)
                    .font(Theme.chat)
                    .nameLines()
                Spacer(minLength: 0)
                Text(ChatHistory.time(of: conversation.updated))
                    .font(Theme.chatSmall)
                    .foregroundStyle(Theme.tertiaryText)
                    .fixedSize()
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .listRowBackground(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(isOpen ? Theme.fill : .clear)
                .padding(.horizontal, 6))
        .swipeActions {
            Button("Delete Chat", systemImage: "trash", role: .destructive) { model.deleteChat(conversation) }
        }
        .contextMenu { ChatMenu(conversation: conversation) }
    }
}
