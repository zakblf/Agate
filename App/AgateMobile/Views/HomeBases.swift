import SwiftUI
import VaultKit

/// Says how many bases there are, or how many the tab picked has.
struct HomeBasesTitle: View {
    @Environment(MobileModel.self) private var model
    let filter: HomeFilter

    var body: some View {
        let count = model.homeBases(filter).count
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Bases")
                .accessibilityAddTraits(.isHeader)
            if count > 0 || !model.isIndexing {
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .contentTransition(.numericText())
                    .animation(Theme.motion, value: count)
            }
        }
        .padding(.horizontal, HomeLook.inset)
    }
}

private extension MobileModel {
    /// All of them by name; the favorites and a collection's in the order
    /// they are given.
    func homeBases(_ filter: HomeFilter) -> [SidebarNode] {
        switch filter {
        case .all: basesByName
        case .favorites: favoriteBases
        case .collection(let name): sidebar.first { $0.kind == .category && $0.name == name }?.children ?? []
        }
    }
}

/// Every base on Home, as folders by name, a star on the favorites. The
/// favorites alone and the collections are tabs above, each with its own.
struct HomeBases: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let columns: Int
    let width: CGFloat
    /// Not when its title is the page's.
    let showsTitle: Bool
    /// The collections' tabs; none when all there is to pick is All.
    let filters: [HomeFilter]
    let top: HomeTop
    let pick: (HomeFilter) -> Void
    /// Minimum height below the tabs so a shorter collection keeps the scroll position.
    let reserve: CGFloat
    @Binding var filter: HomeFilter
    @Binding var dragged: BaseDrag?
    /// Reports the tabs slot's top edge in `HomeLook.scrollSpace`.
    let onSlotChange: (CGFloat) -> Void

    var body: some View {
        let bases = model.homeBases(filter)
        let names = model.categoryNames
        let hasFavorites = !model.favoriteBases.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            if showsTitle {
                HomeBasesTitle(filter: filter)
                    .font(HomeLook.title)
                    .padding(.bottom, 8)
            }
            if !filters.isEmpty {
                // Here while they scroll with the page, so a swipe that
                // starts on them moves it; `HomePage` lays them over its top
                // as they near it.
                HomeCollectionTabs(
                    filters: filters, filter: filter, top: top, isOverPage: false, dragged: $dragged, pick: pick)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(HomeLook.scrollSpace)).minY } action: {
                        onSlotChange($0)
                    }
            }
            Group {
                if model.allBases.isEmpty {
                    // Not said while the vault is still being read.
                    if !model.isIndexing {
                        EmptyState(
                            systemImage: "square.stack",
                            message: String(localized: "No bases yet."),
                            actionTitle: String(localized: "New Base")
                        ) {
                            model.basePrompt = .newBase()
                        }
                        .padding(.top, 60)
                    }
                } else if bases.isEmpty {
                    EmptyState(systemImage: "square.stack", message: String(localized: "No bases in this collection."))
                        .padding(.top, 60)
                } else {
                    grid(bases)
                        .padding(.horizontal, HomeLook.inset)
                        .padding(.top, 18)
                }
            }
            .animation(reduceMotion ? nil : Theme.motion, value: bases.map(\.id))
            .frame(minHeight: reserve, alignment: .top)
        }
        .onChange(of: names) { old, new in
            guard case .collection(let picked) = filter, !new.contains(picked) else { return }
            // Under its new name, if it only changed that.
            let renamed = old.count == new.count ? new.first { !old.contains($0) } : nil
            filter = renamed.map(HomeFilter.collection) ?? .all
        }
        // Its last one is no longer a favorite: its tab goes.
        .onChange(of: hasFavorites) {
            if !hasFavorites, filter == .favorites { filter = .all }
        }
    }

    // MARK: Folders

    private func grid(_ bases: [SidebarNode]) -> some View {
        // Two at the largest text sizes, where a name needs the room.
        let count = typeSize.isAccessibilitySize ? 2 : columns
        let gap: CGFloat = count > 2 ? 10 : 14
        let folder = max((width - gap * CGFloat(count - 1)) / CGFloat(count), 1)
        // All of them made as Home opens: a lazy grid would make each as it
        // scrolls in, and the scroll would wait for it.
        return RowsLayout(columns: count, spacing: gap, rowSpacing: 20) {
            ForEach(bases) { node in
                HomeFolder(node: node, width: folder, filter: filter, order: bases.map(\.id), dragged: $dragged)
            }
        }
        .animation(Theme.motion, value: count)
    }
}

/// The favorites and collections tabs (or menu) over Home's bases: one
/// instance, moving with the page and stopping beside the header buttons.
struct HomeCollectionTabs: View {
    @Environment(MobileModel.self) private var model
    let filters: [HomeFilter]
    let filter: HomeFilter
    let top: HomeTop
    /// Over the page, near its top or there; otherwise in it.
    let isOverPage: Bool
    @Binding var dragged: BaseDrag?
    let pick: (HomeFilter) -> Void

    var body: some View {
        TabsOrMenu(
            items: filters.map { TabItem(id: $0, title: $0.title) }, inset: HomeLook.inset, selection: filter,
            style: model.homePrefs.collectionTabs
        ) {
            tabs(filters)
                .modifier(HomeTabsNarrow(top: top, isOverPage: isOverPage))
        } menu: {
            menu(filters)
                .modifier(HomeTabsNarrow(top: top, isOverPage: isOverPage))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !isOverPage { top.setTabsHeight($0) } }
        .modifier(HomeTabsPlace(top: top, isOverPage: isOverPage))
    }

    /// All of them under the chosen one's name, for a vault with many; then
    /// what the chosen collection's tab has when held.
    private func menu(_ filters: [HomeFilter]) -> some View {
        TabMenu(label: "Collections", title: filter.title, inset: HomeLook.inset) {
            Picker("Collections", selection: Binding(get: { filter }, set: pick)) {
                ForEach(filters, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if case .collection(let name) = filter { CollectionButtons(name: name) }
        }
    }

    private func tabs(_ filters: [HomeFilter]) -> some View {
        TabStrip(
            items: filters.map { TabItem(id: $0, title: $0.title) }, selection: filter, inset: HomeLook.inset, pick: pick
        ) { id, tab in
            if case .collection(let name) = id {
                tab
                    .contentShape([.contextMenuPreview, .dragPreview], .capsule)
                    .modifier(CollectionDrag(name: name, dragged: $dragged))
                    .contextMenu { CollectionButtons(name: name) }
            } else {
                tab
            }
        } accessory: {
            EmptyView()
        }
    }
}

/// Shows the tabs in the page or over it, never both: they change over where
/// the two are at the same place, as wide.
private struct HomeTabsPlace: ViewModifier {
    let top: HomeTop
    let isOverPage: Bool

    func body(content: Content) -> some View {
        let isShown = (top.hasSlot && top.rise > 0) == isOverPage
        content
            .offset(y: isOverPage ? top.tabsY : 0)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

/// Narrows the collection tabs on the right over the last `PageTop.climb`
/// points so they never pass under Options and VaultSwitcher.
private struct HomeTabsNarrow: ViewModifier {
    let top: HomeTop
    let isOverPage: Bool

    func body(content: Content) -> some View {
        let trailing = PageTop.trailingRoom(buttons: 2, inset: HomeLook.inset) * (isOverPage ? PageTop.sideEase(top.rise) : 0)
        content
            .padding(.trailing, trailing)
    }
}

/// A base to make in a collection, and renaming or deleting it, as on the
/// Mac.
private struct CollectionButtons: View {
    @Environment(MobileModel.self) private var model
    let name: String

    var body: some View {
        Button("New Base in Collection…", systemImage: "square.stack") { model.basePrompt = .newBase(in: name) }
        Divider()
        Button("Rename Collection…", systemImage: "pencil") { model.basePrompt = .renameCollection(name) }
        Divider()
        Button("Delete Collection", systemImage: "minus.circle", role: .destructive) {
            Task { await model.deleteCategory(name) }
        }
    }
}

/// A collection is dragged to another place among them; a base dropped on
/// it goes last in it.
private struct CollectionDrag: ViewModifier {
    @Environment(MobileModel.self) private var model
    let name: String
    @Binding var dragged: BaseDrag?
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .background(isTargeted ? Theme.accentFill : .clear, in: .capsule)
            .onDrag {
                dragged = .collection(name)
                return NSItemProvider(object: BaseDrag.collection(name).text as NSString)
            }
            .onDrop(of: [.plainText], delegate: MoveDrop(isTargeted: $isTargeted, accepts: accepts) { [model, name] text in
                switch BaseDrag(text) {
                case .base(let id):
                    Task { await model.placeBase(id, before: nil, in: name) }
                case .collection(let other):
                    let before = model.categoryNames.landing(other, on: name)
                    Task { await model.moveCategory(other, before: before) }
                case nil: break
                }
            })
    }

    private func accepts() -> Bool {
        switch dragged {
        case .base(let id): model.node(id: id).map { model.category(of: $0) != name } ?? false
        case .collection(let other): other != name
        case nil: false
        }
    }
}

extension [String] {
    /// What `moved` is put before to take the place of `target`, the others
    /// making room: nil when it goes last.
    fileprivate func landing(_ moved: String, on target: String) -> String? {
        guard let from = firstIndex(of: moved), let to = firstIndex(of: target), from < to else { return target }
        return to + 1 < count ? self[to + 1] : nil
    }
}

/// A base as a folder, its icon and name under it. A tap opens the base, or
/// asks for its key; holding it gives its actions, or drags it to another
/// place.
private struct HomeFolder: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let node: SidebarNode
    let width: CGFloat
    let filter: HomeFilter
    /// The folders as they stand, to put a dragged one among them.
    let order: [String]
    @Binding var dragged: BaseDrag?
    @State private var isTargeted = false

    var body: some View {
        Button {
            router.open(.base(node.id))
        } label: {
            HomeFolderLabel(node: node)
                .font((width < 145 ? Font.footnote : .subheadline).weight(.semibold))
                .frame(width: width, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(FolderPressStyle())
        .environment(\.folderWidth, width)
        .contentShape([.contextMenuPreview, .dragPreview], .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(isTargeted ? Theme.accentFill : .clear)
                .padding(-5)
        }
        .onDrag {
            dragged = .base(node.id)
            return NSItemProvider(object: BaseDrag.base(node.id).text as NSString)
        }
        .onDrop(of: [.plainText], delegate: MoveDrop(isTargeted: $isTargeted, accepts: accepts) { text in
            if case .base(let id) = BaseDrag(text) { place(id) }
        })
        .contextMenu {
            BaseActionButtons(node: node)
        }
        .accessibilityLabel(node.name)
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        [model.canOpen(node) ? Counts.notes(model.noteCount(of: node)) : String(localized: "Locked"),
         model.isFavorite(node) ? String(localized: "Favorite") : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// All of them stay by name: only the favorites and a collection's are
    /// put in another order.
    private func accepts() -> Bool {
        guard filter != .all, case .base(let id) = dragged, id != node.id else { return false }
        return order.contains(id)
    }

    private func place(_ id: String) {
        let before = order.landing(id, on: node.id)
        Task {
            switch filter {
            case .all: break
            case .favorites: await model.placeFavorite(id, before: before)
            case .collection(let name): await model.placeBase(id, before: before.flatMap(model.node(id:)), in: name)
            }
        }
    }
}

/// A folder opens under the finger, as under the Mac's pointer.
private struct FolderPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isFolderPressed, configuration.isPressed)
    }
}

/// Its folder, its icon and its name: apart, so neither a finger on it
/// nor another size reads the base again.
private struct HomeFolderLabel: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeFolderArt(folder: model.homeFolder(node, loadsWeb: loadsWebImages))
            HStack(spacing: 5) {
                BaseIcon(icon: model.baseIcon(node), size: 13)
                Text(node.name)
                    .nameLines()
                if model.isFavorite(node) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .foregroundStyle(Color.primary)
            .padding(.leading, 3)
        }
    }
}

/// Rows of columns of one width, each child at the top of its row.
private struct RowsLayout: Layout {
    let columns: Int
    let spacing: CGFloat
    let rowSpacing: CGFloat

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let column = max((width - spacing * CGFloat(columns - 1)) / CGFloat(columns), 1)
        var y: CGFloat = 0
        return stride(from: 0, to: subviews.count, by: columns).flatMap { start in
            let row = subviews[start..<min(start + columns, subviews.count)].enumerated().map { place, subview in
                CGRect(
                    x: CGFloat(place) * (column + spacing), y: y, width: column,
                    height: subview.sizeThatFits(ProposedViewSize(width: column, height: nil)).height)
            }
            y = (row.map(\.maxY).max() ?? y) + rowSpacing
            return row
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 402
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}
