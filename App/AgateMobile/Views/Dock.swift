import SwiftUI

/// The bar over every page: Home, Bases, Chat and Search on one glass. That
/// glass is what opens: it grows into the chat's panel, and narrows to the
/// search field, whose keys part from it. Our own rather than the system's,
/// whose glass can do neither. While AI is off, it is as the system's: Home
/// and Bases on the left, and Search alone on the right, the glass that
/// opens.
struct Dock: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The search row in the bar's place.
    let isSearching: Bool
    let search: SearchQuery
    let pick: (AppTab) -> Void
    let closeSearch: () -> Void
    /// The chat's panel as a page, rather than half the screen.
    @State private var isFull = false
    /// How far the finger pulls the panel's top up.
    @State private var pull: CGFloat = 0
    @Namespace private var shapes

    /// The system's bar: its height, and its distance to the screen's edges.
    private static let height: CGFloat = 60
    private static let inset: CGFloat = 21
    /// Home and Bases on their own, and Search by itself, as the system's.
    private static let pairWidth: CGFloat = 188
    private static let circle: CGFloat = 62
    /// What a page leaves it at the bottom, and what the results leave the
    /// search row.
    static let room: CGFloat = 49
    static let searchRoom: CGFloat = Theme.buttonSize + 8
    /// The panel, as a sheet of iOS at half its height.
    static let panelInset: CGFloat = 8
    private static let panelRadius: CGFloat = 40

    var body: some View {
        let isChatting = model.showsChat
        let hasChat = AISettings.shared.isOn
        let isSplit = !hasChat && !isSearching && !isChatting
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let screen = proxy.size.height + insets.top + insets.bottom
            let keyboard = insets.bottom > 100 ? insets.bottom : 0
            let page = screen - insets.top - Self.panelInset * 2
            let half = (screen * 0.53).rounded()
            let panel = CGSize(width: proxy.size.width - Self.panelInset * 2, height: isFull ? page : half)
            let height = isChatting ? min(max(panel.height + pull, Self.height), page + Self.panelInset)
                : isSearching ? Theme.buttonSize : isSplit ? Self.circle : Self.height
            let glass = RoundedRectangle(cornerRadius: isChatting ? Self.panelRadius : height / 2, style: .continuous)
            // The whole screen: past the safe area, a taller panel would move
            // up by what it lacks there.
            ZStack(alignment: .bottom) {
                behind(isChatting: isChatting)
                VStack(spacing: 8) {
                    if isSearching {
                        SearchListPanel(search: search)
                    }
                    HStack(spacing: 8) {
                        ZStack(alignment: .bottom) {
                            if isChatting {
                                ChatPanel(size: panel, keyboard: keyboard, shapes: shapes, isFull: $isFull, pull: $pull) {
                                    release(at: $0, half: half, page: page)
                                }
                                .frame(height: height)
                                .transition(Self.relay)
                            } else if isSearching {
                                SearchField(search: search, shapes: shapes)
                                    .frame(height: Theme.buttonSize)
                                    // From the circle, it is there at once.
                                    .transition(hasChat ? Self.relay : .opacity.animation(Theme.quick))
                            } else if isSplit {
                                item("Search", "magnifyingglass", tab: .search, isAlone: true)
                                    .frame(width: Self.circle, height: Self.circle)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .transition(Self.relay)
                            } else {
                                tabs
                                    .transition(Self.relay)
                            }
                        }
                        // Glass places what comes and goes from its top,
                        // which moves: from its bottom, all is at its place
                        // at once, and the glass uncovers it.
                        .frame(height: page + Self.panelInset, alignment: .bottom)
                        .geometryGroup()
                        .frame(height: height, alignment: .bottom)
                        .frame(maxWidth: .infinity)
                        .clipShape(glass)
                        .contentShape(glass)
                        .glassEffect(isChatting ? .regular : .regular.interactive(), in: glass)
                        // From the right alone to the whole width.
                        .padding(.leading, isSplit ? proxy.size.width - Self.inset * 2 - Self.circle : 0)
                        if isSearching {
                            HStack(spacing: 8) {
                                SearchKeys(search: search, close: closeSearch)
                            }
                            .geometryGroup()
                            .transition(hasChat ? Self.keys : Self.lateKeys)
                        }
                    }
                    .background(alignment: .leading) {
                        if isSplit {
                            pages
                                .frame(width: Self.pairWidth)
                                .glassEffect(.regular.interactive(), in: .capsule)
                                .geometryGroup()
                                .transition(.asymmetric(insertion: .opacity.animation(Self.late), removal: Self.atOnce))
                        }
                    }
                }
                // As one: what comes and goes rides over the keyboard too.
                .frame(height: screen, alignment: .bottom)
                .geometryGroup()
                .padding(.horizontal, isChatting ? Self.panelInset : isSearching ? Theme.margin : Self.inset)
                // The keyboard covers the bar and lifts the search row; the
                // panel goes under it, and makes room itself.
                .offset(y: -(isChatting ? Self.panelInset : isSearching ? insets.bottom + 8 : Self.inset))
            }
            .frame(width: proxy.size.width, height: screen, alignment: .bottom)
            .offset(y: -insets.top)
        }
        .animation(motion, value: isSearching)
        .animation(motion, value: isChatting)
        .animation(motion, value: search.shown)
        .animation(motion, value: AISettings.shared.isOn)
        // At once: what is written in only leaves once it has faded.
        .onChange(of: isSearching) { if !isSearching { UIApplication.hideKeyboard() } }
        .onChange(of: isChatting) {
            guard !isChatting else { return }
            UIApplication.hideKeyboard()
            isFull = false
            pull = 0
        }
    }

    private static let late = Theme.quick.delay(Theme.quickDuration)
    /// One out, then the other in, while the glass is on its way.
    private static let relay = AnyTransition.asymmetric(
        insertion: .opacity.animation(late),
        removal: .opacity.animation(Theme.quick))

    /// The search row's keys, out of its field.
    private static let keys = AnyTransition.offset(x: -36).combined(with: .scale(scale: 0.7)).combined(with: .opacity)
    /// Once the circle has become the field, and gone before it closes.
    private static let lateKeys = AnyTransition.asymmetric(
        insertion: .offset(x: -36).combined(with: .scale(scale: 0.7)).combined(with: .opacity.animation(late)),
        removal: atOnce)
    /// Gone before the glass is over it.
    private static let atOnce = AnyTransition.opacity.animation(.easeOut(duration: 0.06))

    private var motion: Animation { reduceMotion ? Theme.quick : Theme.motion }

    /// The page fades under the bar, and darkens behind the panel, which a
    /// tap there closes.
    @ViewBuilder
    private func behind(isChatting: Bool) -> some View {
        if !isSearching {
            // Almost gone behind the names on the bar.
            LinearGradient(
                stops: [.init(color: Theme.page.opacity(0), location: 0), .init(color: Theme.page.opacity(0.85), location: 0.5),
                        .init(color: Theme.page.opacity(0.95), location: 1)],
                startPoint: .top, endPoint: .bottom)
                .frame(height: Self.height * 2)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
        if isChatting {
            Color.black.opacity(scheme == .dark ? 0.4 : 0.2)
                .contentShape(.rect)
                .onTapGesture { model.showsChat = false }
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    /// The panel let go: back in the bar, half the screen or a page,
    /// whichever is nearest to where it was going.
    private func release(at height: CGFloat, half: CGFloat, page: CGFloat) {
        withAnimation(motion) {
            if height < half * 0.6 {
                model.showsChat = false
            } else {
                isFull = height > (half + page) / 2
                if !isFull { UIApplication.hideKeyboard() }
            }
            pull = 0
        }
    }

    private var tabs: some View {
        bar {
            item("Home", "house.fill", tab: .home)
            item("Bases", "square.stack.3d.up.fill", tab: .bases)
            button("Chat", "sparkles", isOn: false) { model.showsChat = true }
            item("Search", "magnifyingglass", tab: .search)
        }
    }

    /// The bar's left, while AI is off.
    private var pages: some View {
        // Closer to each other, as the system's.
        bar(spacing: -8) {
            item("Home", "house.fill", tab: .home)
            item("Bases", "square.stack.3d.up.fill", tab: .bases)
        }
    }

    private func bar(spacing: CGFloat = 0, @ViewBuilder _ items: () -> some View) -> some View {
        HStack(spacing: spacing, content: items)
            .padding(4)
            .frame(height: Self.height)
            .animation(motion, value: model.tab)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isTabBar)
    }

    private func item(
        _ title: LocalizedStringKey, _ symbol: String, tab: AppTab, isAlone: Bool = false
    ) -> some View {
        button(title, symbol, isOn: !isAlone && model.tab == tab, isAlone: isAlone) { pick(tab) }
    }

    /// `isAlone`: a symbol on a glass of its own, without its name.
    private func button(
        _ title: LocalizedStringKey, _ symbol: String, isOn: Bool, isAlone: Bool = false, action: @escaping () -> Void
    ) -> some View {
        // Smaller when four share the bar.
        let isSmall = AISettings.shared.isOn
        return Button(action: action) {
            VStack(spacing: isSmall ? 2 : 5) {
                Image(systemName: symbol)
                    .font(.system(size: isAlone ? 24 : isSmall ? 19 : 23, weight: .medium))
                    .frame(height: isSmall ? 24 : 21)
                    // The magnifier goes to the head of the field, the
                    // sparkles to the stone.
                    .matchedGeometryEffect(id: symbol, in: shapes, properties: .position)
                if !isAlone {
                    Text(title)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Color.primary)
            // Flat: glass would keep them bright as they fade.
            .compositingGroup()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isOn {
                    ChosenCapsule()
                        .matchedGeometryEffect(id: "chosen", in: shapes)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        // As iOS's bar, held down at the largest text sizes.
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

extension View {
    /// A page that ends over the bar. The system's own bar stays away.
    func overDock(_ room: CGFloat) -> some View {
        toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: room)
            }
    }
}
