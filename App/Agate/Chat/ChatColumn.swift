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
/// other is one move: a sheet of the page's color grows out of the card to
/// the window's edges, and the conversation and the field slide with it to
/// the middle. Nothing is laid out again on the way but the field, whose
/// width follows; the conversation as the page shows it takes the place of
/// the card's as they slide together.
struct ChatPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Of the page, the card's margin included.
    let fullWidth: CGFloat
    @State private var dragStart: CGFloat?
    /// The toolbar's height, which the page goes under and the card doesn't.
    @State private var toolbar: CGFloat = 0

    /// From the window's edges.
    static let margin: CGFloat = 10
    /// From the toolbar.
    static let top: CGFloat = 4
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
            // The glass stays under the page's color: seen again, as it was,
            // once the page is back to the card.
            Color.clear
                .frame(width: card)
                .glassEffect(.regular, in: .rect(cornerRadius: Self.radius, style: .continuous))
                .overlay(alignment: .leading) { if !isWide { edge } }
                .padding(.top, Self.top)
                .padding([.trailing, .bottom], Self.margin)
            GrowingPage(progress: isWide ? 1 : 0, card: card, top: toolbar + Self.top)
                .fill(Theme.page)
                .animation(isWide ? Theme.quick : Theme.quick.delay(Theme.motionResponse / 2)) {
                    $0.opacity(isWide ? 1 : 0)
                }
                .allowsHitTesting(isWide)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                ChatHeader(chat: chat, leading: isWide ? room - card : 0)
                    .frame(width: card)
                    .zIndex(1)
                ChatContent(chat: chat, isWide: isWide, isEmpty: isEmpty, card: card, room: room)
            }
            .frame(width: room, alignment: .trailing)
            .padding(.top, Self.top)
            .padding([.trailing, .bottom], Self.margin)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { toolbar = $0 }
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
        // The conversation steps back while a shortcut is written.
        let isEditing = chat.editing != nil
        // All of it is centered on the card, past its sides as a page, and
        // slides at once to the page's middle.
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear
                if !isEmpty {
                    // One fades out as the other fades in, over it.
                    Group {
                        if isWide {
                            ChatMessages(chat: chat)
                                .frame(width: column)
                                .transition(Self.relay)
                        } else {
                            ChatMessages(chat: chat)
                                .frame(width: card)
                                .transition(Self.relay)
                        }
                    }
                    .opacity(isEditing ? 0.3 : 1)
                    .padding(.bottom, isEditing ? ShortcutEditor.pillRoom : 0)
                } else if !isReady {
                    ConnectModel()
                        .frame(width: card)
                        .frame(maxHeight: .infinity)
                        .transition(Self.relay)
                } else if !isWide {
                    ShortcutPills(chat: chat, isRow: false)
                        .frame(width: card - 24, alignment: .leading)
                        .padding(.bottom, 10)
                        .transition(Self.relay)
                }
            }
            .frame(width: card)
            ZStack(alignment: .bottom) {
                if let shortcut = chat.editing {
                    ShortcutEditor(shortcut: shortcut, isLarge: isCentered) { chat.editing = nil }
                        .id(shortcut.id)
                        .transition(.opacity)
                } else {
                    ChatComposer(chat: chat, isLarge: isCentered)
                        .transition(.opacity)
                }
            }
            .frame(width: (isWide ? column : card) - 24)
            .frame(width: card)
            .padding(.bottom, 12)
            if isCentered {
                ZStack(alignment: .top) {
                    Color.clear
                    ShortcutPills(chat: chat, isRow: true)
                        .frame(width: room)
                }
                .frame(width: card)
                // The field a little above the middle.
                .padding(.bottom, 80)
                .transition(Self.relay)
            }
        }
        .frame(width: card)
        .offset(x: isWide ? (card - room) / 2 : 0)
        .animation(Theme.quick, value: chat.editing?.id)
    }

    /// One out, the other in while the field is on its way.
    private static let relay = AnyTransition.asymmetric(
        insertion: .opacity.animation(Theme.quick.delay(Theme.quickDuration / 2)),
        removal: .opacity.animation(Theme.quick))
}

/// The page's color as it grows out of the card to the window's edges.
private struct GrowingPage: Shape {
    var progress: CGFloat
    let card: CGFloat
    /// From the window's top to the card's.
    let top: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Not past either end, where the spring goes a little.
        let left = 1 - min(max(progress, 0), 1)
        let margin = ChatPanel.margin * left
        let x = rect.minX + (rect.width - card - ChatPanel.margin) * left
        let y = rect.minY + top * left
        let sheet = CGRect(x: x, y: y, width: max(rect.maxX - margin - x, 0), height: max(rect.maxY - margin - y, 0))
        return Path(roundedRect: sheet, cornerRadius: ChatPanel.radius * left, style: .continuous)
    }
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
