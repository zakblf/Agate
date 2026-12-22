import SwiftUI
import VaultKit

/// The page, and the chat on its right (⌘J): a card of Liquid Glass inset
/// from the window's edges, with what was asked and answered, the changes
/// waiting for the person, and where to write. The page makes room for the
/// card, and keeps that room while the chat shows over it (Open as Page),
/// so nothing of the page moves then.
struct ChatBeside: ViewModifier {
    @Environment(WindowModel.self) private var window
    let isShown: Bool
    /// The page and the card's room together: how wide the chat can be.
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let room = window.chatWidth + ChatPanel.margin
        content
            // At once, and the card slides over the room made: laid out
            // again at each frame, the page held the card up.
            .padding(.trailing, isShown ? room : 0)
            .animation(nil, value: isShown)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .topTrailing) {
                ZStack(alignment: .topTrailing) {
                    if isShown {
                        ChatPanel(fullWidth: width)
                            // By the card's width, not by all it can cover.
                            .transition(.offset(x: room).combined(with: .opacity))
                    }
                }
                .animation(Theme.slide, value: isShown)
            }
    }
}

/// The chat, in its card or over the whole page. Going from one to the
/// other, nothing is laid out again on the way: the page's color fades in
/// as the card's glass fades out, the conversation as the page shows it
/// takes the place of the card's, and only the buttons and the field
/// travel.
private struct ChatPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Of the page, the card's margin included.
    let fullWidth: CGFloat
    @State private var dragStart: CGFloat?

    /// From the window's edges.
    static let margin: CGFloat = 10
    static let radius: CGFloat = 24
    /// The conversation's column, as a page.
    static let pageWidth: CGFloat = 640

    var body: some View {
        let chat = window.chat
        let isWide = window.isChatWide
        let card = window.chatWidth
        let room = max(fullWidth - Self.margin, card)
        let isEmpty = chat.isEmpty && !chat.isRunning
        ZStack(alignment: .topTrailing) {
            if isWide {
                Theme.page
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .transition(.opacity)
            }
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .frame(width: card)
                    .glassEffect(.regular, in: .rect(cornerRadius: Self.radius, style: .continuous))
                    .overlay(alignment: .leading) { if !isWide { edge } }
                    .opacity(isWide ? 0 : 1)
                VStack(alignment: .trailing, spacing: 0) {
                    ChatHeader(chat: chat, leading: isWide ? room - card : 0)
                        .frame(width: card)
                        .zIndex(1)
                    ChatContent(chat: chat, isWide: isWide, isEmpty: isEmpty, card: card, room: room)
                }
            }
            .frame(width: room, alignment: .trailing)
            .padding(.top, 4)
            .padding([.trailing, .bottom], Self.margin)
        }
        .animation(reduceMotion ? nil : Theme.motion, value: isWide)
        .animation(reduceMotion ? nil : Theme.motion, value: isEmpty)
        // Another base, view or note, from the sidebar or a link of the
        // answer: the page shows it, the chat back beside it.
        .onChange(of: window.place) { window.isChatWide = false }
        .task { await AISettings.shared.loadModels() }
    }

    /// The card's left edge, dragged to set its width.
    private var edge: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStart ?? window.chatWidth
                        dragStart = start
                        let range = WindowModel.chatWidths
                        window.chatWidth = min(max(start - drag.translation.width, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        WindowModel.savedChatWidth = window.chatWidth
                    })
            .offset(x: -4)
    }
}

/// The conversation, and where to write. Before the first question, a few
/// to start from: over the field in the card; as a page, the field in the
/// middle and the questions in a row under it.
private struct ChatContent: View {
    let chat: ChatSession
    let isWide: Bool
    let isEmpty: Bool
    let card: CGFloat
    let room: CGFloat

    var body: some View {
        let isReady = AISettings.shared.isReady
        let column = min(room, ChatPanel.pageWidth)
        let isCentered = isWide && isEmpty && isReady
        VStack(alignment: .trailing, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                if !isEmpty {
                    // Each at its own place from the start: one fades out
                    // as the other fades in.
                    if isWide {
                        ChatMessages(chat: chat)
                            .frame(width: column)
                            .frame(width: room)
                            .transition(Self.relay)
                    } else {
                        ChatMessages(chat: chat)
                            .frame(width: card)
                            .transition(Self.relay)
                    }
                } else if !isReady {
                    ConnectModel()
                        .frame(maxHeight: .infinity)
                        .frame(width: isWide ? room : card)
                        .transition(Self.relay)
                } else if !isWide {
                    Suggestions(chat: chat, isRow: false)
                        .frame(width: card - 24, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .transition(Self.relay)
                }
            }
            ChatComposer(chat: chat, isLarge: isCentered)
                .frame(width: (isWide ? column : card) - 24)
                .padding(.trailing, (isWide ? (room - column) / 2 : 0) + 12)
                .padding(.bottom, 12)
            if isCentered {
                ZStack(alignment: .top) {
                    Color.clear
                    Suggestions(chat: chat, isRow: true)
                }
                .frame(width: room)
                // The field a little above the middle.
                .padding(.bottom, 80)
                .transition(Self.relay)
            }
        }
    }

    /// One out, the other in while the field is on its way.
    private static let relay = AnyTransition.asymmetric(
        insertion: .opacity.animation(Theme.quick.delay(Theme.quickDuration / 2)),
        removal: .opacity.animation(Theme.quick))
}

// MARK: Header

/// Hide on the left; New Chat, Recent Chats and Open as Page, or back to
/// the card, in one capsule on the right. All of glass, over what scrolls.
private struct ChatHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    /// How far left of the card Hide goes, as a page.
    let leading: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ChatIconButton(symbol: "xmark", help: String(localized: "Hide Chat")) {
                window.isChatVisible = false
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .offset(x: -leading)
            Spacer()
            HStack(spacing: 0) {
                ChatIconButton(symbol: "square.and.pencil", help: String(localized: "New Chat")) {
                    chat.startNew()
                }
                .disabled(chat.isEmpty)
                recents
                // One button for both ways, so it keeps its place.
                ChatIconButton(
                    symbol: window.isChatWide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    help: window.isChatWide ? String(localized: "Back to Sidebar") : String(localized: "Open as Page")
                ) {
                    window.isChatWide.toggle()
                }
            }
            .padding(.horizontal, 3)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    /// The chats kept, then what is done with the one shown.
    private var recents: some View {
        Menu {
            let chats = model.chats?.conversations ?? []
            if chats.isEmpty {
                Text("No Recent Chats")
            }
            ForEach(chats.prefix(20)) { conversation in
                Toggle(conversation.displayTitle, isOn: Binding(
                    get: { chat.conversation.id == conversation.id },
                    set: { if $0 { chat.open(conversation) } }))
            }
            if !chat.isEmpty {
                Divider()
                Button(String(localized: "Save as Note")) { chat.saveAsNote(in: model) }
                    .disabled(chat.isRunning)
                Button(String(localized: "Delete Chat"), role: .destructive) {
                    let id = chat.conversation.id
                    chat.startNew()
                    model.chats?.delete(id)
                }
            }
        } label: {
            ChatIcon(symbol: "clock")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(String(localized: "Recent Chats"))
        .accessibilityLabel(String(localized: "Recent Chats"))
    }
}

/// A header button: its symbol alone, a light fill under the pointer.
private struct ChatIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChatIcon(symbol: symbol) }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel(help)
    }
}

private struct ChatIcon: View {
    let symbol: String
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Image(systemName: symbol)
            .contentTransition(.symbolEffect(.replace))
            .font(.system(size: 13.5, weight: .medium))
            .frame(width: 34, height: 34)
            .background(isHovered && isEnabled ? Theme.hover : .clear, in: Circle().inset(by: 3))
            .contentShape(.circle)
            .opacity(isEnabled ? 1 : 0.35)
            .onHover { isHovered = $0 }
    }
}

// MARK: Empty

/// A question ready to ask: what its pill says, and what is asked.
struct ChatSuggestion: Identifiable {
    let title: String
    let symbol: String
    /// The question, `@` where the base or note shown is named.
    let question: String
    var id: String { title }

    @MainActor
    static func all(in window: WindowModel) -> [ChatSuggestion] {
        if let shown = window.chatMention, !shown.isBase {
            return [
                ChatSuggestion(title: String(localized: "Summarize"), symbol: "text.alignleft",
                               question: String(localized: "Summarize @")),
                ChatSuggestion(title: String(localized: "Improve Writing"), symbol: "pencil.line",
                               question: String(localized: "Improve the writing of @, without changing what it says")),
                ChatSuggestion(title: String(localized: "Fill In Fields"), symbol: "tag",
                               question: String(localized: "Fill in the empty fields of @ from what it says")),
            ]
        }
        if window.chatMention != nil {
            return [
                ChatSuggestion(title: String(localized: "Summarize"), symbol: "text.alignleft",
                               question: String(localized: "Summarize @")),
                ChatSuggestion(title: String(localized: "Find Missing Values"), symbol: "magnifyingglass",
                               question: String(localized: "Which notes of @ are missing a value?")),
                ChatSuggestion(title: String(localized: "Add a Field"), symbol: "tag",
                               question: String(localized: "Suggest a field that would help to sort @")),
            ]
        }
        return [
            ChatSuggestion(title: String(localized: "This Week"), symbol: "calendar",
                           question: String(localized: "What did I write about this week?")),
            ChatSuggestion(title: String(localized: "Forgotten Notes"), symbol: "clock",
                           question: String(localized: "Find notes I haven't touched in a month")),
        ]
    }

    /// The question about `shown`.
    func draft(about shown: ChatMention?) -> ChatDraft {
        guard let shown else { return ChatDraft(text: question) }
        return ChatDraft(text: question.replacingOccurrences(of: "@", with: "@" + shown.name), mentions: [shown])
    }
}

/// A few questions to start from, each on a small pill of glass.
private struct Suggestions: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    /// Side by side rather than one over the other.
    let isRow: Bool

    var body: some View {
        let layout = isRow ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            ForEach(ChatSuggestion.all(in: window)) { suggestion in
                Button {
                    chat.draft = suggestion.draft(about: window.chatMention)
                    chat.send(in: model, window: window)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: suggestion.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 16)
                        Text(suggestion.title)
                            .font(.system(size: 13))
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 14)
                    .frame(height: 34)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        // Out of the way of a question being written.
        .opacity(isAside ? 0 : 1)
        .allowsHitTesting(!isAside)
        .accessibilityHidden(isAside)
        .animation(Theme.quick, value: isAside)
    }

    private var isAside: Bool { chat.draft.hasQuestion || chat.picker.isShown }
}

/// With no model set, the way to Settings › AI.
private struct ConnectModel: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 4) {
            Text("Connect a Model to Start")
                .font(.system(size: 15, weight: .semibold))
            Text("Your Claude or ChatGPT account, an API key, or a server such as Ollama.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
            Button(String(localized: "Open AI Settings")) {
                SettingsRoute.shared.pane = .ai
                openSettings()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .accentTint()
            .padding(.top, 14)
        }
        .padding(.horizontal, 24)
    }
}
