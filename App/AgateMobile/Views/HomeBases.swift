import SwiftUI
import VaultKit

/// Says how many bases there are, or how many the collection picked has.
struct HomeBasesTitle: View {
    @Environment(MobileModel.self) private var model
    let collection: String?

    var body: some View {
        let count = model.homeBases(in: collection).count
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Bases")
                .accessibilityAddTraits(.isHeader)
            Text("\(count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .contentTransition(.numericText())
                .animation(Theme.motion, value: count)
        }
        .padding(.horizontal, HomeLook.inset)
    }
}

private extension MobileModel {
    /// The bases of a collection, or all of them: the favorites first.
    func homeBases(in collection: String?) -> [SidebarNode] {
        guard let collection else { return favoriteBases + allBases.filter { !isFavorite($0) } }
        let own = sidebar.first { $0.kind == .category && $0.name == collection }?.children ?? []
        let ids = Set(own.map(\.id))
        return favoriteBases.filter { ids.contains($0.id) } + own.filter { !isFavorite($0) }
    }
}

/// Every base on Home, as folders: the favorites first, with a star, then
/// the others in their order. The collections are tabs above, each with its
/// own.
struct HomeBases: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let columns: Int
    let width: CGFloat
    /// Not when its title is the page's.
    let showsTitle: Bool
    @Binding var collection: String?
    @State private var dragged: BaseDrag?

    var body: some View {
        let bases = model.homeBases(in: collection)
        let names = model.categoryNames
        VStack(alignment: .leading, spacing: 0) {
            if showsTitle {
                HomeBasesTitle(collection: collection)
                    .font(HomeLook.title)
                    .padding(.bottom, 8)
            }
            if !names.isEmpty {
                filters(names)
            }
            if model.allBases.isEmpty {
                EmptyState(
                    systemImage: "square.stack",
                    message: String(localized: "No bases yet."),
                    actionTitle: String(localized: "New Base")
                ) {
                    model.basePrompt = .newBase
                }
                .padding(.top, 60)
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
            guard let picked = collection, !new.contains(picked) else { return }
            // Under its new name, if it only changed that.
            collection = old.count == new.count ? new.first { !old.contains($0) } : nil
        }
    }

    // MARK: Collections

    private func filters(_ names: [String]) -> some View {
        let all = TabItem<String?>(id: nil, title: String(localized: "All"))
        return TabStrip(
            items: [all] + names.map { TabItem<String?>(id: $0, title: $0) },
            selection: collection, inset: HomeLook.inset, pick: { collection = $0 }
        ) { name, tab in
            if let name {
                tab
                    .contentShape([.contextMenuPreview, .dragPreview], .capsule)
                    .modifier(CollectionDrag(name: name, dragged: $dragged))
                    .contextMenu {
                        Button("Rename Collection…", systemImage: "pencil") { model.basePrompt = .renameCollection(name) }
                        Divider()
                        Button("Delete Collection", systemImage: "minus.circle", role: .destructive) {
                            Task { await model.deleteCategory(name) }
                        }
                    }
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
        // All of them drawn as Home opens: a lazy grid would draw each as it
        // scrolls in, and the scroll would wait for it.
        return RowsLayout(columns: count, spacing: gap, rowSpacing: 20) {
            ForEach(bases) { node in
                HomeFolder(node: node, width: folder, order: bases, dragged: $dragged)
            }
        }
        .animation(Theme.motion, value: count)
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
    /// The folders as they stand, to put a dragged one among them.
    let order: [SidebarNode]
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

    /// The folders this one moves among: the favorites, or those of its
    /// collection. Elsewhere, the move would change more than the order.
    private var group: [String] {
        let isFavorite = model.isFavorite(node), collection = model.category(of: node)
        return order.filter {
            model.isFavorite($0) == isFavorite && (isFavorite || model.category(of: $0) == collection)
        }.map(\.id)
    }

    private func accepts() -> Bool {
        guard case .base(let id) = dragged, id != node.id else { return false }
        return group.contains(id)
    }

    private func place(_ id: String) {
        let before = group.landing(id, on: node.id)
        let isFavorite = model.isFavorite(node), collection = model.category(of: node)
        Task {
            if isFavorite {
                await model.placeFavorite(id, before: before)
            } else {
                await model.placeBase(id, before: before.flatMap(model.node(id:)), in: collection)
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
        let size = FolderMetrics.size
        let scale = width / size.width
        VStack(alignment: .leading, spacing: 6) {
            HomeFolderArt(
                count: isOpen ? String(model.noteCount(of: node)) : nil, isOpen: isPressed && !reduceMotion,
                cards: isOpen ? model.homeLastNotes(node).map { .init(id: $0.id, title: $0.title, cover: model.homeCoverURL($0)) } : []
            )
            .equatable()
            .animation(reduceMotion ? nil : FolderMetrics.spring, value: isPressed)
            // Its front, turned in 3D, is a little wider than the folder.
            .padding(.horizontal, 8)
            .flattened()
            .padding(.horizontal, -8)
            // No gap over the back's tab; as wide as its column.
            .padding(.top, -FolderMetrics.topInset)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: (size.height - FolderMetrics.topInset) * scale, alignment: .topLeading)
            HStack(spacing: 5) {
                // Grayed while a locked base can't be read.
                BaseIcon(color: isOpen ? model.baseColor(node) : Theme.secondaryText, icon: model.baseIcon(node), size: 13)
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

/// The folder and its cards, drawn again only when what they show changes:
/// every note read or saved asks each folder for its last ones.
private struct HomeFolderArt: View, Equatable {
    let count: String?
    let isOpen: Bool
    let cards: [HomeFolderCard.Note]

    var body: some View {
        FavoriteFolderArt(count: count, isOpen: isOpen, cardIDs: cards.map(\.id)) { index in
            HomeFolderCard(note: cards[index])
        }
    }
}

/// A note standing in a folder: its picture filling the card, or its
/// title on its shape.
private struct HomeFolderCard: View {
    struct Note: Equatable {
        let id: String
        let title: String
        let cover: URL?
    }

    let note: Note

    var body: some View {
        let size = FolderMetrics.card
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card hides the ones
            // behind it.
            Theme.page
            Theme.card
            if let url = note.cover {
                CoverImage(url: url, maxPixel: 300)
            } else {
                FavoriteShape(title: note.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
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
