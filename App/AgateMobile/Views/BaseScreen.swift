import SwiftUI
import VaultKit

/// A base: its name and Options on a line at the top, its views as tabs on
/// one capsule, then the open view, filling the page as on the Mac. As the
/// notes scroll, the tabs rise to the name's place. Tapping an item opens the
/// note full screen; the bar's + makes one.
struct BaseScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let baseID: String
    @State private var top = BaseTop()
    @State private var asksWebImages = false

    var body: some View {
        Group {
            if let node = model.node(id: baseID) {
                content(node)
            } else {
                EmptyState(systemImage: "questionmark.folder", message: String(localized: "This base was moved or deleted."))
            }
        }
        .background(Theme.page)
        .safeAreaBar(edge: .top, spacing: 0) {
            BaseHeader(node: model.node(id: baseID), top: top, showWebImages: offersWebImages ? { asksWebImages = true } : nil)
        }
        // The page's own line in place of the system's bar, which keeps
        // every touch in its band from the tabs that rise there.
        .toolbarVisibility(.hidden, for: .navigationBar)
        .background(BackSwipe())
        // What turning them on means, before it is done.
        .alert("Show Web Images?", isPresented: $asksWebImages) {
            Button("Show Images") {
                withAnimation(Theme.motion) { WebImagesOffer.shared.turnOn() }
            }
            // No, and the button goes for good; Settings still turns
            // web images on.
            Button("Don’t Show Again") {
                withAnimation(Theme.motion) { WebImagesOffer.shared.decline() }
            }
            // Not now: the button stays.
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("The covers of this view are pictures on the web. To show them, Agate downloads them from their sites, which can then see when a note is shown, and from where. You can change this at any time in Settings.")
        }
        // Trashed, or locked under another name: back to where it was
        // opened from rather than a missing base.
        .onChange(of: model.node(id: baseID) == nil) { _, isGone in
            if isGone, router.path.last == .base(baseID) { router.path.removeLast() }
        }
        // Also once the base is found, when its screen opens before the
        // bases are read.
        .task(id: "\(baseID)|\(model.isUnlocked)|\(model.unlockedBases[baseID] != nil)|\(model.node(id: baseID) != nil)") {
            if let node = model.node(id: baseID) {
                model.rememberOpenedBase(node)
                await model.loadItems(node)
            }
        }
    }

    /// The view's covers are on the web and this iPhone does not load them.
    private var offersWebImages: Bool {
        guard WebImagesOffer.shared.isOpen, let node = model.node(id: baseID), model.canOpen(node) else { return false }
        return model.hasWebCovers(model.currentView(of: node), of: node)
    }

    @ViewBuilder
    private func content(_ node: SidebarNode) -> some View {
        let view = model.currentView(of: node)
        VStack(alignment: .leading, spacing: 0) {
            if model.canOpen(node) {
                // The tabs float over the view, which scrolls under them,
                // with nothing behind, as the bar at the bottom.
                BaseViewContent(node: node, view: view, newNote: {
                    Task { await model.newNote(in: node) }
                }, editFields: {
                    model.options.open(baseID, at: .baseFields)
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(BoardRoom(top: top, isBoard: view.isBoard))
                .background { BaseTopFollower(top: top, page: .base(baseID), isBoard: view.isBoard) }
                // Another view starts at its top, the tabs where they are.
                .onChange(of: "\(view.id)|\(view.type)|\(view.isBoard)") {
                    Task { await model.dockFold.startOver(isBoard: view.isBoard) { model.topPage } }
                }
                .safeAreaInset(edge: .top, spacing: 8) {
                    ViewTabs(node: node, selected: view.id)
                        .padding(.top, BaseTop.gap)
                        .modifier(RisingTabs(top: top, trailing: BaseTop.button + (offersWebImages ? Theme.buttonSize + Theme.barSpacing : 0)))
                }
            } else {
                LockedPlaceholder(message: String(localized: "“\(model.displayName(node))” is locked.")) { await model.unlock(node) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: The top

/// How far a base's tabs have risen to its name's place, from 0 to 1. Read
/// only by what moves: the page is not drawn again as it scrolls.
@MainActor
@Observable
private final class BaseTop {
    var rise: CGFloat = 0

    /// Between the header's buttons and the tabs' glass.
    static let gap: CGFloat = 10
    /// From the tabs' place to the header's line: the strip's glass is as
    /// high as a button, with 4 points over it.
    static let climb: CGFloat = Theme.buttonSize + gap + 4
    /// A round button of the header, and the space beside it.
    static let button: CGFloat = Theme.buttonSize + 8
}

/// Back, the base's name, and Options, where the system's bar would have
/// them. Everything else about the base is in Options.
private struct BaseHeader: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Nil once the base is gone.
    let node: SidebarNode?
    let top: BaseTop
    /// Offers to load the covers that are on the web.
    let showWebImages: (() -> Void)?

    var body: some View {
        HStack(spacing: Theme.barSpacing) {
            RoundButton(systemImage: "chevron.left", label: String(localized: "Back")) { dismiss() }
            if let node {
                HStack(spacing: 6) {
                    BaseIcon(icon: model.baseIcon(node), size: 15)
                    Text(model.displayName(node))
                        .font(.headline)
                        .lineLimit(1)
                }
                .modifier(LeavingName(top: top))
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            // A picture with an orange mark, before Options, offers to turn
            // web images on. Off by default, as a note from someone else
            // could see when it is opened.
            if let showWebImages {
                Button(action: showWebImages) {
                    // In a palette, the first style paints the badge, the
                    // second the picture.
                    RoundLabel {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 17, weight: .medium))
                            .imageScale(.large)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.orange, Color.primary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show Web Images")
            }
            if let node {
                RoundButton(systemImage: "slider.horizontal.3", label: String(localized: "Options")) { model.options.open(node.id) }
            }
        }
        .padding(.horizontal, Theme.barMargin)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

/// Follows the page's scroll, while this base is the page. A board's columns
/// scroll, not the board: its tabs rise at once.
private struct BaseTopFollower: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let top: BaseTop
    let page: Route
    let isBoard: Bool

    var body: some View {
        let rise = model.dockFold.rise
        Color.clear
            .onChange(of: rise) {
                guard router.path.last == page else { return }
                // All the way at once, it was not by a finger.
                if !isBoard, abs(top.rise - rise) < 1 {
                    top.rise = rise
                } else if rise == 0 || rise == 1 {
                    withAnimation(Theme.motion) { top.rise = rise }
                }
            }
            // Held between the two, it waits for the finger to leave.
            .task(id: rise) {
                guard !isBoard, router.path.last == page else { return }
                while rise > 0, rise < 1 {
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                    model.dockFold.settleRise()
                }
            }
    }
}

/// The tabs: narrower first, then up between Back and Options, which they
/// never pass under.
private struct RisingTabs: ViewModifier {
    let top: BaseTop
    let trailing: CGFloat

    func body(content: Content) -> some View {
        let side = Self.ease(top.rise / 0.45), up = Self.ease((top.rise - 0.2) / 0.8)
        content
            .padding(.leading, BaseTop.button * side)
            .padding(.trailing, trailing * side)
            .offset(y: -BaseTop.climb * up)
    }

    private static func ease(_ value: CGFloat) -> CGFloat {
        let x = min(max(value, 0), 1)
        return x * x * (3 - 2 * x)
    }
}

/// The name, gone before the tabs are at its place.
private struct LeavingName: ViewModifier {
    let top: BaseTop

    func body(content: Content) -> some View {
        content
            .opacity(1 - min(top.rise * 1.8, 1))
            .offset(y: -12 * top.rise)
    }
}

/// A board takes the room its tabs leave, its columns' names staying under
/// them.
private struct BoardRoom: ViewModifier {
    let top: BaseTop
    let isBoard: Bool

    func body(content: Content) -> some View {
        content.padding(.top, isBoard ? -BaseTop.climb * top.rise : 0)
    }
}

/// How a base shows its views, in every base, picked in Settings ›
/// Appearance.
enum ViewBarStyle: String, CaseIterable {
    /// Tabs with their icons and names; the open one's name alone, as on the
    /// Mac; or a menu.
    case names, icons, menu

    static let key = "viewBarStyle"

    var title: String {
        switch self {
        case .names: String(localized: "Names")
        case .icons: String(localized: "Icons")
        case .menu: String(localized: "Menu")
        }
    }

    var symbol: String {
        switch self {
        case .names: "textformat"
        case .icons: "square.grid.2x2"
        case .menu: "chevron.up.chevron.down"
        }
    }
}

/// The base's views, then a new one of a layout picked in a menu: tabs with
/// a + after them, or a menu under the open one's name.
private struct ViewTabs: View {
    @Environment(MobileModel.self) private var model
    @AppStorage(ViewBarStyle.key) private var style = ViewBarStyle.names
    let node: SidebarNode
    let selected: String

    var body: some View {
        let views = model.config(of: node)?.views ?? [.defaultList]
        if style == .menu {
            menu(views)
        } else {
            tabs(views)
        }
    }

    private func menu(_ views: [ViewConfig]) -> some View {
        let open = views.first { $0.id == selected } ?? views.first ?? .defaultList
        return Menu {
            Picker("Views", selection: Binding(get: { selected }, set: { model.selectView($0, in: node) })) {
                ForEach(views) { IconMenuLabel(title: $0.name, icon: $0.iconChoice) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Menu("New View", systemImage: "plus") { NewViewButtons(node: node) }
        } label: {
            HStack(spacing: 6) {
                IconGlyph(icon: open.iconChoice)
                    .font(.caption.weight(.medium))
                Text(open.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 16)
            .frame(height: Theme.buttonSize)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Views")
        .accessibilityValue(open.name)
        // At the tabs' place.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.margin)
        .padding(.vertical, 4)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }

    private func tabs(_ views: [ViewConfig]) -> some View {
        TabStrip(
            items: views.map { TabItem(id: $0.id, title: $0.name, icon: $0.iconChoice) },
            selection: selected, namesOpenOnly: style == .icons, pick: { model.selectView($0, in: node) }
        ) { id, tab in
            // Held, its options, as a right click on the Mac.
            tab
                .contentShape(.contextMenuPreview, .capsule)
                .contextMenu {
                    if let view = views.first(where: { $0.id == id }) {
                        ViewButtons(node: node, view: view)
                    }
                }
        } accessory: {
            Menu {
                NewViewButtons(node: node)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize - 8)
                    .contentShape(.capsule)
            }
            .accessibilityLabel("New View")
        }
    }
}

/// The open view of a base, or why it is empty, as on the Mac: no notes
/// yet, with New Note, or filters that hide them all, with Clear Filters.
struct BaseViewContent: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let newNote: () -> Void
    /// Opens Options on the base's fields.
    var editFields: () -> Void = {}

    var body: some View {
        let config = model.config(of: node)
        let items = model.visibleItems(of: node, view: view)
        let isLoaded = model.content(of: node)?.isLoaded == true
        Group {
            if isLoaded, model.loadedItems(of: node).isEmpty {
                EmptyState(
                    systemImage: "doc",
                    message: String(localized: "No notes yet."),
                    actionTitle: String(localized: "New Note"), action: newNote)
            } else if isLoaded, items.isEmpty, view.filter?.isEmpty == false {
                EmptyState(
                    systemImage: "line.3.horizontal.decrease",
                    message: String(localized: "No notes match these filters."),
                    actionTitle: String(localized: "Clear Filters")
                ) {
                    Task { await model.updateView(view.id, of: node) { $0.filter = nil } }
                }
            } else {
                switch view.type {
                // Lines, with a box when the view has a checkbox.
                case .list:
                    ChecklistLayout(node: node, view: view, config: config, items: items)
                case .table:
                    TableLayout(node: node, view: view, config: config, items: items)
                        .dynamicTypeSize(...Theme.cardTypeLimit)
                // Grouped by a Select field, cards show in its columns.
                case .cards where view.isBoard:
                    KanbanLayout(node: node, view: view, config: config, items: items, editFields: editFields)
                case .cards: CardsLayout(node: node, view: view, config: config, items: items)
                }
            }
        }
        .refreshable { await model.loadItems(node) }
    }
}
