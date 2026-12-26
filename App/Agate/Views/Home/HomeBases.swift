import AppKit
import SwiftUI
import VaultKit

// Home's bases, each as a folder (FavoriteFolderArt, shared with the
// iPhone): its last three notes stand out of it, a note's picture or its
// title on one of fifteen shapes. Its icon and name under it.

/// Every base, as folders by name, a star on the favorites. The favorites
/// alone and the collections are tabs above, each in its own order, or a
/// menu, as Options says and when the tabs are wider than the page.
struct HomeBases: View {
    @Environment(AppModel.self) private var model
    let folderWidth: CGFloat
    @Binding var filter: HomeFilter

    var body: some View {
        let bases = model.homeBases(filter)
        let names = model.categoryNames
        let hasFavorites = !model.favoriteBases.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("Bases")
                    .font(Theme.title)
                    .accessibilityAddTraits(.isHeader)
                Text("\(bases.count)")
                    .font(Theme.body.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
                    .contentTransition(.numericText())
            }
            if hasFavorites || !names.isEmpty {
                let tabs = tabs(names, hasFavorites: hasFavorites)
                Group {
                    if model.homePrefs.collectionTabs == .menu {
                        menu(tabs)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            CapsulePicker(tabs, selection: $filter, menu: menu(of:)) { $0.title }
                            menu(tabs)
                        }
                    }
                }
                .padding(.top, 10)
            }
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
                .padding(.top, 20)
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
            menu(of: filter)
        }
        .accessibilityLabel("Collections")
        .accessibilityValue(filter.title)
    }

    /// A collection's tab has its menu, as its title in the sidebar.
    private func menu(of filter: HomeFilter) -> CategoryMenu? {
        if case .collection(let name) = filter { CategoryMenu(name: name) } else { nil }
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
