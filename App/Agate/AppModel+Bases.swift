import Foundation
import VaultKit

// Bases and categories: creating, naming, coloring, ordering, favorites
// and each base's settings file.
extension AppModel {
    // MARK: Lookup

    /// The base an item belongs to.
    func base(of item: BaseItem) -> SidebarNode? {
        base(id: (item.id as NSString).deletingLastPathComponent)
    }

    /// A base or a category of the sidebar by its id.
    func node(id: String) -> SidebarNode? {
        sidebar.flatMap(\.allNodes).first { $0.id == id }
    }

    /// The category a base is in, nil when it is in none.
    func category(of base: SidebarNode) -> String? {
        sidebar.first { $0.kind == .category && $0.children.contains { $0.id == base.id } }?.name
    }

    /// The categories, in the sidebar's order.
    var categoryNames: [String] {
        sidebar.filter { $0.kind == .category }.map(\.name)
    }

    /// Every base that can be shown, in sidebar order.
    var openBases: [SidebarNode] {
        sidebar.flatMap(\.allBases).filter(\.isOpen)
    }

    /// The base New Note writes to: the open one, or on Home the base of
    /// the most recent note, or the first base.
    var newNoteBase: SidebarNode? {
        if let base = selectedBase { return base.isOpen ? base : nil }
        if let recent = recentItems.first, let base = base(of: recent), base.isOpen { return base }
        return openBases.first
    }

    // MARK: Favorites

    func isFavorite(_ node: SidebarNode) -> Bool {
        vaultConfig.favorites.contains(node.id)
    }

    func toggleFavorite(_ node: SidebarNode) {
        updateVaultConfig { config in
            if let index = config.favorites.firstIndex(of: node.id) {
                config.favorites.remove(at: index)
            } else {
                config.favorites.append(node.id)
            }
        }
    }

    /// Puts favorites in another order, as the sidebar's list moves them.
    func moveFavorites(from source: IndexSet, to destination: Int) {
        var ids = favoriteBases.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        updateVaultConfig { config in
            let others = config.favorites.filter { !ids.contains($0) }
            config.favorites = ids + others
        }
    }

    /// Favorite bases that still exist, in the order they were added.
    var favoriteBases: [SidebarNode] {
        vaultConfig.favorites.compactMap(base(id:))
    }

    func updateVaultConfig(_ change: (inout VaultConfig) -> Void) {
        guard let store else { return }
        var config = vaultConfig
        change(&config)
        guard config != vaultConfig else { return }
        do {
            // A favorite or a tag's color reads no file back.
            ownWrites[store.vaultConfigURL.path] = Date()
            try VaultSession.saveVaultSettingsNow(config, store: store)
            vaultConfig = config
        } catch {
            show(error)
        }
    }

    // MARK: Creating and naming

    /// Makes a base at the top of the vault, in `category` when one is
    /// given, and shows it.
    func createBase(named name: String, in category: String?) {
        guard let store else { return }
        do {
            let url = try store.createBase(named: name, config: BaseConfig(color: BaseColor.next(after: sidebar).rawValue))
            if let category {
                updateVaultConfig { $0.add(base: url.lastPathComponent, to: category) }
            }
            reloadSidebar()
            selectedBaseID = store.relativePath(of: url)
        } catch {
            show(error)
        }
    }

    func createCategory(named name: String) {
        guard !vaultConfig.hasCategory(name) else {
            errorMessage = String(localized: "There is already a collection named “\(name)”.")
            return
        }
        changeCategories(String(localized: "New Collection")) { _ = $0.addCategory(name) }
    }

    func renameCategory(_ name: String, to newName: String) {
        guard name != newName else { return }
        if newName.lowercased() != name.lowercased(), vaultConfig.hasCategory(newName) {
            errorMessage = String(localized: "There is already a collection named “\(newName)”.")
            return
        }
        changeCategories(String(localized: "Rename Collection")) { $0.renameCategory(name, to: newName) }
    }

    /// Takes a category away; its bases stay, in no category.
    func deleteCategory(_ name: String) {
        changeCategories(String(localized: "Delete Collection"), toast: String(localized: "Deleted the collection “\(name)”")) { $0.removeCategory(name) }
    }

    /// Renames a base's folder.
    func renameFolder(_ node: SidebarNode, to name: String) {
        guard let store, name != node.name else { return }
        // A locked base's name is its folder's, `Name.lockedbase`.
        let isLocked = node.kind == .lockedBase
        let source = node.url
        moveFiles({
            isLocked ? try Locker.renameLockedBase(at: source, to: name, store: store) : try store.renameFolder(source, to: name)
        }) { [weak self] url in
            guard let self else { return }
            let id = store.relativePath(of: url)
            // Seamless: its notes, its page and the windows showing it
            // follow it under its new name, before the sidebar has it, so
            // nothing closes and nothing is read again on screen.
            session?.moveBase(from: node.id, to: id)
            remapPaths(from: node.id, to: id)
            reloadSidebar()
            // The index learns the new paths behind.
            if let base = base(id: id) {
                Task {
                    await self.session?.refresh(base)
                    await self.refreshRecent()
                }
            }
        }
    }

    func setColor(_ color: BaseColor, for base: SidebarNode) {
        updateConfig(of: base) { $0.color = color.rawValue }
    }

    /// Sets the emoji or the symbol shown for a base, or goes back to the
    /// default one.
    func setIcon(_ icon: String?, for base: SidebarNode) {
        updateConfig(of: base) { $0.icon = icon.flatMap { $0.isEmpty ? nil : $0 } }
    }

    /// Moves a base to the Trash once the user confirms it, with Undo.
    func trash(_ node: SidebarNode) {
        guard store != nil, node.kind != .category else { return }
        let name = node.name
        confirm(
            String(localized: "Move “\(name)” to the Trash?"), message: String(localized: "Its notes go with it. You can undo this right after."),
            action: String(localized: "Move to Trash")
        ) { [weak self] in self?.trashNow(node) }
    }

    func trashNow(_ node: SidebarNode) {
        guard let store, node.kind != .category else { return }
        // Set aside in the vault until it closes, so Undo can put it back:
        // the system's Trash can be out of the sandbox's reach. Its open
        // notes are written first, and none meanwhile.
        let url = node.url
        let name = node.name
        moveFiles({ try store.setAside(url) }) { [weak self] trashed in
            guard let self else { return }
            reloadSidebar()
            offerUndo(String(localized: "Moved “\(name)” to Trash"), action: String(localized: "Move to Trash")) { model in
                model.putBack(trashed, at: url)
            }
        }
    }

    // MARK: Settings

    /// Changes a base's `base.json` and puts the new settings in the
    /// sidebar, which carries them to the views.
    func updateConfig(of base: SidebarNode, _ change: (inout BaseConfig) -> Void) {
        // The caller may hold a copy from before the last change.
        let base = self.base(id: base.id) ?? base
        guard base.isOpen else { return }
        guard let store else { return }
        var config: BaseConfig
        if let shown = base.config {
            config = shown
        } else {
            // They could not be read when the sidebar was: read now, never
            // replaced with empty ones.
            do { config = try store.baseConfig(at: base.url) } catch {
                return show(VaultError.unreadableSettings(base.name))
            }
        }
        change(&config)
        guard config != base.config else { return }
        // A locked base's settings are sealed with its key.
        var lock: (key: VaultKey, name: String)?
        if base.kind == .lockedBase {
            guard let key = keyring.key(for: base.lock?.key.id) else { return show(LockError.locked) }
            lock = (key, base.name)
        }
        do {
            ownWrites[base.url.appendingPathComponent(VaultLayout.baseConfigFile).path] = Date()
            // On the write queue, after the values set before it, which
            // are kept as they are on disk (`saveBaseSettingsNow`).
            try VaultSession.saveBaseSettingsNow(config, at: base.url, store: store, lock: lock)
            replaceConfig(config, ofBase: base.id)
        } catch {
            show(error)
        }
    }

    // MARK: Categories

    /// Puts a base in a category, or in none, before `sibling` or at the
    /// end. Only `vault.json` changes: no folder moves.
    func move(_ base: SidebarNode, to category: String?, before sibling: SidebarNode?) {
        guard base.id != sibling?.id else { return }
        let shown = category.map { name in sidebar.first { $0.kind == .category && $0.name == name }?.children ?? [] }
            ?? sidebar.filter { $0.kind != .category }
        var names = shown.map(\.id).filter { $0 != base.id }
        let position = sibling.flatMap { names.firstIndex(of: $0.id) } ?? names.count
        names.insert(base.id, at: position)
        changeCategories(category == self.category(of: base) ? String(localized: "Move Base") : String(localized: "Change Collection")) {
            $0.setBases(names, in: category)
        }
    }

    /// Moves a category before another, or to the end.
    func moveCategory(_ name: String, before other: String?) {
        changeCategories(String(localized: "Move Collection")) { $0.moveCategory(name, before: other) }
    }

    /// Changes the categories or the order of the bases; ⌘Z, or the
    /// toast's Undo when there is one, puts them back.
    func changeCategories(_ action: String, toast: String? = nil, _ change: (inout VaultConfig) -> Void) {
        var config = vaultConfig
        change(&config)
        setCategories(config.categories, baseOrder: config.baseOrder, action: action, toast: toast)
    }

    private func setCategories(_ categories: [VaultCategory], baseOrder: [String], action: String, toast: String? = nil) {
        let before = (categories: vaultConfig.categories, baseOrder: vaultConfig.baseOrder)
        guard store != nil, before.categories != categories || before.baseOrder != baseOrder else { return }
        updateVaultConfig {
            $0.categories = categories
            $0.baseOrder = baseOrder
        }
        reloadSidebar()
        // Undoing registers the redo the same way.
        let undo: @MainActor (AppModel) -> Void = { model in
            model.setCategories(before.categories, baseOrder: before.baseOrder, action: action)
        }
        if let toast {
            offerUndo(toast, action: action, undo)
        } else {
            registerUndo(action, undo)
        }
    }
}

extension SidebarNode {
    /// Every category and base in this subtree, depth first.
    var allNodes: [SidebarNode] {
        [self] + children.flatMap(\.allNodes)
    }
}
