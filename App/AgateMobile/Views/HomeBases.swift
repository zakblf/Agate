import SwiftUI
import VaultKit

/// Every base on Home, as folders: the favorites first, with a star, then
/// the others in their order. The collections, above, each narrow them to
/// their own.
struct HomeBases: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let columns: Int
    let width: CGFloat
    /// The collection picked, by name; nil for every base.
    @State private var collection: String?
    @State private var dragged: BaseDrag?

    var body: some View {
        let bases = bases
        let names = model.categoryNames
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Bases")
                    .font(HomeLook.title)
                    .accessibilityAddTraits(.isHeader)
                Text("\(bases.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, HomeLook.inset)
            if !names.isEmpty {
                filters(names)
                    .padding(.top, 13)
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

    private var bases: [SidebarNode] {
        guard let collection else {
            return model.favoriteBases + model.allBases.filter { !model.isFavorite($0) }
        }
        let own = model.sidebar.first { $0.kind == .category && $0.name == collection }?.children ?? []
        let ids = Set(own.map(\.id))
        return model.favoriteBases.filter { ids.contains($0.id) } + own.filter { !model.isFavorite($0) }
    }

    // MARK: Collections

    private func filters(_ names: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterPill(title: String(localized: "All"), isOn: collection == nil) { pick(nil) }
                ForEach(names, id: \.self) { name in
                    FilterPill(title: name, isOn: collection == name) { pick(name) }
                        .modifier(CollectionDrag(name: name, dragged: $dragged))
                        .contextMenu {
                            Button("Rename Collection…", systemImage: "pencil") { model.basePrompt = .renameCollection(name) }
                            Divider()
                            Button("Delete Collection", systemImage: "minus.circle", role: .destructive) {
                                Task { await model.deleteCategory(name) }
                            }
                        }
                }
            }
            .padding(.horizontal, HomeLook.inset)
        }
        .scrollClipDisabled()
    }

    private func pick(_ name: String?) {
        withAnimation(Theme.motion) { collection = name }
    }

    // MARK: Folders

    private func grid(_ bases: [SidebarNode]) -> some View {
        // Two at the largest text sizes, where a name needs the room.
        let count = typeSize.isAccessibilitySize ? 2 : columns
        let gap: CGFloat = count > 2 ? 10 : 14
        let folder = max((width - gap * CGFloat(count - 1)) / CGFloat(count), 1)
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(folder), spacing: gap, alignment: .top), count: count),
            alignment: .leading, spacing: 20
        ) {
            ForEach(bases) { node in
                HomeFolder(node: node, width: folder, order: bases, dragged: $dragged)
            }
        }
        .animation(Theme.motion, value: count)
    }
}

/// A choice that narrows a list: gray, in the accent once picked.
private struct FilterPill: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? Theme.onAccent : Theme.secondaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(isOn ? Theme.accent : Theme.fill, in: .capsule)
                // 44 points under the finger.
                .padding(.vertical, 5)
                .contentShape(.rect)
                .padding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .contentShape([.contextMenuPreview, .dragPreview], .capsule)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
        let notes = isOpen ? model.homeLastNotes(node) : []
        let size = FolderMetrics.size
        let scale = width / size.width
        VStack(alignment: .leading, spacing: 6) {
            FavoriteFolderArt(count: isOpen ? String(model.noteCount(of: node)) : nil, isOpen: isPressed && !reduceMotion, cardIDs: notes.map(\.id)) { index in
                HomeFolderCard(item: notes[index])
            }
            .animation(reduceMotion ? nil : FolderMetrics.spring, value: isPressed)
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

/// A note standing in a folder: its picture filling the card, or its
/// title on its shape.
private struct HomeFolderCard: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem

    var body: some View {
        let size = FolderMetrics.card
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card hides the ones
            // behind it.
            Theme.page
            Theme.card
            if let url = model.homeCoverURL(item) {
                CoverImage(url: url, maxPixel: 300)
            } else {
                FavoriteShape(title: item.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.border, lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
    }
}
