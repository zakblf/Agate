import Foundation

// Open notes: one document per file, read and written off the main thread,
// with the notes next to the open one read ahead so they open at once.
extension VaultSession {
    /// Writes run one after the other, in the order they were asked for.
    nonisolated static let writer = DispatchQueue(label: "com.zakblf.agate.note-writes", qos: .userInitiated)

    /// Runs `work` on the write queue, between the saves asked for before
    /// and after it. Whatever rewrites notes behind the editor goes through
    /// here, so a save never lands between its read and its write.
    public nonisolated static func queuedWrite<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            writer.async { continuation.resume(with: Result { try work() }) }
        }
    }

    /// Calls `done` once every write asked for so far is on disk: for an
    /// app leaving the screen, which has a few seconds to finish them.
    public nonisolated static func afterQueuedWrites(_ done: @escaping @Sendable () -> Void) {
        writer.async(execute: done)
    }

    static let preloadLimit = 24

    struct WriteResult: Sendable {
        var written: Note
        var copy: URL?
    }

    /// A write that failed, with its message kept as text so it can cross
    /// between the write queue and the app.
    struct WriteFailure: LocalizedError, Sendable {
        var message: String
        var errorDescription: String? { message }
    }

    var openDocuments: [NoteDocument] {
        documents.values.compactMap(\.value)
    }

    // MARK: Opening

    /// The note's document if a view has it open.
    public func document(at url: URL) -> NoteDocument? {
        documents[url.path]?.value
    }

    /// The open document of a note, or one made at once from a note read
    /// ahead; nil when the note has still to be read.
    public func readyDocument(at url: URL) -> NoteDocument? {
        if let document = document(at: url) { return document }
        guard let loaded = preloaded[url.path] else { return nil }
        let document = register(NoteDocument(url: url, loaded: loaded, session: self))
        // What was read ahead is checked against the disk behind.
        Task { await reload(document) }
        return document
    }

    /// Opens a note, reading it off the main thread when needed.
    public func openDocument(at url: URL) async throws -> NoteDocument {
        if let document = readyDocument(at: url) { return document }
        let (store, keyring) = (store, keyring)
        let loaded = try await Task.detached(priority: .userInitiated) {
            try Perf.measure("Read note") { try Self.load(url, store: store, keyring: keyring) }
        }.value
        if let document = documents[url.path]?.value { return document }
        // Its key locked while the note was decrypted: it is not opened.
        if !loaded.isSealed, let lockID = loaded.lockID, !self.keyring.contains(lockID) { throw LockError.locked }
        return register(NoteDocument(url: url, loaded: loaded, session: self))
    }

    /// Reads notes ahead in the background, so they open at once.
    public func preload(_ urls: [URL]) {
        let wanted = urls.filter { documents[$0.path]?.value == nil && preloaded[$0.path] == nil }
        guard !wanted.isEmpty else { return }
        let (store, keyring) = (store, keyring)
        Task {
            let loaded = await Self.background(.utility) { () -> [String: LoadedNote] in
                var loaded: [String: LoadedNote] = [:]
                for url in wanted {
                    loaded[url.path] = try? Self.load(url, store: store, keyring: keyring)
                }
                return loaded
            }
            guard let loaded, self.keyring == keyring else { return }
            for (path, note) in loaded where documents[path]?.value == nil {
                preloaded[path] = note
                preloadOrder.append(path)
            }
            while preloadOrder.count > Self.preloadLimit {
                preloaded[preloadOrder.removeFirst()] = nil
            }
        }
    }

    /// Keeps a note that is being closed ready to open again at once, as
    /// if read ahead. Edits on their way to disk are left out: the note is
    /// read again then, and so is a note of another vault.
    public func keepReady(_ document: NoteDocument) {
        // A locked note closed as its key locks is not kept decrypted.
        let isOpenLock = document.lockID != nil && !document.isSealed
        guard document.session === self, !document.isDirty, document.writing == 0,
              !isOpenLock || keyring.contains(document.lockID)
        else { return }
        let path = document.url.path
        preloaded[path] = LoadedNote(
            title: document.title, note: document.saved, lockID: document.lockID, isSealed: document.isSealed)
        preloadOrder.removeAll { $0 == path }
        preloadOrder.append(path)
        while preloadOrder.count > Self.preloadLimit {
            preloaded[preloadOrder.removeFirst()] = nil
        }
    }

    func forgetPreloaded(_ url: URL) {
        guard preloaded.removeValue(forKey: url.path) != nil else { return }
        preloadOrder.removeAll { $0 == url.path }
    }

    private func register(_ document: NoteDocument) -> NoteDocument {
        documents = documents.filter { $0.value.value != nil }
        documents[document.url.path] = WeakDocument(value: document)
        forgetPreloaded(document.url)
        return document
    }

    // MARK: Changes from elsewhere

    /// Follows a note renamed or moved by the app.
    public func moveDocument(from old: URL, to new: URL, title: String) {
        forgetPreloaded(old)
        guard let document = documents.removeValue(forKey: old.path)?.value else { return }
        document.moved(to: new, title: title)
        documents[new.path] = WeakDocument(value: document)
    }

    /// Shows a note the app renamed under its new name at once, in its row,
    /// before its base is read back: the window keeps it open and the
    /// views keep their rows.
    public func moveItem(_ item: BaseItem, to url: URL, title: String) {
        let content = self.content(of: store.relativePath(of: item.url.deletingLastPathComponent()))
        var moved = content.items.first { $0.id == item.id } ?? item
        moved.id = store.relativePath(of: url)
        moved.url = url
        moved.title = title
        content.replace(item.id, with: moved)
    }

    /// Reads open notes again after files changed on disk: all of them, or
    /// those at `paths`.
    public func reloadOpenDocuments(at paths: Set<String>? = nil) async {
        // What was read ahead of them is out of date too: a note just
        // locked must not open from its text in clear.
        for path in paths ?? Set(preloaded.keys) { forgetPreloaded(URL(fileURLWithPath: path)) }
        for document in openDocuments where paths?.contains(document.url.path) ?? true {
            await reload(document)
        }
    }

    /// Takes the version on disk when it is new. Edits not written yet are
    /// kept: the next write merges that version in.
    func reload(_ document: NoteDocument) async {
        let (url, store, keyring) = (document.url, store, keyring)
        guard let fresh = await Self.background(.userInitiated, { try Self.load(url, store: store, keyring: keyring) }),
              document.url == url, !fresh.note.hasSameContent(as: document.saved) || fresh.isSealed != document.isSealed
        else { return }
        if document.writing > 0 {
            document.needsReload = true
            return
        }
        guard !document.isDirty else { return }
        document.saved = fresh.note
        document.title = fresh.title
        document.lockID = fresh.lockID
        document.isSealed = fresh.isSealed
        document.apply(fresh.note)
    }

    /// Writes every open note's pending edits now, waiting on the main
    /// thread. `saveDocuments()` waits without holding it.
    public func flushDocuments() {
        for document in openDocuments { document.flush() }
    }

    /// Writes every open note's pending edits and returns once they are
    /// on disk, the main thread free meanwhile: a file iCloud holds does
    /// not freeze the app. False when one could not be written; it is
    /// tried again later (`NoteDocument.retryAfterFailure`).
    @discardableResult
    public func saveDocuments() async -> Bool {
        for document in openDocuments { document.save() }
        if writesInFlight > 0 {
            await withCheckedContinuation { idleWaiters.append($0) }
        }
        return !openDocuments.contains { $0.isDirty }
    }

    /// Renames, moves or locks files without holding the main thread: the
    /// open notes' edits are queued first, `work` runs on the write queue
    /// after them, `update` follows the files on the main thread (the open
    /// notes' new places), and only then are notes written again. A note
    /// typed in meanwhile is written where it moved, never where it was,
    /// which would bring the old file back, or a note in clear into a base
    /// being locked.
    public func moveFiles<T: Sendable>(
        _ work: @escaping @Sendable () throws -> T, then update: (T) -> Void = { _ in }
    ) async throws -> T {
        for document in openDocuments { document.save() }
        filesMoving += 1
        defer {
            filesMoving -= 1
            if filesMoving == 0 {
                for document in openDocuments where document.isDirty { document.save() }
            }
        }
        let result = try await Self.queuedWrite(work)
        update(result)
        return result
    }

    /// Queues every open note's pending edits and returns at once: for an
    /// app leaving the screen, which keeps a background task until the
    /// write queue is empty rather than hold the main thread.
    public func queueSaves() {
        for document in openDocuments { document.save() }
    }

    /// Whether an open note has edits not on disk yet, or being written.
    public var hasUnsavedChanges: Bool {
        writesInFlight > 0 || openDocuments.contains { $0.isDirty }
    }

    private func writeEnded() {
        writesInFlight -= 1
        guard writesInFlight == 0 else { return }
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    // MARK: Writing

    func write(_ document: NoteDocument, waiting: Bool) {
        // Written once the files have moved, where the note then is.
        guard document.isDirty, filesMoving == 0 else {
            // Nothing new to write, but a write may be on its way: one who
            // waits (`flush`) must find the note on disk, not a moment
            // before it lands where its file was.
            if waiting, document.writing > 0 { Self.writer.sync {} }
            return
        }
        let mine = document.current
        let (base, url, title, store, keyring) = (document.saved, document.url, document.title, store, keyring)
        document.isDirty = false
        document.writing += 1
        writesInFlight += 1
        document.lastWrite += 1
        let number = document.lastWrite
        // Converted here, so only Sendable values leave the write queue.
        let work: @Sendable () throws -> WriteResult = {
            do {
                return try Perf.measure("Write note") {
                    try Self.write(mine, over: base, title: title, at: url, store: store, keyring: keyring)
                }
            } catch {
                throw WriteFailure(message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
        if waiting {
            // Closing, renaming or moving a note: its text must be on disk
            // before the file does, so this one write is awaited.
            do {
                finish(document, number: number, mine: mine, wrote: try Self.writer.sync(execute: work))
            } catch {
                failed(document, error: error)
            }
        } else {
            // Queued now, not from a task run later: a write asked for
            // after this one, by `queuedWrite` say, lands after it.
            Self.writer.async {
                let result = Result { try work() }
                Task { @MainActor in
                    switch result {
                    case .success(let wrote): self.finish(document, number: number, mine: mine, wrote: wrote)
                    case .failure(let error): self.failed(document, error: error)
                    }
                }
            }
        }
    }

    /// The write did not happen: the edits stay pending and are tried
    /// again a little later, so nothing typed is lost. The error is told
    /// once, not at every try.
    private func failed(_ document: NoteDocument, error: any Error) {
        document.writing -= 1
        document.isDirty = true
        if document.failedWrites == 0 { onEvent?(.failed(error)) }
        unsaved[ObjectIdentifier(document)] = document
        document.retryAfterFailure()
        reloadIfNeeded(document)
        writeEnded()
    }

    private func finish(_ document: NoteDocument, number: Int, mine: Note, wrote: WriteResult) {
        defer { writeEnded() }
        document.writing -= 1
        document.failedWrites = 0
        if !document.isDirty { unsaved[ObjectIdentifier(document)] = nil }
        onEvent?(.wrote(document.url))
        if let copy = wrote.copy { onEvent?(.keptCopy(copy)) }
        if number > document.lastFinishedWrite {
            document.lastFinishedWrite = number
            if !document.isDirty, document.current.hasSameContent(as: mine) {
                document.saved = wrote.written
                if !wrote.written.hasSameContent(as: mine) { document.apply(wrote.written) }
            } else {
                // Typed during the write: the next write merges what is on
                // disk against what was written from.
                document.saved = mine
            }
        }
        let url = document.url
        Task {
            await refresh(file: url)
            await refreshRecent()
        }
        reloadIfNeeded(document)
    }

    private func reloadIfNeeded(_ document: NoteDocument) {
        guard document.writing == 0, document.needsReload else { return }
        document.needsReload = false
        Task { await reload(document) }
    }

    // MARK: Files

    /// The key of a note in a locked base, sealed whole with the base's.
    nonisolated static func baseKey(of url: URL, keyring: Keyring) throws -> (id: String, key: VaultKey) {
        guard let lock = BaseLock.read(at: url.deletingLastPathComponent()), let key = keyring.key(for: lock.key.id) else {
            throw LockError.locked
        }
        return (lock.key.id, key)
    }

    /// Reads a note, its text in clear when it is locked and its key is
    /// unlocked, still sealed otherwise.
    public nonisolated static func readNote(at url: URL, store: VaultStore, keyring: Keyring) throws -> Note {
        try load(url, store: store, keyring: keyring).note
    }

    /// A note with its title: a note of a locked base keeps its title
    /// inside its sealed file.
    nonisolated static func load(_ url: URL, store: VaultStore, keyring: Keyring) throws -> LoadedNote {
        if url.pathExtension == VaultLayout.lockedNoteExtension {
            let (id, key) = try baseKey(of: url, keyring: keyring)
            let (title, note) = try Locker(store: store, key: key).readNote(at: url)
            return LoadedNote(title: title, note: note, lockID: id)
        }
        let note = try store.readNote(at: url)
        let title = store.title(of: url)
        guard let locked = note.lockedBody else { return LoadedNote(title: title, note: note) }
        if let opened = try note.opened(with: keyring) {
            return LoadedNote(title: title, note: opened, lockID: locked.key.id)
        }
        return LoadedNote(title: title, note: note, lockID: locked.key.id, isSealed: true)
    }

    /// Writes `mine`. When the file changed since `base` was read, the two
    /// versions are merged, or the other one is kept next to it as a copy.
    /// A text sealed on disk is never replaced by one in clear: it is
    /// sealed again with its key, and without its key nothing is written.
    nonisolated static func write(
        _ mine: Note, over base: Note, title: String, at url: URL, store: VaultStore, keyring: Keyring
    ) throws -> WriteResult {
        var result = WriteResult(written: mine)
        if url.pathExtension == VaultLayout.lockedNoteExtension {
            let locker = Locker(store: store, key: try baseKey(of: url, keyring: keyring).key)
            if FileIO.exists(url) {
                let theirs = try locker.readNote(at: url).note
                try merge(&result, theirs: theirs, base: base, title: title, url: url, store: store, keyring: keyring)
            }
            try locker.writeNote(result.written, title: title, at: url)
            return result
        }
        let onDisk = FileIO.exists(url) ? try store.readNote(at: url) : nil
        let locked = onDisk?.lockedBody
        let key = keyring.key(for: locked?.key.id)
        if let onDisk {
            // Theirs as the editor shows it: in clear when the editor's is.
            let theirs = mine.lockedBody == nil ? try onDisk.opened(with: keyring) ?? onDisk : onDisk
            try merge(&result, theirs: theirs, base: base, title: title, url: url, store: store, keyring: keyring)
        }
        var note = result.written
        if let locked, note.lockedBody == nil {
            guard let key else { throw LockError.locked }
            note = try note.sealed(as: locked, key: key)
        }
        // The version on disk, at most every five minutes, before it is
        // written over.
        NoteHistory(store: store).keepVersion(of: url)
        try store.writeNote(note, at: url)
        return result
    }

    /// Merges the version on disk into what is written, or keeps it as a
    /// copy when the two cannot be merged.
    private nonisolated static func merge(
        _ result: inout WriteResult, theirs: Note, base: Note, title: String, url: URL, store: VaultStore, keyring: Keyring
    ) throws {
        guard !theirs.hasSameContent(as: base), !theirs.hasSameContent(as: result.written) else { return }
        if let merged = NoteMerge.merge(base: base, mine: result.written, theirs: theirs) {
            result.written = merged
        } else {
            result.copy = try keepCopy(theirs, title: title, of: url, store: store, keyring: keyring)
        }
    }

    /// Saves the other version of a note next to it, as "Title (Other
    /// Version)", sealed as the note is.
    nonisolated static func keepCopy(_ note: Note, title: String, of url: URL, store: VaultStore, keyring: Keyring) throws -> URL {
        let folder = url.deletingLastPathComponent()
        let copyTitle = L10n.string("\((try? VaultStore.sanitize(title)) ?? L10n.untitled) (Other Version)")
        if url.pathExtension == VaultLayout.lockedNoteExtension {
            let locker = Locker(store: store, key: try baseKey(of: url, keyring: keyring).key)
            let copy = locker.newLockedURL(in: folder)
            try locker.writeNote(note, title: copyTitle, at: copy)
            return copy
        }
        var copyNote = note
        if note.lockedBody == nil, let locked = try store.readNote(at: url).lockedBody {
            guard let key = keyring.key(for: locked.key.id) else { throw LockError.locked }
            copyNote = try note.sealed(as: locked, key: key)
        }
        let copy = store.uniqueFileURL(in: folder, title: copyTitle, extension: "md")
        try store.writeNote(copyNote, at: copy)
        return copy
    }
}
