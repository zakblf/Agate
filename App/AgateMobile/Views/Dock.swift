import SwiftUI

/// The bar over every page: Home, Bases, Chat, while AI is on, and Search,
/// on one capsule of glass. That glass is what opens: it narrows to the
/// search field, whose keys part from it, and the chat's panel grows from
/// it. Our own rather than the system's, whose glass cannot do either.
struct Dock: View {
    @Environment(MobileModel.self) private var model
    /// The search row in the bar's place.
    let isSearching: Bool
    let search: SearchQuery
    /// Where the chat's panel finds the glass it grows from.
    let glass: Namespace.ID
    let pick: (AppTab) -> Void
    let closeSearch: () -> Void
    @Namespace private var shapes

    /// The system's bar: its height, and its distance to the screen's edges.
    private static let height: CGFloat = 60
    private static let inset: CGFloat = 21
    /// What a page leaves it at the bottom, and what the results leave the
    /// search row.
    static let room: CGFloat = 49
    static let searchRoom: CGFloat = Theme.buttonSize + 8
    static let panelID = "chat"

    var body: some View {
        VStack(spacing: 8) {
            if isSearching {
                SearchListPanel(search: search)
            }
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ZStack {
                        if isSearching {
                            SearchField(search: search, shapes: shapes)
                                .transition(.opacity)
                        } else {
                            tabs
                                .transition(.opacity.animation(Theme.quick))
                        }
                    }
                    .frame(height: isSearching ? Theme.buttonSize : Self.height)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    if isSearching {
                        SearchKeys(search: search, close: closeSearch)
                    }
                }
            }
            // The panel hides what it grows from until it is back: this,
            // rather than the bar.
            .background {
                Color.clear
                    .matchedTransitionSource(id: Self.panelID, in: glass) {
                        $0.clipShape(.rect(cornerRadius: Self.height / 2))
                    }
            }
            .opacity(model.showsChat ? 0 : 1)
        }
        .padding(.horizontal, isSearching ? Theme.margin : Self.inset)
        .padding(.bottom, isSearching ? 8 : Self.inset)
        .frame(maxHeight: .infinity, alignment: .bottom)
        // The keyboard covers the bar and lifts the search row.
        .ignoresSafeArea(isSearching ? [] : .all, edges: .bottom)
        .animation(Theme.motion, value: isSearching)
        .animation(Theme.motion, value: search.shown)
        .animation(Theme.motion, value: model.showsChat)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            item("Home", "house.fill", tab: .home)
            item("Bases", "square.stack.3d.up.fill", tab: .bases)
            if AISettings.shared.isOn {
                button("Chat", "sparkles", isOn: false) { model.showsChat = true }
            }
            item("Search", "magnifyingglass", tab: .search)
        }
        .padding(4)
        .animation(Theme.motion, value: model.tab)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func item(_ title: LocalizedStringKey, _ symbol: String, tab: AppTab) -> some View {
        button(title, symbol, isOn: model.tab == tab) { pick(tab) }
    }

    private func button(
        _ title: LocalizedStringKey, _ symbol: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 24)
                    .matchedGeometryEffect(
                        id: symbol == "magnifyingglass" ? "magnifier" : symbol, in: shapes, properties: .position)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.primary)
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
        .accessibilityAddTraits(isOn ? .isSelected : [])
        // As iOS's bar, held down at the largest text sizes.
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}

extension View {
    /// A page that ends over the bar, and fades under it. The system's own
    /// bar stays away.
    func overDock(_ room: CGFloat) -> some View {
        toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: room)
            }
    }
}
