import Foundation

/// A category of the sidebar: a name and its bases' folder names, in
/// order. Every base stays at the top of the vault; a category only groups
/// bases in `vault.json`, so moving one to another category moves no file.
public struct VaultCategory: Sendable, Hashable, Codable {
    public var name: String
    public var bases: [String]

    public init(name: String, bases: [String] = []) {
        self.name = name
        self.bases = bases
    }
}

extension SidebarNode {
    /// The id of a category's node: a base's id is its folder's name,
    /// which cannot start with a slash.
    public static func categoryID(_ name: String) -> String {
        "/" + name
    }
}

// Placing bases in categories. Bases are named by their folder; a name
// that matches no folder is ignored and kept, so a base put back from the
// Trash returns to its place.
extension VaultConfig {
    /// The category a base is in, if any.
    public func category(ofBase name: String) -> String? {
        categories.first { $0.bases.contains(name) }?.name
    }

    /// Makes `names` the bases of `category`, in that order, or the order
    /// of the bases in no category when it is nil. They leave any other
    /// category; a category not there yet is added at the end.
    public mutating func setBases(_ names: [String], in category: String?) {
        let moved = Set(names)
        for index in categories.indices {
            categories[index].bases.removeAll { moved.contains($0) }
        }
        baseOrder.removeAll { moved.contains($0) }
        guard let category else {
            baseOrder = names + baseOrder
            return
        }
        if let index = categories.firstIndex(where: { $0.name == category }) {
            categories[index].bases = names
        } else {
            categories.append(VaultCategory(name: category, bases: names))
        }
    }

    /// Adds a base at the end of a category, or takes it out of every
    /// category when `category` is nil.
    public mutating func add(base name: String, to category: String?) {
        for index in categories.indices {
            categories[index].bases.removeAll { $0 == name }
        }
        guard let category else { return }
        baseOrder.removeAll { $0 == name }
        if let index = categories.firstIndex(where: { $0.name == category }) {
            categories[index].bases.append(name)
        } else {
            categories.append(VaultCategory(name: category, bases: [name]))
        }
    }

    /// Adds an empty category at the end; false if one has that name.
    @discardableResult
    public mutating func addCategory(_ name: String) -> Bool {
        guard !hasCategory(name) else { return false }
        categories.append(VaultCategory(name: name))
        return true
    }

    /// Whether a category has this name, whatever its case.
    public func hasCategory(_ name: String) -> Bool {
        categories.contains { $0.name.lowercased() == name.lowercased() }
    }

    public mutating func renameCategory(_ name: String, to newName: String) {
        guard let index = categories.firstIndex(where: { $0.name == name }) else { return }
        categories[index].name = newName
    }

    /// Takes a category away; its bases stay, in no category, after the
    /// others.
    public mutating func removeCategory(_ name: String) {
        guard let index = categories.firstIndex(where: { $0.name == name }) else { return }
        let bases = categories.remove(at: index).bases
        if !baseOrder.isEmpty { baseOrder += bases.filter { !baseOrder.contains($0) } }
    }

    /// Moves a category before another, or to the end.
    public mutating func moveCategory(_ name: String, before other: String?) {
        guard name != other, let index = categories.firstIndex(where: { $0.name == name }) else { return }
        let category = categories.remove(at: index)
        let position = other.flatMap { other in categories.firstIndex { $0.name == other } } ?? categories.count
        categories.insert(category, at: position)
    }

    /// Follows a base whose folder was renamed, in Favorites, its category
    /// and the order.
    public mutating func renameBase(_ name: String, to newName: String) {
        guard name != newName else { return }
        favorites = favorites.map { $0 == name ? newName : $0 }
        baseOrder = baseOrder.map { $0 == name ? newName : $0 }
        for index in categories.indices {
            categories[index].bases = categories[index].bases.map { $0 == name ? newName : $0 }
        }
    }
}

// Older vaults kept bases in group folders, nested at will. They are
// brought to the top of the vault, each base in the category named after
// its top folder.
extension VaultStore {
    /// A base and where it goes.
    private struct Move {
        var from: URL
        /// `from` relative to the vault, taken while it still exists.
        var path: String
        var to: URL
        var category: String
    }

    /// Brings every base inside a folder to the top of the vault, its top
    /// folder becoming its category, and deletes the folders left empty.
    /// Categories are written before any folder moves, so a run cut short
    /// ends at the next opening. Returns each moved base's old path and new
    /// one, for what the app remembers by path.
    @discardableResult
    public func bringBasesToTop() throws -> [(from: String, to: String)] {
        var config = try vaultConfig()
        let entries = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        // A linked folder may lead out of the vault: nothing in it is moved.
        let folders = entries.filter { FileIO.isDirectory($0) && !FileIO.isSymbolicLink($0) && !holdsBase($0) }
        let folderNames = ordered(folders.map(\.lastPathComponent), by: config.folderOrder[""] ?? [])
        // Folders that hold bases, or nothing at all, become categories;
        // other folders of notes are left as they are.
        var groups: [(name: String, bases: [URL])] = []
        for name in folderNames {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            let bases = try basesBelow(folder, order: config.folderOrder)
            if !bases.isEmpty || isEmptyFolder(folder) { groups.append((name, bases)) }
        }
        guard !groups.isEmpty || config.version < 2 else { return [] }

        var taken = Set(try FileManager.default.contentsOfDirectory(atPath: root.path).map { $0.lowercased() })
        var moves: [Move] = []
        for group in groups {
            config.addCategory(group.name)
            let category = config.categories.first { $0.name.lowercased() == group.name.lowercased() }?.name ?? group.name
            for base in group.bases {
                let name = Self.freeName(base.lastPathComponent, taken: &taken)
                moves.append(Move(
                    from: base, path: relativePath(of: base), to: root.appendingPathComponent(name, isDirectory: true),
                    category: category))
                config.add(base: name, to: category)
            }
        }
        if config.version < 2 {
            let rootBases = Set(entries.filter(holdsBase).map(\.lastPathComponent))
            config.baseOrder = (config.folderOrder[""] ?? []).filter(rootBases.contains)
        }
        let newPaths = Dictionary(moves.map { ($0.path, $0.to.lastPathComponent) }, uniquingKeysWith: { first, _ in first })
        config.favorites = config.favorites.map { newPaths[$0] ?? $0 }
        config.folderOrder = [:]
        config.version = 2
        try saveVaultConfig(config)

        for move in moves where FileIO.exists(move.from) && !FileIO.exists(move.to) {
            try FileIO.move(move.from, to: move.to)
        }
        for group in groups {
            removeIfEmpty(root.appendingPathComponent(group.name, isDirectory: true))
        }
        // A base that took "Reads 2" because its folder "Reads" was in the
        // way gets its name back once that folder is gone.
        var changed = false
        for index in moves.indices {
            let wanted = root.appendingPathComponent(moves[index].from.lastPathComponent, isDirectory: true)
            guard moves[index].to != wanted, !FileIO.exists(wanted), FileIO.exists(moves[index].to) else { continue }
            try FileIO.move(moves[index].to, to: wanted)
            config.renameBase(moves[index].to.lastPathComponent, to: wanted.lastPathComponent)
            moves[index].to = wanted
            changed = true
        }
        if changed { try saveVaultConfig(config) }
        return moves.map { ($0.path, $0.to.lastPathComponent) }
    }

    /// A base or a locked base, its settings downloaded or not yet.
    private func holdsBase(_ folder: URL) -> Bool {
        folder.pathExtension == VaultLayout.lockedBaseExtension || isBase(folder)
            || FileIO.exists(folder.appendingPathComponent("." + VaultLayout.baseConfigFile + ".icloud"))
    }

    /// The bases inside a folder, at any depth, in the old sidebar's order.
    private func basesBelow(_ folder: URL, order: [String: [String]]) throws -> [URL] {
        let entries = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        let byName = Dictionary(entries.filter { FileIO.isDirectory($0) && !FileIO.isSymbolicLink($0) }.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        var bases: [URL] = []
        var folders: [URL] = []
        for name in ordered(Array(byName.keys), by: order[relativePath(of: folder)] ?? []) {
            guard let entry = byName[name] else { continue }
            if holdsBase(entry) { bases.append(entry) } else { folders.append(entry) }
        }
        // Bases came before folders at each level.
        for subfolder in folders {
            bases += try basesBelow(subfolder, order: order)
        }
        return bases
    }

    /// Names in the order given, then the others by name.
    private func ordered(_ names: [String], by order: [String]) -> [String] {
        names.sorted { lhs, rhs in
            let left = order.firstIndex(of: lhs) ?? Int.max
            let right = order.firstIndex(of: rhs) ?? Int.max
            if left != right { return left < right }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
    }

    /// Whether a folder holds only empty folders and Finder's `.DS_Store`.
    private func isEmptyFolder(_ folder: URL) -> Bool {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])
        else { return false }
        return entries.allSatisfy { entry in
            entry.lastPathComponent == ".DS_Store"
                || (!FileIO.isSymbolicLink(entry) && FileIO.isDirectory(entry) && isEmptyFolder(entry))
        }
    }

    private func removeIfEmpty(_ folder: URL) {
        guard FileIO.exists(folder), isEmptyFolder(folder) else { return }
        try? FileIO.remove(folder)
    }

    /// `name`, or "name 2", "name 3"… if a file or folder at the top of
    /// the vault already has it.
    private static func freeName(_ name: String, taken: inout Set<String>) -> String {
        let ns = name as NSString
        let candidate = VaultStore.freeName(ns.deletingPathExtension, extension: ns.pathExtension) { taken.contains($0.lowercased()) }
        taken.insert(candidate.lowercased())
        return candidate
    }
}
