import Foundation
import SwiftUI
import VaultKit

// What the screens read: bases by id, the notes of a base as the open view
// shows them, names and colors, and favorites.
extension MobileModel {
    var allBases: [SidebarNode] { sidebar.flatMap(\.allBases) }

    func node(id: String) -> SidebarNode? {
        // `basesByID` is not observed; reading the sidebar makes views
        // that look a base up follow its changes.
        _ = sidebar
        var id = id
        // A screen opened on a base keeps finding it after a rename, once
        // the list has the new name.
        var seen: Set<String> = []
        while true {
            if let node = basesByID[id] { return node }
            guard let renamed = renamedBases[id], seen.insert(id).inserted else { return nil }
            id = renamed
        }
    }

    /// A base's note count: counted in memory once its notes are there,
    /// else as the sidebar read it.
    func noteCount(of node: SidebarNode) -> Int {
        guard let content = content(of: node) else { return node.itemCount }
        return content.isLoaded ? content.items.count : node.itemCount
    }

    /// True until the whole vault has been checked against the disk once.
    var isIndexing: Bool { session?.isIndexing ?? false }

    func content(of node: SidebarNode) -> BaseContent? {
        session?.content(of: node.id)
    }

    func loadedItems(of node: SidebarNode) -> [BaseItem] {
        content(of: node)?.items ?? []
    }

    /// The name shown for a base: a locked base's is its folder's, shown
    /// while it is closed too.
    func displayName(_ node: SidebarNode) -> String {
        node.name
    }

    func config(of node: SidebarNode) -> BaseConfig? {
        switch node.kind {
        case .lockedBase: unlockedBases[node.id]?.config
        case .base: node.config
        case .category: nil
        }
    }

    /// Whether the base's content can be shown now.
    func canOpen(_ node: SidebarNode) -> Bool {
        node.kind != .lockedBase || unlockedBases[node.id] != nil
    }

    /// The config of the base holding the item at `path`.
    func config(forItemAt path: String) -> BaseConfig? {
        let baseID = (path as NSString).deletingLastPathComponent
        return node(id: baseID).flatMap { config(of: $0) }
    }

    /// Whether the file at `path` is at the vault's root, put there outside
    /// Agate, which makes every note in a base.
    func isInNoBase(_ path: String) -> Bool {
        (path as NSString).deletingLastPathComponent.isEmpty
    }

    /// The item at `path` as its base lists it.
    func item(atPath path: String) -> BaseItem? {
        session?.content(of: (path as NSString).deletingLastPathComponent).items.first { $0.id == path }
    }

    func baseName(ofItemAt path: String) -> String {
        if isInNoBase(path) { return String(localized: "No Base") }
        let baseID = (path as NSString).deletingLastPathComponent
        if let node = node(id: baseID) { return displayName(node) }
        return (baseID as NSString).lastPathComponent
    }

    func currentView(of node: SidebarNode) -> ViewConfig {
        let views = config(of: node)?.views ?? [.defaultList]
        return views.first { $0.id == selectedViewIDs[node.id] } ?? views.first ?? .defaultList
    }

    func selectView(_ id: String, in node: SidebarNode) {
        selectedViewIDs[node.id] = id
    }

    /// Computed once per change of the notes, the view or the base's
    /// settings.
    func visibleItems(of node: SidebarNode, view: ViewConfig) -> [BaseItem] {
        content(of: node)?.visibleItems(view, config: config(of: node)) ?? []
    }

    /// The notes `view` shows, split by the value of `field`, worked out
    /// once per change of the notes or the base, as on the Mac.
    func groups(of node: SidebarNode, view: ViewConfig, by field: String, includeEmptyOptions: Bool = true) -> [ItemGroup] {
        content(of: node)?.groups(view, by: field, config: config(of: node), includeEmptyOptions: includeEmptyOptions) ?? []
    }

    /// Every base by its name, whatever its collection.
    var basesByName: [SidebarNode] {
        allBases.sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    // MARK: Favorites and colors

    func isFavorite(_ node: SidebarNode) -> Bool {
        vaultConfig.favorites.contains(node.id)
    }

    var favoriteBases: [SidebarNode] {
        let bases = allBases
        return vaultConfig.favorites.compactMap { id in bases.first { $0.id == id } }
    }

    func toggleFavorite(_ node: SidebarNode) async {
        await updateVaultConfig { config in
            if let position = config.favorites.firstIndex(of: node.id) {
                config.favorites.remove(at: position)
            } else {
                config.favorites.append(node.id)
            }
        }
    }

    /// Puts a dragged favorite before another, or last.
    func placeFavorite(_ id: String, before other: String?) async {
        await updateVaultConfig { config in
            config.favorites.removeAll { $0 == id }
            let index = other.flatMap { config.favorites.firstIndex(of: $0) } ?? config.favorites.endIndex
            config.favorites.insert(id, at: index)
        }
    }

    /// Changes `vault.json` as it is on disk, on the write queue in the
    /// order changed, and keeps what was written: two quick changes keep
    /// each other.
    func updateVaultConfig(_ change: @escaping @Sendable (inout VaultConfig) -> Void) async {
        guard let store else { return }
        var config = vaultConfig
        change(&config)
        guard config != vaultConfig else { return }
        do {
            vaultConfig = try await VaultSession.updateVaultSettings(store: store, change)
            rememberVaultIcon()
        } catch {
            show(error)
        }
    }

    /// The categories, in the list's order.
    var categoryNames: [String] {
        sidebar.filter { $0.kind == .category }.map(\.name)
    }

    /// The category a base is in, nil when it is in none.
    func category(of node: SidebarNode) -> String? {
        sidebar.first { $0.kind == .category && $0.children.contains { $0.id == node.id } }?.name
    }

    func tagColor(_ tag: String) -> Color {
        if let name = vaultConfig.tagColors[tag], let color = BaseColor(rawValue: name) {
            return color.color
        }
        return BaseColor.stable(for: tag).color
    }

    /// A base's icon, which a locked base shows while closed.
    func baseIcon(_ node: SidebarNode) -> String? {
        config(of: node)?.icon ?? node.lock?.icon
    }
}
