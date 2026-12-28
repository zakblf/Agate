import Foundation
import Observation

/// The notes of the open vault, kept in memory so that opening a base or
/// switching views reads no disk, as in Notes. The disk is checked in the
/// background and only what changed is patched in, one base or one note at
/// a time. The Mac and iPhone apps both show their bases from here.
@MainActor
@Observable
public final class VaultSession {
    public let store: VaultStore
    public let index: SearchIndex
    /// What the items of locked bases were decrypted to, while their keys
    /// are unlocked.
    nonisolated let lockedItems = LockedItems()
    /// The keys of the notes, files and bases unlocked now. A locked note
    /// shows its text, and a locked base its notes, only while its key is
    /// here; removing it hides them again at once.
    public private(set) var keyring = Keyring()
    /// The notes changed most recently across the vault, for Home and the
    /// palette. Locked notes are left out: they would only show a padlock.
    public private(set) var recent: [BaseItem] = []
    /// True until the whole vault has been checked against the disk once,
    /// so Home does not say it is empty while it is still reading.
    public private(set) var isIndexing = true
    /// How many of the files new to the index are read, the first time a
    /// vault is opened or after many changed elsewhere; nil once done, and
    /// for a few files, read before there is anything to say.
    public private(set) var reading: ReadingProgress?

    public struct ReadingProgress: Sendable, Equatable {
        public var done: Int
        public var total: Int
    }

    /// Whether a check of the whole vault reads its files now.
    @ObservationIgnored private var isReadingFiles = false

    /// From how many files the reading says how far it is.
    private static let toldFrom = 200

    private func heard(_ progress: ReadingProgress) {
        // The hops to the main thread may land out of order, or late.
        guard isReadingFiles, progress.total >= Self.toldFrom else { return }
        if let reading, reading.total == progress.total, reading.done >= progress.done { return }
        reading = progress.done < progress.total ? progress : nil
    }

    /// Told when a note was written, when another version of it was kept
    /// as a copy, and when a write failed.
    @ObservationIgnored public var onEvent: (@MainActor (Event) -> Void)?

    public enum Event {
        case wrote(URL)
        case keptCopy(URL)
        case failed(Error)
    }

    @ObservationIgnored private var contents: [String: BaseContent] = [:]
    /// The open notes, one document per file however many views show it.
    @ObservationIgnored var documents: [String: WeakDocument] = [:]
    /// Notes read ahead (the ones next to the open one), by file path.
    @ObservationIgnored var preloaded: [String: LoadedNote] = [:]
    @ObservationIgnored var preloadOrder: [String] = []
    /// When each base was last checked against the disk.
    @ObservationIgnored private var checked: [String: Date] = [:]
    /// The id of each locked base's key, by base, as last read.
    @ObservationIgnored private var baseLockIDs: [String: String] = [:]
    /// Checks running now, so a second click waits for the first one.
    @ObservationIgnored private var checking: [String: Task<Void, Never>] = [:]
    /// Reads of one file running now, by path: a read starts once the one
    /// before it ends, so an older read can't land after a newer one.
    @ObservationIgnored private var fileRefreshes: [String: Task<Void, Never>] = [:]
    /// The version of each file `refresh(file:)` read last, by path.
    @ObservationIgnored private var seen: [String: FileVersion] = [:]
    /// The vault check running now, and the bases of the one asked for
    /// meanwhile: checks run one at a time, and the ones asked for during
    /// a check make a single one after it.
    @ObservationIgnored private var checkingAll: Task<Void, Never>?
    @ObservationIgnored private var basesToCheck: [SidebarNode]?
    /// Whether the notes in memory were filled from the whole index, so a
    /// check that changes no row has nothing to read back.
    @ObservationIgnored private var isFilled = false
    /// Note writes started and not finished, and who waits for none to be
    /// left (`saveDocuments`).
    @ObservationIgnored var writesInFlight = 0
    @ObservationIgnored var idleWaiters: [CheckedContinuation<Void, Never>] = []
    /// Notes whose write failed, held until one succeeds: a view closed
    /// meanwhile would otherwise free them, and their edits with them.
    @ObservationIgnored var unsaved: [ObjectIdentifier: NoteDocument] = [:]
    /// Moves of files running now (`moveFiles`): no note is written
    /// meanwhile, so none lands where a file was.
    @ObservationIgnored var filesMoving = 0
    public static let recentLimit = 40

    public init(store: VaultStore, index: SearchIndex) {
        self.store = store
        self.index = index
        // A base locked or unlocked when the app stopped may have left its
        // hidden copy, in clear after an unlock: it goes as the vault opens.
        let root = store.root
        Task.detached(priority: .utility) { Locker.removeLeftovers(in: root) }
    }

    /// The notes of a base, created empty the first time it is asked for.
    public func content(of baseID: String) -> BaseContent {
        if let content = contents[baseID] { return content }
        let content = BaseContent(id: baseID)
        contents[baseID] = content
        return content
    }

    /// Follows a base the app renamed: its notes in memory, the notes open
    /// and those read ahead go with it, so its page shows them as they were
    /// rather than read its folder again, and an edit is written to the
    /// note where it now is.
    public func moveBase(from old: String, to new: String) {
        guard old != new else { return }
        let store = store
        func moved(_ url: URL) -> URL? {
            let path = store.relativePath(of: url)
            guard path.hasPrefix(old + "/") else { return nil }
            return store.url(forRelativePath: new + path.dropFirst(old.count))
        }
        if let content = contents.removeValue(forKey: old) {
            let movedContent = BaseContent(id: new)
            if content.isLoaded {
                movedContent.set(content.items.map { item in
                    guard let url = moved(item.url) else { return item }
                    var item = item
                    item.url = url
                    item.id = store.relativePath(of: url)
                    return item
                })
            }
            contents[new] = movedContent
        }
        if let date = checked.removeValue(forKey: old) { checked[new] = date }
        if let lockID = baseLockIDs.removeValue(forKey: old) { baseLockIDs[new] = lockID }
        for (path, entry) in documents {
            guard let document = entry.value, let url = moved(document.url) else { continue }
            documents[path] = nil
            document.moved(to: url, title: document.title)
            documents[url.path] = WeakDocument(value: document)
        }
        for path in Array(preloaded.keys) where moved(URL(fileURLWithPath: path)) != nil {
            forgetPreloaded(URL(fileURLWithPath: path))
        }
    }

    // MARK: Loading

    /// Shows every base and the recent notes from the index at once, as
    /// they were last time, then checks the whole vault against the disk
    /// and patches what changed. Home only waits on an empty index, the
    /// first time a vault is opened.
    public func start(bases: [SidebarNode]) async {
        let stamps = self.stamps()
        let (store, index, keyring) = (store, index, keyring)
        let limit = Self.recentLimit
        let result = await Self.background(.userInitiated) { () throws -> ([BaseItem], [BaseItem]) in
            (Self.mark(try index.allItems(in: store), keyring: keyring), try index.recent(limit: limit, in: store))
        }
        Perf.mark("Vault: notes read from the index")
        if let result {
            let (all, recent) = result
            fill(bases: bases, with: all, unchangedSince: stamps)
            isFilled = true
            Perf.mark("Vault: notes shown")
            // A recent list set meanwhile (a note just written) is newer.
            if self.recent.isEmpty, self.keyring == keyring { setRecent(recent) }
        }
        await refreshAll(bases: bases)
    }

    /// Checks one base against the disk and patches what changed. Its notes
    /// stay on screen meanwhile.
    public func refresh(_ base: SidebarNode) async {
        guard base.isOpen else { return }
        for _ in 0..<Self.readAttempts {
            if await isRefreshed(base) { return }
        }
    }

    /// How often notes are read again when others changed on screen
    /// meanwhile. What was read can't go over those, but the index has it
    /// by now: dropped for good, it would show at no later check, which
    /// finds nothing new on disk.
    private static let readAttempts = 5

    /// One reading of a base. False when what it read was dropped, as the
    /// base's notes changed meanwhile.
    private func isRefreshed(_ base: SidebarNode) async -> Bool {
        let content = self.content(of: base.id)
        let stamp = content.stamp
        let (store, index, keyring) = (store, index, keyring)
        let cache = lockedItems
        let url = base.url
        let isLockedBase = base.kind == .lockedBase
        let lockID = base.lock?.key.id
        if let lockID { baseLockIDs[base.id] = lockID }
        let loaded = await Self.background(.userInitiated) { () throws -> [BaseItem] in
            try Perf.measure("Refresh base") {
                if isLockedBase {
                    guard let key = keyring.key(for: lockID) else { return [] }
                    return try Locker(store: store, key: key).items(inLockedBase: url, cache: cache)
                        .map { Self.opened($0, lockID: lockID) }
                }
                return Self.mark(try index.refresh(base: url, in: store), keyring: keyring)
            }
        }
        guard let loaded else { return true }
        // Locked meanwhile, maybe: it is read again as it unlocks.
        if isLockedBase, self.keyring != keyring { return true }
        guard content.stamp == stamp, self.keyring == keyring else { return false }
        checked[base.id] = Date()
        content.set(loaded)
        return true
    }

    /// Checks a base against the disk unless that was done less than `age`
    /// seconds ago; the watcher reports the changes in between. A check
    /// already running is waited for rather than started again.
    public func refresh(_ base: SidebarNode, ifOlderThan age: TimeInterval) async {
        if let running = checking[base.id] { return await running.value }
        if content(of: base.id).isLoaded, let date = checked[base.id], Date().timeIntervalSince(date) < age { return }
        let task = Task { await refresh(base) }
        checking[base.id] = task
        await task.value
        checking[base.id] = nil
    }

    /// Checks every base against the disk, then patches the bases whose
    /// notes changed and refreshes the recent notes.
    public func refreshAll(bases: [SidebarNode]) async {
        basesToCheck = bases
        if checkingAll == nil {
            checkingAll = Task {
                while let bases = basesToCheck {
                    basesToCheck = nil
                    await checkAll(bases: bases)
                }
                checkingAll = nil
            }
        }
        await checkingAll?.value
    }

    private func checkAll(bases: [SidebarNode]) async {
        let stamps = self.stamps()
        let (store, index, keyring) = (store, index, keyring)
        let limit = Self.recentLimit
        let isFilled = isFilled
        isReadingFiles = true
        let result = await Self.background(.utility) { () throws -> ([BaseItem]?, [BaseItem]) in
            try Perf.measure("Refresh vault") {
                let changed = try index.refreshAll(in: store) { done, total in
                    Task { @MainActor in self.heard(ReadingProgress(done: done, total: total)) }
                }
                Perf.mark("Vault: files checked against the index")
                // Every note in memory came from the index or was patched in
                // since: when no row changed, they are all up to date.
                var all: [BaseItem]?
                if changed || !isFilled { all = Self.mark(try index.allItems(in: store), keyring: keyring) }
                return (all, try index.recent(limit: limit, in: store))
            }
        }
        isIndexing = false
        isReadingFiles = false
        reading = nil
        Perf.mark("Vault: index up to date")
        guard let result else { return }
        guard self.keyring == keyring else {
            // The rows are up to date now, not the notes in memory: all are
            // read back, with the keys there are.
            self.isFilled = false
            if basesToCheck == nil { basesToCheck = bases }
            return
        }
        let (all, recent) = result
        var skipped: [SidebarNode] = []
        if let all {
            skipped = fill(bases: bases, with: all, unchangedSince: stamps)
            self.isFilled = true
        }
        let now = Date()
        for base in bases + [loose] where base.kind == .base { checked[base.id] = now }
        setRecent(recent)
        // A note of theirs changed meanwhile, but others may have on disk.
        for base in skipped { await refresh(base) }
    }

    /// Re-reads one file the app just saved or that changed on disk, and
    /// patches its note in its base. Nothing else is read.
    public func refresh(file url: URL) async {
        let path = url.standardizedFileURL.path
        let previous = fileRefreshes[path]
        let task = Task {
            await previous?.value
            await self.refreshNow(file: url)
        }
        fileRefreshes[path] = task
        await task.value
        if fileRefreshes[path] == task { fileRefreshes[path] = nil }
    }

    /// Re-reads a file said to have changed, unless it is still the version
    /// read last: the app hears of its own writes too, which it read back
    /// as it made them. Returns whether it was read again.
    @discardableResult
    public func refreshIfChanged(file url: URL) async -> Bool {
        let path = url.standardizedFileURL.path
        await fileRefreshes[path]?.value
        if let last = seen[path] {
            let store = store
            let current = await Task.detached(priority: .utility) { FileVersion(of: url, in: store) }.value
            if current == last { return false }
        }
        await refresh(file: url)
        return true
    }

    /// What tells one version of a file from the next without reading it.
    struct FileVersion: Sendable, Equatable {
        var modified: Date
        var size: Int

        init?(of url: URL, in store: VaultStore) {
            guard let file = store.itemFile(at: url) else { return nil }
            modified = file.modified
            size = file.size
        }
    }

    private func refreshNow(file url: URL) async {
        for attempt in 0..<Self.readAttempts {
            if await isRefreshed(file: url, first: attempt == 0) { return }
        }
    }

    /// One reading of a file, and of its open note the first time. False
    /// when what it read was dropped, as its base's notes changed meanwhile.
    private func isRefreshed(file url: URL, first: Bool) async -> Bool {
        let (store, index, keyring) = (store, index, keyring)
        let baseID = store.relativePath(of: url.deletingLastPathComponent())
        let content = self.content(of: baseID)
        let stamp = content.stamp
        let path = store.relativePath(of: url)
        // An array, empty when the file is gone: a nil result would mean
        // the read failed.
        let result = await Self.background(.userInitiated) { () throws -> ([BaseItem], FileVersion?) in
            // Before the read: a change landing during it is then read again.
            let version = FileVersion(of: url, in: store)
            let items = try Perf.measure("Refresh note") { () throws -> [BaseItem] in
                // A note of a locked base is never indexed: it is read and
                // decrypted on its own.
                let folder = url.deletingLastPathComponent()
                if folder.pathExtension == VaultLayout.lockedBaseExtension {
                    let lockID = BaseLock.read(at: folder)?.key.id
                    guard let key = keyring.key(for: lockID), let file = store.itemFile(at: url) else { return [] }
                    return [Self.opened(try Locker(store: store, key: key).item(for: file), lockID: lockID)]
                }
                return Self.mark(try index.refresh(file: url, in: store).map { [$0] } ?? [], keyring: keyring)
            }
            return (items, version)
        }
        if first {
            forgetPreloaded(url)
            if let document = documents[url.path]?.value {
                await reload(document)
            }
        }
        guard let (items, version) = result, content.isLoaded, content.stamp == stamp, self.keyring == keyring else {
            seen[url.standardizedFileURL.path] = nil
            return result == nil || !content.isLoaded
        }
        seen[url.standardizedFileURL.path] = version
        if let item = items.first {
            content.replace(item)
        } else {
            content.remove(id: path)
        }
        return true
    }

    /// Refreshes the recent notes from the index as it is.
    public func refreshRecent() async {
        let (store, index) = (store, index)
        let limit = Self.recentLimit
        if let recent = await Self.background(.utility, { try index.recent(limit: limit, in: store) }) {
            setRecent(recent)
        }
    }

    /// The titles of the notes in memory that contain `text`, those that
    /// start with it first, then the newest: what a `[[link]]` being typed
    /// completes to, without waiting on the index on the main thread.
    public func titles(matching text: String, limit: Int = 20) -> [String] {
        let wanted = text.trimmingCharacters(in: .whitespaces)
        let prefix = wanted.lowercased()
        // Each title is lowered once, not at every comparison of the sort:
        // this runs at each key typed after "[[".
        var matches: [(starts: Bool, modified: Date, title: String)] = []
        for content in contents.values {
            for item in content.items
            where !item.isSealedWhole && (wanted.isEmpty || item.title.localizedCaseInsensitiveContains(wanted)) {
                matches.append((item.title.lowercased().hasPrefix(prefix), item.modified, item.title))
            }
        }
        matches.sort { a, b in a.starts != b.starts ? a.starts : a.modified > b.modified }
        var titles: [String] = []
        var seen = Set<String>()
        for match in matches where seen.insert(match.title).inserted {
            titles.append(match.title)
            if titles.count == limit { break }
        }
        return titles
    }

    /// Lets go of what can be made again: the notes read ahead and the
    /// views worked out. For an app leaving the screen or short of memory,
    /// as the system closes the apps that hold the most first.
    public func trimMemory() {
        preloaded = [:]
        preloadOrder = []
        for content in contents.values { content.dropCaches() }
    }

    // MARK: Locking

    /// Sets the keys unlocked. The notes and bases whose key left go back
    /// behind their padlock at once, their edits sealed first; those whose
    /// key came show their text and notes.
    public func setKeyring(_ keyring: Keyring) {
        guard keyring != self.keyring else { return }
        let removed = self.keyring.ids.subtracting(keyring.ids)
        let added = keyring.ids.subtracting(self.keyring.ids)
        // Nothing decrypted with a key that left stays in memory, even from
        // a pass that is still running.
        lockedItems.retain(keyring.all)
        // Notes being edited are sealed with the key still held: each
        // write keeps the keyring it was asked with, so none waits here.
        for document in openDocuments where removed.contains(document.lockID ?? "") { document.save() }
        // Notes read ahead with a key that came or left are read again.
        for (path, loaded) in preloaded where removed.contains(loaded.lockID ?? "") || added.contains(loaded.lockID ?? "") {
            forgetPreloaded(URL(fileURLWithPath: path))
        }
        self.keyring = keyring
        for (id, content) in contents {
            if let lockID = baseLockIDs[id], removed.contains(lockID) {
                contents[id] = nil
                content.clear()
            } else if content.items.contains(where: { $0.lockID.map { removed.contains($0) || added.contains($0) } ?? false }) {
                content.set(Self.mark(content.items, keyring: keyring))
            }
        }
        // Open notes show their text, or their padlock, again.
        let changed = removed.union(added)
        let paths = Set(openDocuments.filter { changed.contains($0.lockID ?? "") }.map(\.url.path))
        if !paths.isEmpty {
            Task { await reloadOpenDocuments(at: paths) }
        }
    }

    // MARK: Helpers

    /// The notes in no base, at the vault's root: kept and checked as a
    /// base's are, under an empty id.
    private var loose: SidebarNode {
        SidebarNode(id: "", name: "", url: store.root, kind: .base, children: [], itemCount: 0, config: nil)
    }

    private func stamps() -> [String: Int] {
        contents.mapValues { $0.stamp }
    }

    /// Puts the notes of each open, unlocked base in place, and those in
    /// none, skipping bases
    /// patched since `stamps` was taken, which it returns: their notes are
    /// newer.
    @discardableResult
    private func fill(bases: [SidebarNode], with all: [BaseItem], unchangedSince stamps: [String: Int]) -> [SidebarNode] {
        var skipped: [SidebarNode] = []
        var byBase: [String: [BaseItem]] = [:]
        for item in all {
            let baseID = (item.id as NSString).deletingLastPathComponent
            byBase[baseID, default: []].append(item)
        }
        for base in bases + [loose] where base.kind == .base {
            let content = self.content(of: base.id)
            // Without a stamp, its notes were first asked for since.
            if stamps[base.id].map({ $0 != content.stamp }) ?? content.isLoaded {
                skipped.append(base)
                continue
            }
            content.set(byBase[base.id] ?? [])
        }
        return skipped
    }

    private func setRecent(_ items: [BaseItem]) {
        let shown = items.filter { $0.kind != .locked }
        if shown != recent { recent = shown }
    }

    /// The items with whether each locked one is unlocked now.
    nonisolated static func mark(_ items: [BaseItem], keyring: Keyring) -> [BaseItem] {
        items.map { item in
            guard let lockID = item.lockID else { return item }
            var item = item
            item.isUnlocked = keyring.contains(lockID)
            return item
        }
    }

    /// An item of a locked base, decrypted with the base's key.
    nonisolated private static func opened(_ item: BaseItem, lockID: String?) -> BaseItem {
        var item = item
        item.lockID = lockID
        item.isUnlocked = true
        return item
    }

    /// Runs file or index work off the main thread; nil when it failed.
    nonisolated static func background<T: Sendable>(
        _ priority: TaskPriority, _ work: @escaping @Sendable () throws -> T
    ) async -> T? {
        try? await Task.detached(priority: priority, operation: work).value
    }
}
