import Foundation

extension VaultStore {
    /// Moves an item, base or group to the system's Trash, as the Finder
    /// does. Returns where it is there, for Undo.
    @discardableResult
    public func moveToTrash(_ url: URL) throws -> URL {
        try FileIO.trash(url)
    }

    /// Where deleted items wait while they can still be put back: the
    /// system's Trash can be out of the sandbox's reach (under iCloud Drive
    /// it is `~/Library/Mobile Documents/.Trash`), so Undo could not move
    /// an item back out of it.
    public var setAsideURL: URL {
        root.appendingPathComponent(VaultLayout.configDirectory).appendingPathComponent(VaultLayout.setAsideDirectory, isDirectory: true)
    }

    /// Moves an item or a base out of the vault's sight, into the vault's
    /// own `setAsideURL`, until `trashSetAside` sends it to the Trash.
    /// Returns where it is, for Undo.
    @discardableResult
    public func setAside(_ url: URL) throws -> URL {
        let folder = setAsideURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent, isDirectory: FileIO.isDirectory(url))
        do {
            try FileIO.move(url, to: target)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return target
    }

    /// Sends what was set aside to the system's Trash, as when the vault
    /// closes: what is there can no longer be put back.
    public func trashSetAside() {
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: setAsideURL, includingPropertiesForKeys: nil, options: [])
        else { return }
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
            for item in items where item.lastPathComponent != ".DS_Store" {
                _ = try? FileIO.trash(item)
            }
            if (try? FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != ".DS_Store" }.isEmpty) == true {
                try? FileManager.default.removeItem(at: folder)
            }
        }
        if (try? FileManager.default.contentsOfDirectory(atPath: setAsideURL.path).isEmpty) == true {
            try? FileManager.default.removeItem(at: setAsideURL)
        }
    }

    /// Puts back what `moveToTrash` just moved to `trashed`, at `original`.
    /// If something has taken its place, it comes back with a number after
    /// its name. Returns its new URL.
    @discardableResult
    public func putBack(_ trashed: URL, at original: URL) throws -> URL {
        var destination = original
        if FileIO.exists(destination) {
            let parent = destination.deletingLastPathComponent()
            if FileIO.isDirectory(trashed) {
                // A locked base keeps its extension, which says what it is.
                let isLocked = destination.pathExtension == VaultLayout.lockedBaseExtension
                let stem = isLocked ? destination.deletingPathExtension() : destination
                destination = Self.freeFolder(
                    stem.lastPathComponent, extension: isLocked ? VaultLayout.lockedBaseExtension : "", in: parent)
            } else {
                destination = uniqueFileURL(
                    in: parent, title: destination.deletingPathExtension().lastPathComponent,
                    extension: destination.pathExtension)
            }
        }
        try FileIO.move(trashed, to: destination)
        // What `setAside` made around it, now empty.
        let holder = trashed.deletingLastPathComponent()
        if holder.deletingLastPathComponent().standardizedFileURL == setAsideURL.standardizedFileURL {
            try? FileManager.default.removeItem(at: holder)
        }
        return destination
    }

    /// Deletes the vault's own trash, the `.trash` folder an older Agate
    /// kept deleted notes in.
    public func removeOldTrash() throws {
        guard FileIO.exists(oldTrashURL) else { return }
        try FileIO.remove(oldTrashURL)
    }
}
