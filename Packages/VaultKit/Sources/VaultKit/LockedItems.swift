import Foundation
import Synchronization

/// Items of locked bases already decrypted, by file, while their base's
/// key is unlocked: checking a locked base again decrypts only the files
/// that changed, not every note, PDF and image in it. Held in memory only,
/// and emptied of a base's items as soon as it locks.
public final class LockedItems: Sendable {
    private struct Entry: Sendable {
        var key: Data
        var modified: Date
        var size: Int
        var item: BaseItem
    }

    private struct State: Sendable {
        /// The keys entries may be decrypted with; nothing is kept for any
        /// other.
        var keys: Set<Data> = []
        var entries: [String: Entry] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    /// The decrypted item for `file`, from memory while the file's date and
    /// size are the ones it was decrypted at, with the same key. A pass
    /// still running with a key no longer unlocked decrypts without
    /// keeping anything.
    func item(for file: VaultStore.ItemFile, locker: Locker) throws -> BaseItem {
        let path = file.url.path
        let key = locker.key.data
        let entry = state.withLock { $0.keys.contains(key) ? $0.entries[path] : nil }
        if let entry, entry.key == key, entry.modified == file.modified, entry.size == file.size {
            return entry.item
        }
        let item = try locker.item(for: file)
        state.withLock { state in
            guard state.keys.contains(key) else { return }
            state.entries[path] = Entry(key: key, modified: file.modified, size: file.size, item: item)
        }
        return item
    }

    /// Forgets what was decrypted with any key but `keys`, and keeps only
    /// what those decrypt from now on.
    public func retain(_ keys: [VaultKey]) {
        let kept = Set(keys.map(\.data))
        state.withLock { state in
            state.keys = kept
            state.entries = state.entries.filter { kept.contains($0.value.key) }
        }
    }

    var count: Int { state.withLock { $0.entries.count } }
}
