import SwiftUI
import VaultKit

/// A base: its name, Options and New Note in the navigation bar, its views
/// as tabs on one capsule, then the open view, filling the page as on the
/// Mac. Tapping an item opens the note full screen.
struct BaseScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let baseID: String
    @State private var pageWidth: CGFloat = 402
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
                // with nothing behind, as the tab bar at the bottom: only
                // the navigation bar blurs what passes under it, and fades
                // softly at its edge.
                BaseViewContent(node: node, view: view, newNote: {
                    Task { await newNote(in: node, view: view) }
                }, editFields: {
                    model.options.open(.base(baseID), at: [.root, .baseFields])
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .safeAreaInset(edge: .top, spacing: 8) {
                    ViewTabs(node: node, selected: view.id)
                        .dynamicTypeSize(...Theme.controlTypeLimit)
                        .padding(.top, 6)
                }
            } else {
                LockedPlaceholder(message: String(localized: "“\(model.displayName(node))” is locked.")) { await model.unlock(node) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // The name, Options and New Note sit in the bar beside Back, to
        // leave the page to the view. Everything else about the base is
        // in Options.
        .toolbar {
            // On the left, right after Back.
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 6) {
                    // Grayed while a locked base can't be read.
                    BaseIcon(
                        color: model.canOpen(node) ? model.baseColor(node) : Theme.secondaryText,
                        icon: model.baseIcon(node), size: 15)
                    Text(model.displayName(node))
                        .font(.headline)
                        .lineLimit(1)
                }
                // The bar gives a leading item hardly any width of its own:
                // it takes the room left between Back and the buttons on
                // the right, and truncates past it.
                .frame(width: titleWidth(canOpen: model.canOpen(node), offersWebImages: offersWebImages), alignment: .leading)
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
            // Two buttons of their own, each in its glass.
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.options.open(.base(baseID))
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("Options")
            }
            if model.canOpen(node) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    let templates = model.config(of: node)?.templates ?? []
                    if templates.count > 1 {
                        // A tap uses the default template; holding offers the others.
                        Menu {
                            ForEach(templates) { template in
                                Button(template.name, systemImage: "doc.text") {
                                    Task { await newNote(in: node, view: view, templateID: template.id) }
                                }
                            }
                        } label: {
                            Image(systemName: "plus")
                        } primaryAction: {
                            Task { await newNote(in: node, view: view) }
                        }
                        .accessibilityLabel("New Note")
                    } else {
                        Button {
                            Task { await newNote(in: node, view: view) }
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("New Note")
                    }
                }
            }
        }
    }

    /// The page's width less the margins, Back, and the buttons on the
    /// right with their glass.
    private func titleWidth(canOpen: Bool, offersWebImages: Bool) -> CGFloat {
        let trailing: CGFloat = (canOpen ? 116 : 52) + (offersWebImages ? 64 : 0)
        return max(60, pageWidth - Theme.margin * 2 - 52 - 12 - trailing - 12)
    }

    private func newNote(in node: SidebarNode, view: ViewConfig, templateID: String? = nil) async {
        let properties = ViewEngine.newItemProperties(for: view, config: model.config(of: node))
        let title = (model.config(of: node) ?? BaseConfig()).newNoteTitle(templateID: templateID)
        if let path = await model.createNote(in: node, title: title, properties: properties, templateID: templateID) {
            router.open(.note(path))
        }
    }
}

/// The base's views as tabs on one glass capsule, the open one on a
/// lighter capsule, then a + in a glass circle that adds a view of a
/// layout picked in its menu, as on the Mac.
private struct ViewTabs: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let selected: String
    @Namespace private var namespace

    var body: some View {
        let views = model.config(of: node)?.views ?? [.defaultList]
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassTabs {
                    ForEach(views) { view in
                        CapsuleTab(title: view.name, icon: view.iconChoice, isSelected: view.id == selected, namespace: namespace) {
                            // The spring the Mac's views move on.
                            withAnimation(Theme.motion) {
                                model.selectView(view.id, in: node)
                            }
                        }
                        .modifier(ViewTabHold(node: node, view: view))
                        .id(view.id)
                    }
                } accessory: {
                    Menu {
                        ForEach(ViewType.layouts, id: \.self) { type in
                            Button(type.defaultName, systemImage: type.symbol) {
                                Task { await model.addView(type, to: node) }
                            }
                        }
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
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 4)
            }
            .scrollClipDisabled()
            // A view just added, or picked in Options, comes into sight.
            .onChange(of: selected) { _, id in
                withAnimation(Theme.motion) { proxy.scrollTo(id) }
            }
        }
    }
}

/// Holding a view's tab opens the view's options right under it, as a
/// right click on the Mac.
private struct ViewTabHold: ViewModifier {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @State private var place = CGRect.zero
    @State private var held = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
            .gesture(HoldGesture {
                held += 1
                open()
            })
            .sensoryFeedback(.impact, trigger: held)
            .accessibilityAction(named: "View Options", open)
    }

    private func open() {
        withAnimation(Theme.motion) { model.selectView(view.id, in: node) }
        model.options.open(.base(node.id), at: [.view], under: place)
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
