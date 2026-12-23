import SwiftUI
import VaultKit

/// The chat, a page of its own beside Home and Bases: what was asked and
/// answered, then where to write. Before the first question, Agate's stone
/// and the shortcuts. It is about what the tab before it shows; a note
/// opened from an answer, and the list of every chat, are pushed over it.
struct ChatTab: View {
    @Environment(MobileModel.self) private var model
    @Bindable var router: Router
    /// What the lists over the field can take: the keyboard leaves less.
    @State private var room = CGSize.zero

    var body: some View {
        @Bindable var model = model
        let chat = model.chat
        NavigationStack(path: $router.path) {
            conversation(chat)
                .safeAreaInset(edge: .top, spacing: 0) { header(chat) }
                .safeAreaInset(edge: .bottom, spacing: 0) { writing(chat) }
                .background(Theme.page)
                .toolbar(.hidden, for: .navigationBar)
                .agateDestinations()
        }
        .environment(router)
        .sheet(isPresented: $model.showsAISettings) { SettingsScreen(opensOn: .ai) }
        .task { await AISettings.shared.loadModels() }
    }

    private func header(_ chat: ChatSession) -> some View {
        PageHeader(title: String(localized: "Chat")) {
            RoundButton(systemImage: "clock", label: String(localized: "All Chats")) {
                chat.editing = nil
                router.open(.chats)
            }
            RoundButton(systemImage: "square.and.pencil", label: String(localized: "New Chat"), action: chat.startNew)
                .disabled(chat.isEmpty)
                .opacity(chat.isEmpty ? 0.4 : 1)
        }
        .padding(.bottom, 8)
        .background(Theme.page)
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

// MARK: All Chats

/// Every chat, newest first, under the day they were had. The search is at
/// the bottom, near the thumb, in the tab bar's place.
struct ChatHistoryScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router

    private var chat: ChatSession { model.chat }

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
        .scrollDismissesKeyboard(.immediately)
        // The app's own field: with the tab bar hidden, iOS shows none for
        // `searchable`.
        .safeAreaInset(edge: .bottom) {
            GlassSearch(
                prompt: String(localized: "Search Chats"), text: $history.query,
                move: { _ in }, pick: {}, close: {})
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 8)
                .dynamicTypeSize(...Theme.controlTypeLimit)
        }
        .navigationTitle("All Chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Chat", systemImage: "square.and.pencil") {
                    chat.startNew()
                    router.path = []
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onDisappear { history.query = "" }
    }

    private func row(_ conversation: ChatConversation) -> some View {
        let isOpen = chat.conversation.id == conversation.id
        return Button {
            chat.open(conversation)
            router.path = []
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
