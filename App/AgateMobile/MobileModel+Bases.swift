import Foundation
import SwiftUI
import VaultKit

/// What the menus of the bases and the bar's + ask over the app. A base by
/// its id, a collection by its name.
enum BasePrompt: Hashable {
    case newBase
    /// With a base to put in it.
    case newCollection(with: String? = nil)
    case rename(String)
    case renameCollection(String)
    case icon(String)
    case trash(String)
    case renameView(String, base: String)
    case deleteView(String, base: String)

    var asksName: Bool {
        switch self {
        case .newBase, .newCollection, .rename, .renameCollection, .renameView: true
        case .icon, .trash, .deleteView: false
        }
    }

    var asksToTrash: Bool {
        if case .trash = self { true } else { false }
    }

    var asksToDeleteView: Bool {
        if case .deleteView = self { true } else { false }
    }
}

// What a base is called and shown with, and adding views to it, as the
// Mac's base menu and Options panel do.
extension MobileModel {
    /// Renames a base's folder; a locked base's name is its folder's too.
    /// Favorites and its category follow, and so do screens showing it.
    func renameBase(_ node: SidebarNode, to name: String) async {
        guard let store else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != displayName(node) else { return }
        let url = node.url
        do {
            let isLocked = node.kind == .lockedBase
            let renamed = try await moveFiles({
                try isLocked ? Locker.renameLockedBase(at: url, to: name, store: store) : store.renameFolder(url, to: name)
            }) { renamed in
                // Its notes in memory and those open follow it, so an edit
                // is written where the note now is.
                self.session?.moveBase(from: node.id, to: store.relativePath(of: renamed))
                self.pathMoved(from: node.id, to: store.relativePath(of: renamed))
            }
            let newID = store.relativePath(of: renamed)
            if newID != node.id {
                renamedBases[node.id] = newID
                if let view = selectedViewIDs[node.id] { selectedViewIDs[newID] = view }
            }
            await reloadSidebar()
            if let moved = self.node(id: newID) { await loadItems(moved) }
            await session?.refreshRecent()
        } catch {
            show(error)
        }
    }

    /// The emoji or the symbol shown for a base; nil goes back to the
    /// default one.
    func setIcon(_ icon: String?, for node: SidebarNode) async {
        await updateConfig(of: node) { $0.icon = icon.flatMap { $0.isEmpty ? nil : $0 } }
    }

    /// Adds a view of a layout after the others and shows it.
    func addView(_ type: ViewType, named name: String = "", to node: SidebarNode) async {
        guard let config = config(of: node) else { return }
        let id = config.freeViewID(for: type)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let added = config.withLayoutDefaults(ViewConfig(id: id, name: name.isEmpty ? type.defaultName : name, type: type))
        await updateConfig(of: node) { config in
            // An older base lists no views and shows the default list.
            if config.views.isEmpty { config.views = [.defaultList] }
            config.views.append(added)
        }
        selectView(id, in: node)
    }
}
