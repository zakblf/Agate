import AppKit
import SwiftUI
import VaultKit

// Home's bases, each as a folder (FavoriteFolderArt, shared with the
// iPhone): its last three notes stand out of it, a note's picture or its
// title on one of fifteen shapes. Its icon and name under it.

/// Every base, as folders by name, a star on the favorites. The favorites
/// alone and the collections, each in its own order, are picked beside the
/// title: on a bar, or in a menu, as Options says.
struct HomeBases: View {
    @Environment(AppModel.self) private var model
    let folderWidth: CGFloat
    @Binding var filter: HomeFilter

    var body: some View {
        let bases = model.homeBases(filter)
        let names = model.categoryNames
        let hasFavorites = !model.favoriteBases.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("Bases")
                        .font(Theme.title)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(bases.count)")
                        .font(Theme.body.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                        .contentTransition(.numericText())
                }
                .fixedSize()
                if hasFavorites || !names.isEmpty {
                    let tabs = tabs(names, hasFavorites: hasFavorites)
                    Group {
                        if model.homePrefs.collectionTabs == .menu {
                            menu(tabs)
                        } else {
                            CollectionBar(tabs: tabs, filter: $filter)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(minHeight: CollectionBar.height)
            if model.homeBases(.all).isEmpty {
                // Not said while the vault is still being read.
                if !model.isIndexing {
                    EmptyState(
                        systemImage: "square.stack", message: String(localized: "No bases yet."),
                        actionTitle: String(localized: "New Base")
                    ) {
                        model.sheet = .name(.newBase(in: nil))
                    }
                    .padding(.top, 60)
                }
            } else if bases.isEmpty {
                EmptyState(systemImage: "square.stack", message: String(localized: "No bases in this collection."))
                    .padding(.top, 60)
            } else {
                FlowLayout(spacing: 24, lineSpacing: 26) {
                    ForEach(bases) { base in
                        HomeFolder(base: base, width: folderWidth)
                            .transition(.opacity)
                    }
                }
                .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    private func tabs(_ names: [String], hasFavorites: Bool) -> [HomeFilter] {
        [.all] + (hasFavorites ? [.favorites] : []) + names.map(HomeFilter.collection)
    }

    /// All of them under the chosen one's name, then what the chosen
    /// collection's tab has on a right click.
    private func menu(_ tabs: [HomeFilter]) -> some View {
        CapsuleMenu(title: filter.title) {
            Picker("Collections", selection: $filter.animation(Theme.motion)) {
                ForEach(tabs, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if case .collection(let name) = filter { CategoryMenu(name: name) }
        }
        .accessibilityLabel("Collections")
        .accessibilityValue(filter.title)
    }
}

/// The collections on the same bar of glass as a base's views: the chosen
/// one on a lighter capsule that slides to the next. Those that don't fit
/// leave from the end, but the chosen one, for a menu after the others.
private struct CollectionBar: View {
    @Environment(AppModel.self) private var model
    let tabs: [HomeFilter]
    @Binding var filter: HomeFilter
    /// The width there is, once laid out.
    @State private var room: CGFloat?
    @Namespace private var namespace

    private static let inset = TabsToolbarView.inset
    private static let gap = ViewsToolbarView.gap
    static let height = TabsToolbarView.tabHeight + inset * 2

    var body: some View {
        // Takes the row's room, whatever the bar takes of it.
        Color.clear
            .frame(height: Self.height)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { room = $0 }
            .overlay(alignment: .trailing) {
                if let room { bar(shown(in: room)) }
            }
    }

    private func bar(_ shown: [HomeFilter]) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(shown, id: \.self) { tab in
                CollectionTab(tab: tab, width: Self.width(of: tab), isOn: tab == filter, namespace: namespace) { pick(tab) }
                    .transition(.opacity)
            }
            let others = tabs.filter { !shown.contains($0) }
            if !others.isEmpty { more(others) }
        }
        .padding(Self.inset)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Collections")
    }

    private func more(_ others: [HomeFilter]) -> some View {
        Menu {
            ForEach(others, id: \.self) { tab in
                Button(tab.title, systemImage: tab == .favorites ? "star" : "rectangle.stack") { pick(tab) }
                    .badge(model.homeBases(tab).count)
            }
            Divider()
            Button("New Collection…", systemImage: "plus") { model.sheet = .name(.newCategory) }
        } label: {
            Image(systemName: "ellipsis")
                .font(Theme.bodySemibold)
                .foregroundStyle(Theme.secondaryText)
                .frame(width: ViewsToolbarView.iconWidth, height: TabsToolbarView.tabHeight)
                .contentShape(.capsule)
                .hoverHighlight()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("More Collections")
    }

    private func pick(_ tab: HomeFilter) {
        withAnimation(Theme.motion) { filter = tab }
    }

    /// The tabs that fit, in order.
    private func shown(in room: CGFloat) -> [HomeFilter] {
        func width(_ tabs: [HomeFilter]) -> CGFloat {
            tabs.map(Self.width(of:)).reduce(0, +) + CGFloat(max(tabs.count - 1, 0)) * Self.gap + Self.inset * 2
        }
        guard width(tabs) > room else { return tabs }
        let left = room - Self.gap - ViewsToolbarView.iconWidth
        var shown = tabs
        while width(shown) > left, let last = shown.lastIndex(where: { $0 != filter }) { shown.remove(at: last) }
        return shown
    }

    /// Its name's, cut short as a view's when it is long.
    private static func width(of tab: HomeFilter) -> CGFloat {
        let name = CellDrawing.width(of: tab.title, font: CellDrawing.bodySemibold)
        return min(name.rounded(.up) + 1, ViewsToolbarView.longestName) + 24
    }
}

/// A right click gives a collection's menu, as its title in the sidebar.
private struct CollectionTab: View {
    let tab: HomeFilter
    let width: CGFloat
    let isOn: Bool
    let namespace: Namespace.ID
    let pick: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: pick) {
            Text(tab.title)
                .font(Theme.bodySemibold)
                .lineLimit(1)
                .foregroundStyle(isOn || isHovered ? Color.primary : Theme.secondaryText)
                .padding(.horizontal, 12)
                .frame(width: width, height: TabsToolbarView.tabHeight)
                .background {
                    if isOn {
                        ChosenPill().matchedGeometryEffect(id: "chosen", in: namespace)
                    } else if isHovered {
                        Capsule().fill(Theme.hover)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if case .collection(let name) = tab { CategoryMenu(name: name) }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension AppModel {
    /// All of them by name; the favorites and a collection's in the order
    /// they are given.
    func homeBases(_ filter: HomeFilter) -> [SidebarNode] {
        switch filter {
        case .all:
            sidebar.flatMap(\.allBases).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .favorites: favoriteBases
        case .collection(let name): sidebar.first { $0.kind == .category && $0.name == name }?.children ?? []
        }
    }

    /// A base's last three notes, the last changed first; its recent ones
    /// until the base is read.
    func homeLastNotes(_ base: SidebarNode) -> [BaseItem] {
        let read = session?.content(of: base.id).items ?? []
        let items = read.isEmpty ? recentItems.filter { self.base(of: $0)?.id == base.id } : read
        return Array(items.sorted { $0.modified > $1.modified }.prefix(3))
    }

    /// "12 notes", or "Locked".
    func homeCount(of base: SidebarNode) -> String {
        guard base.isOpen else { return String(localized: "Locked") }
        let count = noteCount(of: base)
        return count == 1 ? String(localized: "1 note") : String(localized: "\(count) notes")
    }
}

/// A base as a folder, opening under the pointer; a click opens the base,
/// a right click gives its menu.
private struct HomeFolder: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let width: CGFloat
    @State private var isHovered = false

    var body: some View {
        let notes = base.isOpen ? model.homeLastNotes(base) : []
        let scale = width / FolderMetrics.size.width
        Button {
            model.openBase(base.id)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                FavoriteFolderArt(
                    count: base.isOpen ? String(model.noteCount(of: base)) : nil, isOpen: isHovered,
                    cardIDs: notes.map(\.id)
                ) { index in
                    FolderNote(item: notes[index], size: FolderMetrics.card, radius: 8)
                }
                // No gap over the back's tab.
                .padding(.top, -FolderMetrics.topInset)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(
                    width: width, height: (FolderMetrics.size.height - FolderMetrics.topInset) * scale, alignment: .topLeading)
                HStack(spacing: 5) {
                    BaseIcon(base: base, size: 14)
                    Text(base.name)
                        .lineLimit(1)
                    if model.isFavorite(base) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.secondaryText)
                            .accessibilityLabel("Favorite")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.leading, 3)
                .frame(width: width, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(FolderMetrics.spring) { isHovered = hovering }
        }
        .zIndex(isHovered ? 1 : 0)
        .help(model.homeCount(of: base))
        .contextMenu { BaseMenu(base: base, anchor: .home) }
        .iconPicker(for: base.id, at: .home)
        .task(id: base.id) { await model.session?.refresh(base, ifOlderThan: 600) }
    }
}

/// A note in a fan: its picture filling the card, or its title on its
/// shape.
private struct FolderNote: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let size: CGSize
    let radius: CGFloat

    var body: some View {
        let url = model.homeCoverURL(item, loadsWeb: loadsWebImages)
        ZStack(alignment: .topLeading) {
            // The page under the card's gray, so a card in the fan hides
            // the ones behind it.
            Theme.page
            Theme.card
            if url != nil {
                HomeCover(url: url, maxPixel: 300) { image in
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size.width, height: size.height, alignment: item.kind == .pdf ? .top : .center)
                    } else {
                        FavoriteShape(title: item.title)
                    }
                }
            } else {
                FavoriteShape(title: item.title)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.5)
        }
    }
}
