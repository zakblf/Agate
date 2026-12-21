import Foundation

/// A note's past versions and the copies left by conflicts, as an open
/// note shows them.
extension VaultSession {
    public var history: NoteHistory { NoteHistory(store: store) }

    /// The versions kept of an open note, the newest first. A note of a
    /// locked base shows none: they come back as its lock is removed.
    public func versions(of document: NoteDocument) -> [NoteVersion] {
        guard !document.isLocked else { return [] }
        return history.versions(of: document.url)
    }

    /// A version as the editor shows it: its text opened when it was
    /// sealed; nil when its key is locked or the version can't be read.
    public func readable(_ version: NoteVersion) -> Note? {
        guard let note = try? history.note(of: version) else { return nil }
        return (try? note.opened(with: keyring)) ?? nil
    }

    /// Puts a version back in the note. The note as it is now is kept in
    /// the history first, so a restore can be undone by restoring again.
    @discardableResult
    public func restore(_ version: NoteVersion, into document: NoteDocument) -> Bool {
        guard let note = readable(version) else { return false }
        document.flush()
        history.keepVersion(of: document.url, force: true)
        document.replace(with: note)
        return true
    }

    // MARK: Conflicts

    /// The copies kept next to an open note by conflicts, the newest first.
    public func conflictCopies(of document: NoteDocument) -> [URL] {
        guard !document.isLocked else { return [] }
        return NoteConflict.copies(of: document.url, store: store)
    }

    /// A copy as the editor shows it, its text opened when it is sealed.
    public func readableCopy(_ url: URL) -> Note? {
        guard let note = try? store.readNote(at: url) else { return nil }
        return (try? note.opened(with: keyring)) ?? nil
    }

    /// Ends a conflict: the note takes `merged`, and the copy goes to the
    /// Trash. The note as it was is kept in the history first.
    public func resolveConflict(of document: NoteDocument, copy: URL, with merged: Note) throws {
        document.flush()
        history.keepVersion(of: document.url, force: true)
        if !document.current.hasSameContent(as: merged) {
            document.replace(with: merged)
            document.flush()
        }
        try store.moveToTrash(copy)
    }
}

extension NoteDocument {
    /// Takes a whole other version, properties and text, as an edit.
    func replace(with other: Note) {
        apply(other)
        isDirty = true
        save()
    }
}
