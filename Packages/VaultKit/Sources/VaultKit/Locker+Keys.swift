import Foundation

/// A note, file or base just locked, with its key: the app keeps the key, so it stays open until it is
/// locked again.
public struct Unlocked: Sendable {
    public var url: URL
    public var id: String
    public var key: VaultKey
    /// Files in clear that should have been removed once sealed and could
    /// not be, relative to the vault: the app tells the user, since they
    /// still show what the lock was meant to hide.
    public var leftInClear: [String] = []
    /// Images the note's text shows that stay in clear on purpose, since
    /// other notes of its base show them too (or may, a locked one that
    /// can't be read): sealing them would take them away from those notes.
    /// Relative to the vault; the app tells the user.
    public var sharedInClear: [String] = []

    /// Throws when a file in clear was left behind, or an image shared with
    /// other notes stays readable, once the caller has shown the item as
    /// locked.
    public func checkNothingLeftInClear() throws {
        if !leftInClear.isEmpty { throw LockError.leftInClear(leftInClear) }
        if !sharedInClear.isEmpty { throw LockError.sharedInClear(sharedInClear) }
    }
}

// Locking one by one: what needs the vault key. The key a note, file or
// base gets is sealed with the vault key next to it; everything else uses
// only that key.
extension Locker {
    /// The key of a locked note, file or base, opened with the vault key.
    public func open(_ wrapped: WrappedKey) throws -> VaultKey {
        try wrapped.open(with: key)
    }

    /// The wrapped key of a locked note, file or base; nil when it is in
    /// clear, or was locked by the first builds.
    public static func wrappedKey(of url: URL, store: VaultStore) throws -> WrappedKey? {
        switch url.pathExtension.lowercased() {
        case "md", "markdown": try store.readNote(at: url).lockedBody?.key
        case VaultLayout.lockedNoteExtension: try LockedFile.key(of: url)
        case VaultLayout.lockedBaseExtension: BaseLock.read(at: url)?.key
        default: nil
        }
    }

    // MARK: Notes and files

    /// Locks a note, PDF or image under a key of its own. A note keeps its
    /// file, title, properties and cover, and its text, with the images
    /// only its text shows, is sealed. A PDF or image becomes
    /// `Name.pdf.locked`.
    @discardableResult
    public func lockItem(at url: URL) throws -> Unlocked {
        if ItemKind.isNote(url) { return try lockNote(at: url) }
        return try lockFile(at: url)
    }

    private func lockNote(at url: URL) throws -> Unlocked {
        let note = try store.readNote(at: url)
        if let locked = note.lockedBody {
            return Unlocked(url: url, id: locked.key.id, key: try open(locked.key))
        }
        let (wrapped, itemKey) = try WrappedKey.make(with: key)
        let folder = url.deletingLastPathComponent()
        // The cover and the other images of its properties stay in clear,
        // as the properties do.
        let shown = Self.assetPaths(in: (try? NoteCodec.encode(Note(frontmatter: note.frontmatter))) ?? "")
        // Every image of its text gets a sealed copy in the note, so it
        // keeps it whatever the other notes do.
        let paths = Self.assetPaths(in: note.body)
            .filter { !shown.contains($0) && FileIO.exists(folder.appendingPathComponent($0)) }
            .sorted()
        let sealer = Locker(store: store, key: itemKey)
        var attachments: [String: String] = [:]
        var written: [URL] = []
        do {
            for path in paths {
                let asset = folder.appendingPathComponent(path)
                let sealed = newLockedURL(in: asset.deletingLastPathComponent())
                try sealer.writePayload(LockedPayload(name: path, data: FileIO.read(asset)), to: sealed)
                written.append(sealed)
                attachments[path] = VaultLayout.assetsDirectory + "/" + sealed.lastPathComponent
            }
            var locked = note
            locked.body = try LockedBody.seal(
                .init(body: note.body, attachments: attachments.isEmpty ? nil : attachments), key: itemKey, wrapped: wrapped
            ).text
            try store.writeNote(locked, at: url)
        } catch {
            for file in written { try? FileIO.remove(file) }
            throw error
        }
        // Its past versions hold the text in clear.
        NoteHistory(store: store).seal(url, as: wrapped, key: itemKey, vaultKey: key)
        // The image in clear goes only once no other note needs it: each
        // locked one holds its own copy, and none can't be read.
        let needed = clearCopyNeeded(besides: url)
        var left: [String] = []
        var shared: [String] = []
        for path in paths {
            let asset = folder.appendingPathComponent(path)
            guard let needed, !needed.contains(path) else {
                shared.append(store.relativePath(of: asset))
                continue
            }
            do { try FileIO.remove(asset) } catch { left.append(store.relativePath(of: asset)) }
        }
        return Unlocked(url: url, id: wrapped.id, key: itemKey, leftInClear: left, sharedInClear: shared)
    }

    private func lockFile(at url: URL) throws -> Unlocked {
        let (wrapped, itemKey) = try WrappedKey.make(with: key)
        let payload = LockedPayload(name: url.lastPathComponent, data: try FileIO.read(url))
        let sealed = try itemKey.seal(JSONEncoder().encode(payload))
        let destination = Self.lockedFileURL(for: url.lastPathComponent, in: url.deletingLastPathComponent())
        try FileIO.write(LockedFile.make(key: wrapped, sealed: sealed), to: destination)
        // Its values, in `base.json`, stay in clear with its name.
        store.moveFileMeta(from: url, to: destination)
        try FileIO.remove(url)
        return Unlocked(url: destination, id: wrapped.id, key: itemKey)
    }

    /// Puts a locked note's text, and its sealed images, back in clear for
    /// good. Made with the note's key.
    public func unlockNote(at url: URL) throws {
        var note = try store.readNote(at: url)
        guard let locked = note.lockedBody else { return }
        let content = try locked.open(with: key)
        var text = Data(content.body.utf8)
        var sealed: [URL] = []
        if let attachments = content.attachments {
            (text, sealed) = try restore(attachments, in: url.deletingLastPathComponent(), note: text)
        }
        note.body = String(decoding: text, as: UTF8.self)
        try store.writeNote(note, at: url)
        NoteHistory(store: store).open(url, id: locked.key.id, key: key)
        for file in sealed { try? FileIO.remove(file) }
    }

    /// A free `Name.pdf.locked` in `folder`.
    static func lockedFileURL(for name: String, in folder: URL) -> URL {
        let name = name as NSString
        let (stem, ext) = (name.deletingPathExtension, name.pathExtension)
        let locked = VaultLayout.lockedNoteExtension
        var candidate = folder.appendingPathComponent("\(stem).\(ext).\(locked)")
        var counter = 2
        while FileIO.exists(candidate) {
            candidate = folder.appendingPathComponent("\(stem) \(counter).\(ext).\(locked)")
            counter += 1
        }
        return candidate
    }

    /// Renames a PDF or image locked on its own. Returns its new URL.
    public static func renameLockedFile(at url: URL, to title: String) throws -> URL {
        let clean = try VaultStore.sanitize(title)
        let ext = url.deletingPathExtension().pathExtension
        guard url.lastPathComponent != "\(clean).\(ext).\(VaultLayout.lockedNoteExtension)" else { return url }
        let destination = lockedFileURL(for: "\(clean).\(ext)", in: url.deletingLastPathComponent())
        try FileIO.move(url, to: destination)
        VaultStore.moveFileMeta(from: url, to: destination)
        return destination
    }

    // MARK: Bases

    /// Locks a whole base under a key of its own, as `Name.lockedbase/`:
    /// its name, icon and color show while it is locked, and its settings,
    /// notes and files are sealed. Notes locked on their own in it are
    /// sealed with the base's key instead, so the base unlocks in one go.
    @discardableResult
    public func lockBase(at base: URL) throws -> Unlocked {
        try lockBase(at: base, removing: { try FileIO.remove($0) })
    }

    /// `remove` takes the clear base away once the locked one is in place;
    /// tests make it fail.
    func lockBase(at base: URL, removing remove: (URL) throws -> Void) throws -> Unlocked {
        var config = try store.baseConfig(at: base)
        // A PDF or image locked on its own goes back to its clear name in
        // the base: its values follow it.
        for (name, meta) in config.files where name.hasSuffix("." + VaultLayout.lockedNoteExtension)
            && LockedFile.hasClearName(base.appendingPathComponent(name)) {
            config.files[name] = nil
            config.files[(name as NSString).deletingPathExtension] = meta
        }
        let (wrapped, baseKey) = try WrappedKey.make(with: key)
        let destination = Self.lockedBaseURL(named: base.lastPathComponent, in: base.deletingLastPathComponent())
        let sealer = Locker(store: store, key: baseKey)
        var notes: [(note: URL, sealed: String)] = []
        // Sealed out of sight, then put in the base's place in one move: the
        // app never sees a second base, and the base stays as it was until
        // every file is sealed.
        Self.removeLeftovers(in: store.root)
        let staging = try Self.makeStaging(in: store.root)
        do {
            let before = try Self.stamps(in: base)
            try BaseLock(key: wrapped, icon: config.icon, color: config.color).write(to: staging)
            try sealer.writeHeader(LockedBaseHeader(name: base.lastPathComponent, config: config), in: staging)
            let extras = staging.appendingPathComponent(Self.extrasDirectory, isDirectory: true)
            /// Seals a file with the dates of the one it comes from, so
            /// locking changes none of them. Returns its name.
            @discardableResult
            func seal(_ payload: LockedPayload, in folder: URL, from source: URL) throws -> String {
                try FileIO.createDirectory(folder)
                let url = sealer.newLockedURL(in: folder)
                try sealer.writePayload(payload, to: url)
                FileIO.copyDates(from: source, to: url)
                return url.lastPathComponent
            }
            let basePath = base.standardizedFileURL.path
            let files = try Self.files(in: base).map { ($0, String($0.path.dropFirst(basePath.count + 1))) }
            // The images that notes locked on their own kept sealed, as
            // their paths in the base: they come back as the base's files.
            var taken: Set<String> = []
            for (file, relative) in files where !relative.contains("/") && relative != VaultLayout.baseConfigFile {
                let ext = file.pathExtension.lowercased()
                if ext == "md" || ext == "markdown" {
                    var data = try FileIO.read(file)
                    var note = NoteCodec.decode(String(decoding: data, as: UTF8.self))
                    if let locked = note.lockedBody {
                        let noteKey = try open(locked.key)
                        let content = try locked.open(with: noteKey)
                        for (path, sealedPath) in content.attachments ?? [:] {
                            let imageFile = base.appendingPathComponent(sealedPath)
                            let image = try Locker(store: store, key: noteKey).readPayload(at: imageFile)
                            try seal(LockedPayload(name: path, data: image.data), in: extras, from: imageFile)
                            taken.insert(sealedPath)
                        }
                        note.body = content.body
                        data = Data(try NoteCodec.encode(note).utf8)
                    }
                    let sealed = try seal(LockedPayload(name: relative, data: data), in: staging, from: file)
                    notes.append((file, sealed))
                } else if ext == VaultLayout.lockedNoteExtension {
                    var payload: LockedPayload
                    if let fileKey = try LockedFile.key(of: file) {
                        payload = try Locker(store: store, key: open(fileKey)).readPayload(at: file)
                        payload.name = file.deletingPathExtension().lastPathComponent
                    } else {
                        payload = try readPayload(at: file)
                        for (path, sealedPath) in payload.attachments ?? [:] {
                            let imageFile = base.appendingPathComponent(sealedPath)
                            let image = try readPayload(at: imageFile)
                            try seal(LockedPayload(name: path, data: image.data), in: extras, from: imageFile)
                            taken.insert(sealedPath)
                        }
                        payload.attachments = nil
                    }
                    try seal(payload, in: staging, from: file)
                } else if !relative.hasPrefix("."), ItemKind(fileExtension: ext) != nil {
                    try seal(LockedPayload(name: relative, data: FileIO.read(file)), in: staging, from: file)
                } else {
                    try seal(LockedPayload(name: relative, data: FileIO.read(file)), in: extras, from: file)
                }
            }
            for (file, relative) in files where relative.contains("/") && !taken.contains(relative) {
                try seal(LockedPayload(name: relative, data: FileIO.read(file)), in: extras, from: file)
            }
            try Self.checkUnchanged(base, named: base.lastPathComponent, since: before)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        let leftover = try Self.put(staging, at: destination, replacing: base, root: store.root, removing: remove)
        // Their past versions hold them in clear.
        let history = NoteHistory(store: store)
        for (note, sealed) in notes {
            history.seal(note, inLockedBase: wrapped.id, as: sealed, key: baseKey, vaultKey: key)
        }
        try store.baseRenamed(base.lastPathComponent, to: destination.lastPathComponent)
        // The base is locked, but its clear copy is still on the disk, hidden:
        // said rather than kept quiet.
        if let leftover { throw LockError.baseLeftInClear(leftover.path) }
        return Unlocked(url: destination, id: wrapped.id, key: baseKey)
    }

    /// A free `Name.lockedbase` in `folder`.
    static func lockedBaseURL(named name: String, in folder: URL) -> URL {
        let ext = VaultLayout.lockedBaseExtension
        var candidate = folder.appendingPathComponent("\(name).\(ext)", isDirectory: true)
        var counter = 2
        while FileIO.exists(candidate) {
            candidate = folder.appendingPathComponent("\(name) \(counter).\(ext)", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    /// Renames a locked base, whose name is its folder's. Returns its new
    /// URL.
    public static func renameLockedBase(at url: URL, to name: String, store: VaultStore) throws -> URL {
        let clean = try VaultStore.sanitize(name)
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent("\(clean).\(VaultLayout.lockedBaseExtension)", isDirectory: true)
        guard destination.lastPathComponent != url.lastPathComponent else { return url }
        guard !FileIO.exists(destination) else { throw VaultError.alreadyExists(clean) }
        try FileIO.move(url, to: destination)
        try store.baseRenamed(url.lastPathComponent, to: destination.lastPathComponent)
        return destination
    }
}
