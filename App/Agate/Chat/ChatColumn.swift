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
/// the middle, their width following. What shows in both is the same view
/// all the way: the conversation wraps its lines as it widens, each
/// shortcut goes from the pile to the row; nothing fades out to come back.
struct ChatPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Of the page, the card's margin included.
    let fullWidth: CGFloat
    @State private var dragStart: CGFloat?
    /// The toolbar's height, which the page goes under and the card doesn't.
    @State private var toolbar: CGFloat = 0

    /// From the window's edges.
    nonisolated static let margin: CGFloat = 10
    /// From the toolbar.
    static let top: CGFloat = 4
    nonisolated static let radius: CGFloat = 24
    /// The conversation's column, as a page.
    static let pageWidth: CGFloat = 640

    var body: some View {
        let chat = window.chat
        let isWide = window.isChatWide
        let card = window.chatWidth
        let room = max(fullWidth - Self.margin, card)
        let isEmpty = chat.isEmpty && !chat.isRunning
        let isListing = chat.history.isShown
        ZStack(alignment: .topTrailing) {
            // Two sheets grow as one. The one under the glass is opaque from
            // the first step, so what they grow over is covered at once, not
            // seen through them. The one over it hides the glass and its
            // shadow, which would show in the page, and fades as the card
            // comes and goes.
            sheet(isWide: isWide)
            Color.clear
                .frame(width: card)
                .glassEffect(.regular, in: .rect(cornerRadius: Self.radius, style: .continuous))
                .overlay(alignment: .leading) { if !isWide { edge } }
                .padding(.top, Self.top)
                .padding([.trailing, .bottom], Self.margin)
            sheet(isWide: isWide)
                .animation(isWide ? Theme.quick : Theme.quick.delay(Theme.motionResponse / 2)) {
                    $0.opacity(isWide ? 1 : 0)
                }
            VStack(spacing: 0) {
                ChatHeader(chat: chat, leading: isWide ? room - card : 0)
                    .frame(width: card)
                    .zIndex(1)
                ChatContent(chat: chat, isWide: isWide, isEmpty: isEmpty, card: card, room: room)
            }
            .frame(width: room, alignment: .trailing)
            .overlay(alignment: .topTrailing) {
                if isWide && isListing {
                    // Under the header's capsule, which has its button.
                    ChatHistoryView(chat: chat, isMenu: true)
                        .padding(.top, ChatHeader.height)
                        .padding(.trailing, ChatHeader.inset)
                        .transition(.opacity.animation(Theme.quick))
                }
            }
            .padding(.top, Self.top)
            .padding([.trailing, .bottom], Self.margin)
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { toolbar = $0 }
        .animation(reduceMotion ? nil : Theme.motion, value: isWide)
        .animation(reduceMotion ? nil : Theme.motion, value: isEmpty)
        .animation(reduceMotion ? nil : Theme.motion, value: isListing)
        // Another base, view or note, from the sidebar or a link of the
        // answer: the page shows it, the chat back beside it.
        .onChange(of: window.place) { window.isChatWide = false }
        .task { await AISettings.shared.loadModels() }
    }

    /// The page's color, as large as the card or the page.
    private func sheet(isWide: Bool) -> some View {
        GrowingPage(progress: isWide ? 1 : 0, card: window.chatWidth, top: toolbar + Self.top)
            .fill(Theme.page)
            .allowsHitTesting(isWide)
            .ignoresSafeArea()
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

/// The conversation, and where to write. Before the first question, the
/// shortcuts over the field, and as a page Agate's stone in the middle. In
/// the card, the list of every chat takes the place of it all; as a page,
/// it is a menu over it.
private struct ChatContent: View {
    let chat: ChatSession
    let isWide: Bool
    let isEmpty: Bool
    let card: CGFloat
    let room: CGFloat

    var body: some View {
        let isReady = AISettings.shared.isReady
        let isListing = chat.history.isShown
        let column = min(room, ChatPanel.pageWidth)
        // The conversation steps back while a shortcut is written.
        let isEditing = chat.editing != nil
        // All of it is centered on the card, past its sides as a page, and
        // slides at once to the page's middle.
        ZStack {
            if isListing && !isWide {
                ChatHistoryView(chat: chat)
                    .transition(Self.relay)
            } else {
                VStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        Color.clear
                        if !isEmpty {
                            ChatMessages(chat: chat)
                                .frame(width: isWide ? column : card)
                                .opacity(isEditing ? 0.3 : 1)
                                .padding(.bottom, isEditing ? ShortcutEditor.pillRoom : 0)
                                .transition(Self.relay)
                        } else if !isReady {
                            ConnectModel()
                                .frame(width: card)
                                .frame(maxHeight: .infinity)
                                .transition(Self.relay)
                        } else {
                            if isWide {
                                Stone(size: 88)
                                    .opacity(isEditing ? 0.3 : 1)
                                    .frame(maxHeight: .infinity)
                                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                            }
                            ShortcutPills(chat: chat, rowWidth: isWide ? column - 24 : nil)
                                .frame(width: card - 24, alignment: isWide ? .center : .leading)
                                .padding(.bottom, isWide ? 12 : 10)
                                .transition(Self.relay)
                        }
                    }
                    .frame(width: card)
                    ZStack(alignment: .bottom) {
                        if let shortcut = chat.editing {
                            ShortcutEditor(shortcut: shortcut) { chat.editing = nil }
                                .id(shortcut.id)
                                .transition(.opacity)
                        } else {
                            ChatComposer(chat: chat)
                                .transition(.opacity)
                        }
                    }
                    .frame(width: (isWide ? column : card) - 24)
                    // Its text stays where it is in it, not drawn again at
                    // each step of the way.
                    .geometryGroup()
                    .frame(width: card)
                    .padding(.bottom, 12)
                }
                .transition(Self.relay)
            }
        }
        .frame(width: card)
        // As one: what shows on the way slides too, not only what stays.
        .geometryGroup()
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

/// Hide on the left, in a circle of glass, or back to the chat from the
/// list of them all; New Chat, All Chats and Open as Page, or back to the
/// card, on the right, their symbols alone.
private struct ChatHeader: View {
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    /// How far left of the card Hide goes, as a page.
    let leading: CGFloat

    /// Around its buttons.
    static let inset: CGFloat = 12
    static let height: CGFloat = 34 + inset * 2

    var body: some View {
        // As a page, the list is a menu over the chat, not in its place.
        let isBack = chat.history.isShown && !window.isChatWide
        HStack(spacing: 0) {
            ChatIconButton(
                symbol: isBack ? "chevron.left" : "xmark",
                help: isBack ? String(localized: "Back to Chat") : String(localized: "Hide Chat")
            ) {
                if isBack { chat.history.close() } else { window.isChatVisible = false }
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .geometryGroup()
            .offset(x: -leading)
            Spacer()
            HStack(spacing: 0) {
                ChatIconButton(symbol: "square.and.pencil", help: String(localized: "New Chat")) {
                    chat.startNew()
                    chat.history.close()
                }
                .disabled(chat.isEmpty && !isBack)
                ChatIconButton(symbol: "clock", help: String(localized: "All Chats"), isOn: chat.history.isShown) {
                    if chat.history.isShown { chat.history.close() } else { chat.showAll() }
                }
                // One button for both ways, so it keeps its place.
                ChatIconButton(
                    symbol: window.isChatWide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    help: window.isChatWide ? String(localized: "Back to Sidebar") : String(localized: "Open as Page")
                ) {
                    window.isChatWide.toggle()
                }
            }
        }
        .padding(Self.inset)
    }
}

/// A header button: its symbol alone, a light fill under the pointer.
private struct ChatIconButton: View {
    let symbol: String
    let help: String
    /// Whether what it shows is shown.
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { ChatIcon(symbol: symbol, isOn: isOn) }
            .buttonStyle(.plain)
            .help(help)
            .accessibilityLabel(help)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ChatIcon: View {
    let symbol: String
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Image(systemName: symbol)
            .contentTransition(.symbolEffect(.replace))
            .font(.system(size: 13.5, weight: .medium))
            .frame(width: 34, height: 34)
            .background(isOn ? Theme.fill : isHovered && isEnabled ? GlassMenu.hover : .clear, in: Circle().inset(by: 3))
            .contentShape(.circle)
            .opacity(isEnabled ? 1 : 0.35)
            .onHover { isHovered = $0 }
    }
}

// MARK: Empty

/// With no model yet: whose it can be. The button to connect one is where
/// the field will be.
private struct ConnectModel: View {
    var body: some View {
        VStack(spacing: 6) {
            LogoFan()
                .padding(.bottom, 18)
            Text("Bring Your Own AI")
                .font(.system(size: 16, weight: .semibold))
            Text("An app you have, an API key or a local model.")
                .font(Theme.chatSmall)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
    }
}

/// A few logos held as cards, each cut out of the one before it.
private struct LogoFan: View {
    private static let cards: [(logo: String, angle: Double, drop: CGFloat)] = [
        ("claude-code", -10, 5), ("openai", -3, 0), ("google", 4, 0), ("ollama", 11, 6),
    ]
    private static let size: CGFloat = 44
    private static let gap: CGFloat = 3

    var body: some View {
        HStack(spacing: -8) {
            ForEach(Self.cards, id: \.logo) { card in
                ZStack {
                    RoundedRectangle(cornerRadius: Self.size * 0.27 + Self.gap, style: .continuous)
                        .frame(width: Self.size + Self.gap * 2, height: Self.size + Self.gap * 2)
                        .rotationEffect(.degrees(card.angle))
                        .offset(y: card.drop)
                        .blendMode(.destinationOut)
                    Image("model-" + card.logo)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.size, height: Self.size)
                        .rotationEffect(.degrees(card.angle))
                        .offset(y: card.drop)
                }
                .frame(width: Self.size, height: Self.size)
            }
        }
        // Room for what the angles take past the frames.
        .padding(12)
        .compositingGroup()
        .padding(-12)
        .accessibilityHidden(true)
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
