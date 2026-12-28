import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// Home's bases, each as a folder (`HomeFolderArt`, shared with the
// iPhone): its last three notes stand out of it, a note's picture or a
// sheet of paper. Its icon and name under it.

/// Every base, as folders by name, a star on the favorites. The favorites
/// alone and the collections, each in its own order, are picked in the
/// toolbar, where a base has its views.
struct HomeBases: View {
    @Environment(AppModel.self) private var model
    let folderWidth: CGFloat
    @Binding var filter: HomeFilter
    /// The base being dragged to another place.
    @State private var dragged: String?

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
                if let reading = model.session?.reading {
                    Spacer(minLength: 8)
                    ReadingLine(done: reading.done, total: reading.total)
                        .transition(.opacity)
                }
            }
            if model.sidebar.allSatisfy({ $0.allBases.isEmpty }) {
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
                        HomeFolder(base: base, width: folderWidth, filter: filter, order: bases.map(\.id), dragged: $dragged)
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
        // Deleted while the window was elsewhere.
        .onAppear { if !model.homeFilters.contains(filter) { filter = .all } }
        // Its last one is no longer a favorite: its tab goes.
        .onChange(of: hasFavorites) {
            if !hasFavorites, filter == .favorites { filter = .all }
        }
    }
}

extension AppModel {
    /// What Home's bases can be narrowed to.
    var homeFilters: [HomeFilter] {
        [.all] + (favoriteBases.isEmpty ? [] : [.favorites]) + categoryNames.map(HomeFilter.collection)
    }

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

    /// What a base's folder shows: its last notes, or its recent ones until
    /// it is read.
    fileprivate func homeFolder(_ base: SidebarNode, loadsWeb: Bool) -> FolderContent {
        let read = base.isOpen ? session?.content(of: base.id).items ?? [] : []
        let count = noteCount(of: base)
        return FolderContent(
            base: base.url, count: !base.isOpen ? nil : count == 0 && isIndexing ? "" : String(count),
            color: homePrefs.showsBaseColors ? base.config?.color.flatMap(BaseColor.init) : nil,
            notes: read.isEmpty ? recentItems.filter { self.base(of: $0)?.id == base.id } : read
        ) { homeCoverURL($0, loadsWeb: loadsWeb) }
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
    let filter: HomeFilter
    /// The folders as they stand, to put a dragged one among them.
    let order: [String]
    @Binding var dragged: String?
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        Button {
            model.openBase(base.id)
        } label: {
            HomeFolderLabel(base: base)
                // Larger under the larger folders.
                .font((width > 180 ? Font.body : .subheadline).weight(.semibold))
                .frame(width: width, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(isTargeted ? Theme.accentFill : .clear)
                .padding(-5)
        }
        .onDrag {
            dragged = base.id
            return .base(base.id)
        }
        .onDrop(of: [.plainText], delegate: FolderDrop(isTargeted: $isTargeted, accepts: accepts, perform: place))
        .environment(\.isFolderPressed, isHovered)
        .environment(\.folderWidth, width)
        .onHover { isHovered = $0 }
        .zIndex(isHovered ? 1 : 0)
        .help(model.homeCount(of: base))
        .contextMenu { BaseMenu(base: base, anchor: .home) }
        .iconPicker(for: base.id, at: .home)
        // Not while the whole vault is read, this base with it: its files
        // would be read twice.
        .task(id: base.id) {
            guard !model.isIndexing || base.kind != .base else { return }
            await model.session?.refresh(base, ifOlderThan: 600)
        }
    }
}

extension HomeFolder {
    /// All of them stay by name: only the favorites and a collection's are
    /// put in another order.
    private func accepts() -> Bool {
        guard filter != .all, let dragged, dragged != base.id else { return false }
        return order.contains(dragged)
    }

    /// The dragged folder takes this one's place, the others making room.
    private func place() {
        guard let dragged, let from = order.firstIndex(of: dragged), let to = order.firstIndex(of: base.id) else { return }
        self.dragged = nil
        let destination = from < to ? to + 1 : to
        switch filter {
        case .all: break
        case .favorites: model.moveFavorites(from: [from], to: destination)
        case .collection(let name):
            guard let moved = model.base(id: dragged) else { return }
            model.move(moved, to: name, before: destination < order.count ? model.base(id: order[destination]) : nil)
        }
    }
}

/// Its folder, its icon and its name: apart, so neither the pointer over
/// it nor another size reads the base again.
private struct HomeFolderLabel: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeFolderArt(folder: model.homeFolder(base, loadsWeb: loadsWebImages))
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
            .padding(.leading, 3)
        }
    }
}

/// A folder of Home held over another, lit in the accent as a row of the
/// sidebar.
private struct FolderDrop: DropDelegate {
    @Binding var isTargeted: Bool
    let accepts: @MainActor () -> Bool
    let perform: @MainActor () -> Void

    func validateDrop(info: DropInfo) -> Bool {
        accepts() && info.itemProviders(for: [.plainText]).first?.hasItemConformingToTypeIdentifier(NSItemProvider.baseType) == true
    }

    func dropEntered(info: DropInfo) {
        withAnimation(Theme.quick) { isTargeted = true }
    }

    func dropExited(info: DropInfo) {
        withAnimation(Theme.quick) { isTargeted = false }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        perform()
        return true
    }
}
