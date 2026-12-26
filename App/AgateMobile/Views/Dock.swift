import SwiftUI
import VaultKit

/// The bar over every page: Home, the tabs, Chat and Search on one glass, their
/// symbols alone, and beside it the + that makes something new. The glass is
/// what opens: it grows into the chat's panel, and widens into the search
/// field, then into a band on the keyboard that holds it. Our own rather
/// than the system's, whose glass can do neither. While AI is off, the
/// others share it. Over the tabs, it is their search, between the button
/// back to the one in front and the +, or the button that closes those
/// chosen. As a page scrolls down, it folds to the one button
/// picked in Settings and the +, both a little smaller.
struct Dock: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The search field in the bar's place.
    let isSearching: Bool
    let search: SearchQuery
    let pick: (DockItem) -> Void
    let closeSearch: () -> Void
    /// The chat's panel as a page, rather than half the screen.
    @State private var isFull = false
    /// How far the finger pulls the panel's top up.
    @State private var pull: CGFloat = 0
    @AppStorage(DockItem.foldedKey) private var foldedItem = DockItem.home
    @Namespace private var shapes

    /// The bar's height, less than the system's tab bar, which has names
    /// under its symbols, and folded; and its distance to the screen's edges,
    /// where its round ends follow the corners.
    fileprivate static let height: CGFloat = 56
    private static let foldedHeight: CGFloat = 48
    private static let inset: CGFloat = 26
    private static let spacing: CGFloat = 8
    /// Around the buttons, in the glass.
    private static let edge: CGFloat = 4
    /// What a page leaves it at the bottom.
    static let room: CGFloat = 50
    /// The search field's band, on the keyboard: what the results leave it.
    /// It goes on under the keyboard, behind its round corners.
    static let bandHeight: CGFloat = SearchField.height + bandEdge * 2
    private static let bandEdge: CGFloat = 10
    private static let bandMargin: CGFloat = 12
    private static let bandRadius: CGFloat = 32
    private static let bandUnder: CGFloat = 40
    /// The panel, as a sheet of iOS at half its height.
    static let panelInset: CGFloat = 8
    private static let panelRadius: CGFloat = 40

    var body: some View {
        let isChatting = model.showsChat
        let isTabs = model.tab == .tabs && !isChatting
        let isChoosing = isTabs && model.pages.chosen != nil
        let isFolded = model.dockFold.isFolded && !isChatting && model.tab == .home
        let barHeight = isFolded ? Self.foldedHeight : Self.height
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let screen = proxy.size.height + insets.top + insets.bottom
            let keyboard = insets.bottom > 100 ? insets.bottom : 0
            // On the keyboard as one types; in the bar's place as one looks
            // through the results.
            let isBand = (isSearching || isTabs && model.pages.isTyping) && keyboard > 0
            let page = screen - insets.top - Self.panelInset * 2
            let half = (screen * 0.53).rounded()
            let panel = CGSize(width: proxy.size.width - Self.panelInset * 2, height: isFull ? page : half)
            let height = isChatting ? min(max(panel.height + pull, Self.height), page + Self.panelInset)
                : isBand ? Self.bandHeight + Self.bandUnder : barHeight
            let glass = RoundedRectangle(
                cornerRadius: isChatting ? Self.panelRadius : isBand ? Self.bandRadius : height / 2, style: .continuous)
            // The whole screen: past the safe area, a taller panel would move
            // up by what it lacks there.
            ZStack(alignment: .bottom) {
                // The page darkens behind the panel, which a tap there closes.
                if isChatting {
                    Color.black.opacity(scheme == .dark ? 0.4 : 0.2)
                        .contentShape(.rect)
                        .onTapGesture { model.showsChat = false }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                HStack(alignment: .bottom, spacing: Self.spacing) {
                    if isTabs, !isChoosing, !isBand {
                        backToTab
                            .geometryGroup()
                            .transition(Self.keys(from: 36))
                    }
                    ZStack(alignment: .bottom) {
                        if isChatting {
                            ChatPanel(size: panel, keyboard: keyboard, shapes: shapes, isFull: $isFull, pull: $pull) {
                                release(at: $0, half: half, page: page)
                            }
                            .frame(height: height)
                            .transition(Self.relay)
                        } else if isSearching {
                            SearchField(search: search, isFilled: isBand, close: closeSearch)
                                .frame(height: isBand ? SearchField.height : Self.height)
                                .padding(.horizontal, isBand ? Self.bandMargin : 0)
                                .padding(.bottom, isBand ? Self.bandEdge + Self.bandUnder : 0)
                                .transition(Self.relay)
                        } else if isChoosing {
                            CloseTabsButton()
                                .frame(height: Self.height)
                                .transition(Self.relay)
                        } else if isTabs {
                            TabSearchField(pages: model.pages, isFilled: isBand)
                                .frame(height: isBand ? SearchField.height : Self.height)
                                .padding(.horizontal, isBand ? Self.bandMargin : 0)
                                .padding(.bottom, isBand ? Self.bandEdge + Self.bandUnder : 0)
                                .transition(Self.relay)
                        } else {
                            // At its full width whatever the glass's,
                            // which closes over it as it folds.
                            tabs(isFolded: isFolded, width: proxy.size.width - Self.inset * 2 - Self.spacing - Self.height)
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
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
                    .glassEffect(isChatting || isBand ? .regular : .regular.interactive(), in: glass)
                    // Folded, a disc as the +, which keeps its place.
                    .padding(.trailing, isFolded ? proxy.size.width - (Self.inset + Self.foldedHeight) * 2 - Self.spacing : 0)
                    if !isSearching, !isChatting, !isChoosing, !isBand {
                        NewButton(size: barHeight)
                            .geometryGroup()
                            .transition(Self.keys(from: -36))
                    }
                }
                // As one: what comes and goes rides over the keyboard too.
                .frame(height: screen, alignment: .bottom)
                .geometryGroup()
                .padding(.horizontal, isChatting ? Self.panelInset : isBand ? 0 : Self.inset)
                // The keyboard covers the bar and lifts the search field; the
                // panel goes under it, and makes room itself.
                .offset(y: -(isChatting ? Self.panelInset : isBand ? keyboard - Self.bandUnder : Self.inset))
                .animation(motion, value: isBand)
            }
            .frame(width: proxy.size.width, height: screen, alignment: .bottom)
            .offset(y: -insets.top)
        }
        .animation(motion, value: isSearching)
        .animation(motion, value: isChatting)
        .animation(motion, value: isTabs)
        .animation(motion, value: isChoosing)
        .animation(motion, value: isFolded)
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

    /// The discs beside the glass: out of it once it is there, and gone
    /// before it changes.
    private static func keys(from x: CGFloat) -> AnyTransition {
        .asymmetric(
            insertion: .offset(x: x).combined(with: .scale(scale: 0.7)).combined(with: .opacity.animation(late)),
            removal: atOnce)
    }
    /// Gone before the glass is over it.
    private static let atOnce = AnyTransition.opacity.animation(.easeOut(duration: 0.06))

    private var motion: Animation { reduceMotion ? Theme.quick : Theme.motion }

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

    /// Over the tabs, back to the one in front.
    private var backToTab: some View {
        Button { pick(.tabs) } label: {
            Image(systemName: DockItem.tabs.litSymbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.primary)
                .frame(width: Self.height, height: Self.height)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to Current Tab")
    }

    /// The buttons, each at its place. Folding, they gather where the one
    /// kept lands, the others gone on the way; opening, they come out of it
    /// one after the other. Only moved, never laid out anew, so a page that
    /// scrolls under them stays smooth.
    private func tabs(isFolded: Bool, width: CGFloat) -> some View {
        let items = DockItem.shown
        let kept = foldedItem.orHome
        let keptIndex = items.firstIndex(of: kept) ?? 0
        let slot = max(0, width - Self.edge * 2) / CGFloat(items.count)
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                let isAway = isFolded && item != kept
                button(item, isFolded: isFolded)
                    .frame(width: slot)
                    .scaleEffect(isAway ? 0.5 : isFolded ? Self.foldedHeight / Self.height : 1)
                    .opacity(isAway ? 0 : 1)
                    .animation(isFolded ? Theme.quick : Theme.quick.delay(Double(abs(index - keptIndex)) * 0.03), value: isFolded)
                    .offset(
                        x: isFolded ? Self.foldedHeight / 2 - Self.edge - slot * (CGFloat(index) + 0.5) : 0,
                        y: isFolded ? (Self.height - Self.foldedHeight) / 2 : 0)
                    .animation(motion, value: isFolded)
                    .allowsHitTesting(!isAway)
                    .accessibilityHidden(isAway)
            }
        }
        .padding(Self.edge)
        .frame(width: max(0, width), height: Self.height)
        .animation(motion, value: model.tab)
        .animation(Theme.quick, value: model.router?.path.isEmpty)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func button(_ item: DockItem, isFolded: Bool) -> some View {
        let isOn = self.isOn(item)
        return Button { pick(item) } label: {
            Image(systemName: isOn ? item.litSymbol : item.symbol)
                .font(.system(size: 22, weight: .medium))
                // The sparkles go to the stone.
                .matchedGeometryEffect(id: item.symbol, in: shapes, properties: .position)
                .foregroundStyle(Color.primary)
                // Flat: glass would keep them bright as they fade.
                .compositingGroup()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    // Alone, it needs no mark.
                    if isOn, !isFolded {
                        ChosenCapsule()
                            .matchedGeometryEffect(id: "chosen", in: shapes)
                            .transition(.opacity)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(item == .tabs ? Counts.tabs(model.pages.all.count) : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        // As iOS's bar, held down at the largest text sizes.
        .accessibilityShowsLargeContentViewer { Label(item.title, systemImage: item.symbol) }
    }

    private func isOn(_ item: DockItem) -> Bool {
        switch item {
        // On Home alone: elsewhere, it is the way back to it.
        case .home: model.tab == .home && model.router?.path.isEmpty != false
        // These take the bar's place.
        case .tabs, .search, .chat: false
        }
    }
}

/// The + beside the bar: a note in the base shown, or in that of the note
/// shown, from one of its templates or blank, in a menu when it has some;
/// elsewhere, a menu of a collection, a base, or a blank note, in the base
/// used last or in another. Over the tabs, a new one.
private struct NewButton: View {
    @Environment(MobileModel.self) private var model
    let size: CGFloat
    /// The menu shows: the accent waits behind it, out of sight.
    @State private var isMenuShown = false
    @State private var isPressed = false

    var body: some View {
        Group {
            if model.tab == .tabs {
                Button { model.openNewTab() } label: { glass }
                    .accessibilityLabel("New Tab")
            } else if let base {
                // An empty one, as a base starts with, makes a blank note.
                let templates = (model.config(of: base)?.templates ?? []).filter {
                    $0.title != nil || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                if !templates.isEmpty {
                    menu(String(localized: "New Note"), [
                        templates.map { template in
                            .init(title: template.name, image: "doc.text") {
                                Task { await model.newNote(in: base, templateID: template.id) }
                            }
                        },
                        [.init(title: String(localized: "New Note"), image: "square.and.pencil") {
                            Task { await model.newNote(in: base, templateID: BaseConfig.blankTemplateID) }
                        }],
                    ])
                } else {
                    Button {
                        Task { await model.newNote(in: base) }
                    } label: {
                        glass
                    }
                    .accessibilityLabel("New Note")
                }
            } else {
                menu(String(localized: "New"), [[
                    .init(title: String(localized: "New Collection"), image: "rectangle.stack.badge.plus") { model.basePrompt = .newCollection() },
                    .init(title: String(localized: "New Base"), image: "square.stack") { model.basePrompt = .newBase },
                ], newNotes])
            }
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .opacity(isLocked ? 0.4 : 1)
    }

    /// The base shown, or that of the note shown.
    private var base: SidebarNode? {
        guard model.tab == .home else { return nil }
        return switch model.router?.path.last {
        case .base(let id): model.node(id: id)
        case .note(let path): model.node(id: (model.movedPath(path) as NSString).deletingLastPathComponent)
        case .recent, nil: nil
        }
    }

    /// A note in the base used last, which its line names, nearest the
    /// finger; and in any other, the favorites first.
    private var newNotes: [GlassMenuButton.Item] {
        guard let last = model.newNoteBase else { return [] }
        let bases = model.favoriteBases + model.allBases.filter { !model.isFavorite($0) }
        let others = bases.filter { $0.id != last.id && $0.isBase && model.canOpen($0) }
        let new = { (base: SidebarNode) in
            Task { await model.newNote(in: base, templateID: BaseConfig.blankTemplateID) }
        }
        var items: [GlassMenuButton.Item] = []
        if !others.isEmpty {
            items.append(.init(title: String(localized: "New Note In…"), image: "square.stack", items: others.map { base in
                .init(
                    title: model.displayName(base),
                    picture: (IconChoice(model.baseIcon(base)) ?? .baseDefault).menuPicture) { _ = new(base) }
            }))
        }
        items.append(.init(title: String(localized: "New Note in \(model.displayName(last))"), image: "square.and.pencil") { _ = new(last) })
        return items
    }

    private var isLocked: Bool { base.map { !model.canOpen($0) } ?? false }

    /// The system's menu on plain glass, which it closes into, and over it
    /// the button as it is, gone while the menu shows.
    private func menu(_ label: String, _ sections: [[GlassMenuButton.Item]]) -> some View {
        GlassMenuButton(size: size, label: label, sections: sections, onShow: {
            isMenuShown = true
        }, onHide: {
            withAnimation(.easeOut(duration: 0.2).delay(0.25)) { isMenuShown = false }
        }, onPress: { isPressed = $0 })
        .frame(width: size, height: size)
        .overlay {
            glass
                .scaleEffect(isPressed && !isMenuShown ? 0.92 : 1)
                .animation(.spring(duration: 0.25), value: isPressed)
                .opacity(isMenuShown ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var glass: some View {
        Image(systemName: "plus")
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(Theme.onAccent)
            .scaleEffect(size / Dock.height)
            .frame(width: size, height: size)
            .glassEffect(.regular.tint(Theme.accent).interactive(), in: .circle)
            .contentShape(.circle)
    }
}

/// The system's menu on a button of plain glass. A SwiftUI Menu closes into
/// its label, so a tinted label turned the whole closing menu to the accent:
/// this one closes into clear glass, and says when it shows and goes.
private struct GlassMenuButton: UIViewRepresentable {
    struct Item {
        let title: String
        let picture: UIImage?
        /// Those of the menu it opens, in place of an action.
        var items: [Item] = []
        var action: () -> Void = {}

        init(title: String, picture: UIImage?, action: @escaping () -> Void) {
            self.title = title
            self.picture = picture
            self.action = action
        }

        init(title: String, image: String, action: @escaping () -> Void) {
            self.init(title: title, picture: UIImage(systemName: image), action: action)
        }

        init(title: String, image: String, items: [Item]) {
            self.title = title
            picture = UIImage(systemName: image)
            self.items = items
        }

        @MainActor var element: UIMenuElement {
            items.isEmpty
                ? UIAction(title: title, image: picture) { _ in action() }
                : UIMenu(title: title, image: picture, children: items.map { $0.element })
        }
    }

    let size: CGFloat
    let label: String
    let sections: [[Item]]
    let onShow: () -> Void
    let onHide: () -> Void
    let onPress: (Bool) -> Void

    func makeUIView(context: Context) -> MenuGlassButton {
        let button = MenuGlassButton()
        button.showsMenuAsPrimaryAction = true
        // The last one nearest to the finger.
        button.preferredMenuElementOrder = .fixed
        var config = UIButton.Configuration.glass()
        config.cornerStyle = .capsule
        button.configuration = config
        return button
    }

    func updateUIView(_ button: MenuGlassButton, context: Context) {
        button.isEnabled = context.environment.isEnabled
        button.accessibilityLabel = label
        button.onShow = onShow
        button.onHide = onHide
        button.onPress = onPress
        button.menu = UIMenu(children: sections.filter { !$0.isEmpty }.map { items in
            UIMenu(options: .displayInline, children: items.map { $0.element })
        })
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MenuGlassButton, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

private final class MenuGlassButton: UIButton {
    var onShow: () -> Void = {}
    var onHide: () -> Void = {}
    var onPress: (Bool) -> Void = { _ in }

    override var isHighlighted: Bool {
        didSet { if isHighlighted != oldValue { onPress(isHighlighted) } }
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        onShow()
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        onHide()
    }
}

extension View {
    /// A page that ends over the bar.
    func overDock(_ room: CGFloat) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: room)
        }
    }
}
