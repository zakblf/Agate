import Foundation

/// The notes of a vault and the settings of its bases as they were before
/// an AI was let change them, to take its changes back whatever it changed
/// them with: a command-line agent writes in the files itself.
public struct VaultCheckpoint: Sendable {
    /// A file made, changed or deleted since: its bytes then and now, nil
    /// when it was not there.
    public struct Change: Sendable, Hashable {
        public let path: String
        public let before: Data?
        public let after: Data?
    }

    private let store: VaultStore
    private let files: [String: Data]
    /// Those iCloud had not downloaded: what they were is not known, so
    /// they are never taken back.
    private let unread: Set<String>

    public init(of store: VaultStore) {
        self.store = store
        (files, unread) = Self.read(store)
    }

    /// What changed since, by path.
    public func changes() -> [Change] {
        let (now, missing) = Self.read(store)
        return Set(files.keys).union(now.keys).subtracting(unread).subtracting(missing).sorted()
            .filter { files[$0] != now[$0] }
            .map { Change(path: $0, before: files[$0], after: now[$0]) }
    }

    /// Puts the files back as they were; a note that was made goes to the
    /// Trash. One changed again since is left as it is: returns those.
    /// What each note holds now is kept in its history first.
    public static func undo(_ changes: [Change], in store: VaultStore, history: NoteHistory) throws -> [Change] {
        var left: [Change] = []
        for change in changes {
            let url = store.fileURL(forRelativePath: change.path)
            guard (FileIO.exists(url) ? try FileIO.read(url) : nil) == change.after else {
                left.append(change)
                continue
            }
            history.keepVersion(of: url, force: true)
            if let before = change.before {
                try FileIO.createDirectory(url.deletingLastPathComponent())
                try FileIO.write(before, to: url)
            } else {
                try store.moveToTrash(url)
                // A base made for it, now empty, goes too.
                let folder = url.deletingLastPathComponent()
                if folder.standardizedFileURL.path != store.root.standardizedFileURL.path, isEmpty(folder) {
                    try store.moveToTrash(folder)
                }
            }
        }
        return left
    }

    private static func isEmpty(_ folder: URL) -> Bool {
        let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        return names?.allSatisfy { $0 == ".DS_Store" } ?? false
    }

    private static func read(_ store: VaultStore) -> (files: [String: Data], unread: Set<String>) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        var files: [String: Data] = [:]
        var unread: Set<String> = []
        // The hidden folders hold nothing an AI may touch.
        let all = FileManager.default.enumerator(
            at: store.root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let url = all?.nextObject() as? URL {
            guard ItemKind.isNote(url) || url.lastPathComponent == VaultLayout.baseConfigFile else { continue }
            let values = try? url.resourceValues(forKeys: keys)
            guard values?.isRegularFile == true else { continue }
            let path = store.relativePath(of: url)
            if values?.isUbiquitousItem == true, values?.ubiquitousItemDownloadingStatus == .notDownloaded {
                unread.insert(path)
            } else if let data = try? Data(contentsOf: url) {
                files[path] = data
            } else {
                unread.insert(path)
            }
        }
        return (files, unread)
    }
}
