import SwiftUI
import VaultKit

/// A base: its name and Options in the navigation bar, its views as tabs on
/// one capsule, then the open view, filling the page as on the Mac. Tapping
/// an item opens the note full screen; the bar's + makes one.
struct BaseScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let baseID: String
    @State private var pageWidth: CGFloat = 402
    /// The notes have scrolled up to the bar: its name leaves them the room.
    @State private var isScrolled = false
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
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { pageWidth = $0 }
        .navigationBarTitleDisplayMode(.inline)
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
        .onChange(of: model.dockFold.isAtTop) { _, isAtTop in
            if router.path.last == .base(baseID) { isScrolled = !isAtTop }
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

    @ViewBuilder
    private func content(_ node: SidebarNode) -> some View {
        let view = model.currentView(of: node)
        let offersWebImages = WebImagesOffer.shared.isOpen && model.canOpen(node) && model.hasWebCovers(view, of: node)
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
                // Another view starts at its top.
                .onChange(of: view.id) { isScrolled = false }
                .safeAreaInset(edge: .top, spacing: 8) {
                    ViewTabs(node: node, selected: view.id)
                        .padding(.top, 6)
                }
            } else {
                LockedPlaceholder(message: String(localized: "“\(model.displayName(node))” is locked.")) { await model.unlock(node) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // The name and Options sit in the bar beside Back, to leave the
        // page to the view. Everything else about the base is in Options.
        .toolbar {
            // On the left, right after Back.
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 6) {
                    BaseIcon(icon: model.baseIcon(node), size: 15)
                    Text(model.displayName(node))
                        .font(.headline)
                        .lineLimit(1)
                }
                // The bar gives a leading item hardly any width of its own:
                // it takes the room left between Back and the buttons on
                // the right, and truncates past it.
                .frame(width: titleWidth(offersWebImages: offersWebImages), alignment: .leading)
                .opacity(isScrolled ? 0 : 1)
                .animation(Theme.quick, value: isScrolled)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)
            // The view's covers are on the web and this iPhone does not
            // load them: a picture with an orange mark, before Options,
            // offers to turn them on.
            // Off by default, as a note from someone else could see when
            // it is opened.
            if offersWebImages {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        asksWebImages = true
                    } label: {
                        // In a palette, the first style paints the badge,
                        // the second the picture.
                        Image(systemName: "photo.badge.exclamationmark")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.orange, Color.primary)
                    }
                    .accessibilityLabel("Show Web Images")
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Options", systemImage: "slider.horizontal.3") { model.options.open(baseID) }
            }
        }
    }

    /// The page's width less the margins, Back, and the buttons on the right
    /// with their glass.
    private func titleWidth(offersWebImages: Bool) -> CGFloat {
        let trailing: CGFloat = 52 + (offersWebImages ? 64 : 0)
        return max(60, pageWidth - Theme.margin * 2 - 52 - 12 - trailing - 12)
    }
}

/// The base's views as tabs, then a + in a glass circle that adds a view of
/// a layout picked in its menu, as on the Mac.
private struct ViewTabs: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let selected: String

    var body: some View {
        let views = model.config(of: node)?.views ?? [.defaultList]
        TabStrip(
            items: views.map { TabItem(id: $0.id, title: $0.name, icon: $0.iconChoice) },
            selection: selected, pick: { model.selectView($0, in: node) }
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
                    .foregroundStyle(Color.primary)
                    .frame(width: Theme.buttonSize, height: Theme.buttonSize)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(.circle)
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
