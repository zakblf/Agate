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
    let columns: Int
    let width: CGFloat
    /// Not when its title is the page's.
    let showsTitle: Bool
    @Binding var filter: HomeFilter
    @State private var dragged: BaseDrag?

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
            if hasFavorites || !names.isEmpty {
                let all: [HomeFilter] = [.all] + (hasFavorites ? [.favorites] : []) + names.map(HomeFilter.collection)
                if model.homePrefs.collectionTabs == .menu {
                    menu(all)
                } else {
                    tabs(all)
                }
            }
            if model.allBases.isEmpty {
                // Not said while the vault is still being read.
                if !model.isIndexing {
                    EmptyState(
                        systemImage: "square.stack",
                        message: String(localized: "No bases yet."),
                        actionTitle: String(localized: "New Base")
                    ) {
                        model.basePrompt = .newBase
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
        .animation(Theme.motion, value: bases.map(\.id))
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

    // MARK: Collections

    /// All of them under the chosen one's name, for a vault with many; then
    /// what the chosen collection's tab has when held.
    private func menu(_ filters: [HomeFilter]) -> some View {
        Menu {
            Picker("Collections", selection: $filter) {
                ForEach(filters, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if case .collection(let name) = filter { CollectionButtons(name: name) }
        } label: {
            TabMenuLabel(title: filter.title)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .accessibilityLabel("Collections")
        .accessibilityValue(filter.title)
        // At the tabs' place.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeLook.inset)
        .padding(.vertical, 4)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }

    private func tabs(_ filters: [HomeFilter]) -> some View {
        TabStrip(
            items: filters.map { TabItem(id: $0, title: $0.title) }, selection: filter, inset: HomeLook.inset, pick: { filter = $0 }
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

/// Renames or deletes a collection.
private struct CollectionButtons: View {
    @Environment(MobileModel.self) private var model
    let name: String

    var body: some View {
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
            HomeFolderLabel(node: node, width: width)
        }
        .buttonStyle(FolderPressStyle())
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
        .accessibilityLabel(model.displayName(node))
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

extension EnvironmentValues {
    /// Whether a finger rests on a Home folder.
    @Entry var isFolderPressed = false
}

/// A folder opens under the finger, as under the Mac's pointer.
private struct FolderPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isFolderPressed, configuration.isPressed)
    }
}

private struct HomeFolderLabel: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.isFolderPressed) private var isPressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let node: SidebarNode
    let width: CGFloat

    var body: some View {
        let isOpen = model.canOpen(node)
        let count = model.noteCount(of: node)
        let size = FolderMetrics.size
        let scale = width / size.width
        VStack(alignment: .leading, spacing: 6) {
            HomeFolderArt(
                folder: FolderContent(
                    base: node.url, count: !isOpen ? nil : count == 0 && model.isIndexing ? "" : String(count),
                    cards: isOpen ? model.homeLastNotes(node).map { .init(id: $0.id, title: $0.title, cover: model.homeCoverURL($0)) } : []),
                scale: scale, isPressed: isPressed && !reduceMotion
            )
            .padding(.horizontal, -FolderContent.overhang)
            // No gap over the back's tab; as wide as its column.
            .padding(.top, -FolderMetrics.topInset)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: (size.height - FolderMetrics.topInset) * scale, alignment: .topLeading)
            HStack(spacing: 5) {
                BaseIcon(icon: model.baseIcon(node), size: 13)
                Text(model.displayName(node))
                    .nameLines()
                if model.isFavorite(node) {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .font((scale < 0.8 ? Font.footnote : .subheadline).weight(.semibold))
            .foregroundStyle(Color.primary)
            .padding(.leading, 3)
            .frame(width: width, alignment: .leading)
        }
        .contentShape(.rect)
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
