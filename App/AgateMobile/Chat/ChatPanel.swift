import SwiftUI
import VaultKit

/// The chat, on the bar's glass once it has grown (`Dock`), over the page it
/// is about: what was asked and answered, then where to write. A new chat
/// opens as a page, its keyboard up; one under way, on half the screen, to
/// be read, then a page once pulled up, written in or asked something.
/// Pulled down, it goes back in the bar. Before the first question, Agate's
/// stone and the shortcuts. The list of every chat takes the place of it all.
struct ChatPanel: View {
    @Environment(MobileModel.self) private var model
    /// Once open: on its way, the glass is smaller.
    let size: CGSize
    /// What the keyboard covers of the screen.
    let keyboard: CGFloat
    /// Where the stone comes from: the bar's sparkles.
    let shapes: Namespace.ID
    @Binding var isFull: Bool
    /// How far the finger pulls its top up.
    @Binding var pull: CGFloat
    /// Let go, with the height it was going to.
    let release: (CGFloat) -> Void

    private static let inset: CGFloat = 14
    private static let headerHeight: CGFloat = 64

    var body: some View {
        @Bindable var model = model
        let chat = model.chat
        let isListing = chat.history.isShown
        VStack(spacing: 0) {
            header(chat, isListing: isListing)
            if isListing {
                ChatHistoryList(chat: chat, inset: Self.inset)
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    conversation(chat)
                    writing(chat)
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, max(keyboard - Dock.panelInset, 0))
        .animation(Theme.quick, value: isListing)
        .onChange(of: needsPage, initial: true) {
            if needsPage { withAnimation(Theme.motion) { isFull = true } }
        }
        .sheet(isPresented: $model.showsAISettings) { SettingsScreen(opensOn: .ai) }
        .task { await AISettings.shared.loadModels() }
        // At once, rather than once the keyboard comes.
        .onAppear {
            if chat.isEmpty, AISettings.shared.isReady { withAnimation(Theme.motion) { isFull = true } }
        }
        .onDisappear {
            chat.history.close()
            chat.models.close()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { model.showsChat = false }
    }

    /// Half a panel has no room for the keyboard, an answer or a list.
    private var needsPage: Bool {
        let chat = model.chat
        return keyboard > 0 && !model.showsAISettings || chat.isRunning || chat.models.isShown || chat.history.isShown
    }

    /// Close on the left, or back to the chat from the list of them all.
    /// The panel is pulled by it.
    private func header(_ chat: ChatSession, isListing: Bool) -> some View {
        let isNew = chat.isEmpty && !isListing
        return HStack(spacing: 10) {
            if isListing {
                RoundButton(systemImage: "chevron.left", label: String(localized: "Back to Chat"), action: chat.history.close)
            } else {
                RoundButton(systemImage: "xmark", label: String(localized: "Close Chat")) { model.showsChat = false }
            }
            Spacer()
            if !isListing {
                RoundButton(systemImage: "clock", label: String(localized: "All Chats"), action: chat.showAll)
            }
            RoundButton(systemImage: "square.and.pencil", label: String(localized: "New Chat")) {
                chat.startNew()
                chat.history.close()
            }
            .disabled(isNew)
            .opacity(isNew ? 0.4 : 1)
        }
        .overlay {
            if isListing {
                Text("All Chats").font(.headline)
            }
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, 15)
        .frame(height: Self.headerHeight, alignment: .top)
        .overlay(alignment: .top) {
            Capsule()
                .fill(Theme.tertiaryText)
                .frame(width: 36, height: 5)
                .padding(.top, 5)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .gesture(pulling)
    }

    private var pulling: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { pull = -$0.translation.height }
            .onEnded { release(size.height - $0.predictedEndTranslation.height) }
    }

    private func conversation(_ chat: ChatSession) -> some View {
        // The conversation steps back while a shortcut is written.
        let isEditing = chat.editing != nil
        return ZStack(alignment: .bottomLeading) {
            // A tap on nothing puts the keyboard and the lists away.
            Color.clear
                .contentShape(.rect)
                .onTapGesture { UIApplication.hideKeyboard() }
                .gesture(pulling)
            if !chat.isEmpty || chat.isRunning {
                ChatMessages(chat: chat)
                    // They fade under the header, not cut by it.
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                .frame(height: 20)
                            Color.black
                        }
                    }
                    .opacity(isEditing ? 0.3 : 1)
                    .padding(.bottom, isEditing ? ShortcutEditor.pillRoom : 0)
            } else if !AISettings.shared.isReady {
                ConnectModel()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            } else {
                Stone(size: 80)
                    .matchedGeometryEffect(id: "sparkles", in: shapes, properties: .position)
                    // Glass would show it through a list.
                    .opacity(chat.showsList ? 0 : isEditing ? 0.3 : 1)
                    .animation(Theme.quick, value: chat.showsList)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // In the middle of what the shortcuts leave.
                    .padding(.bottom, isFull ? 0 : ShortcutPills.height * 2)
                    .allowsHitTesting(false)
                ShortcutPills(chat: chat, rowWidth: room.width)
                    .padding(.horizontal, Self.inset)
                    .padding(.bottom, 6)
                    .dynamicTypeSize(...Theme.controlTypeLimit)
            }
            if chat.models.isShown {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture(perform: chat.models.close)
            }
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
        .padding(.horizontal, Self.inset)
        .padding(.top, 8)
        .padding(.bottom, keyboard > 0 ? 8 : Self.inset)
        // Its circles and its lists have one size.
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }

    /// What the lists over the field can take: the keyboard leaves less.
    private var room: CGSize {
        CGSize(width: size.width - Self.inset * 2,
               height: size.height - Self.headerHeight - ChatComposer.height - Self.inset - 8 - keyboard)
    }
}

// MARK: All Chats

/// Every chat, newest first, under the day they were had. The search is at
/// the bottom, near the thumb, in the field's place.
private struct ChatHistoryList: View {
    @Environment(MobileModel.self) private var model
    let chat: ChatSession
    let inset: CGFloat

    var body: some View {
        @Bindable var history = chat.history
        let all = model.chats?.conversations ?? []
        let sections = DaySection.sections(of: history.matches(in: all), by: \.updated)
        VStack(spacing: 0) {
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.items) { row($0) }
                    } header: {
                        SectionTitle(section.title)
                    }
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if sections.isEmpty {
                    Text(all.isEmpty ? String(localized: "No Chats Yet") : String(localized: "No Results"))
                        .font(Theme.chat)
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            GlassSearch(
                prompt: String(localized: "Search Chats"), text: $history.query,
                move: { _ in }, pick: {}, close: {})
                .padding(.horizontal, inset)
                .padding(.top, 8)
                .padding(.bottom, inset)
                .dynamicTypeSize(...Theme.controlTypeLimit)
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
                .fill(isOpen ? Theme.pressed : .clear)
                .padding(.horizontal, 6))
        .swipeActions {
            Button("Delete Chat", systemImage: "trash", role: .destructive) { model.deleteChat(conversation) }
        }
        .contextMenu { ChatMenu(conversation: conversation) }
    }
}
