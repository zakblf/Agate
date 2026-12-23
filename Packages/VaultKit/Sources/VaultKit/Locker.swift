import Foundation

/// What a sealed file holds: the item's real name and its bytes. Both are
/// encrypted, so the file on disk shows only a random name.
struct LockedPayload: Codable, Sendable {
    /// File name of an item, or a path relative to the base for the other
    /// files of a locked base.
    var name: String
    var data: Data
    /// For a locked note: the images of its base's `.assets/` that no other
    /// note uses, each sealed in a file of its own there. Keys are the paths
    /// the note uses (`.assets/dune.jpg`), values the sealed files' paths.
    var attachments: [String: String]? = nil
}

/// The first file of a locked base: its real name and its `base.json`.
struct LockedBaseHeader: Codable, Sendable {
    var name: String
    var config: BaseConfig
}

/// Locks and unlocks notes and bases.
///
/// With the vault key, it locks a note, file or base under a key of its
/// own (`LockFormats.swift`), opens that key, and converts what the first
/// builds locked with the vault key itself. With the key of a locked base,
/// it reads and writes the base's sealed files.
///
/// A locked note keeps its file, its text sealed in it. A locked PDF or
/// image is `Name.pdf.locked`. A locked base is `Name.lockedbase/` holding
/// `lock.json` (its icon, color and key), `base.sealed` (its settings), one
/// `<random>.locked` per item, and its other files in `.sealed/`. The
/// images in `.assets/` that only a locked note's text shows are sealed
/// there too, so none stays in clear. The first builds named a locked note
/// `<random>.locked` and a locked base `<random>.lockedbase/`, all of them
/// sealed with the vault key.
/// Decrypted content only ever lives in memory: nothing in clear is written
/// to disk or to the search index while an item stays locked.
public struct Locker: Sendable {
    public let store: VaultStore
    public let key: VaultKey

    public init(store: VaultStore, key: VaultKey) {
        self.store = store
        self.key = key
    }

    static let headerName = "base.sealed"
    static let extrasDirectory = ".sealed"

    // MARK: Setting up

    /// Turns encryption on for the vault: makes a new key and records a
    /// check of it in `vault.json`. The caller keeps the key in the keychain
    /// and shows its recovery words once. Refused once a key exists, set up
    /// on another device maybe: a second one would lock out the first.
    public static func setUp(in store: VaultStore) throws -> VaultKey {
        var config = try store.vaultConfig()
        guard config.keyCheck == nil else { throw LockError.alreadySetUp }
        let key = VaultKey()
        config.id = config.id ?? UUID().uuidString
        config.keyCheck = try key.makeCheck()
        try store.saveVaultConfig(config)
        return key
    }

    /// Whether `key` is this vault's key, for a recovery key typed on a new
    /// device.
    public static func verify(_ key: VaultKey, in store: VaultStore) throws -> Bool {
        let config = try store.vaultConfig()
        guard let check = config.keyCheck else { throw LockError.notSetUp }
        return key.matches(check: check)
    }

    // MARK: Sealed files

    func readPayload(at url: URL) throws -> LockedPayload {
        var sealed = try FileIO.read(url)
        if sealed.prefix(LockedFile.magic.count) == LockedFile.magic {
            sealed = try LockedFile.sealedPart(of: sealed, name: url.lastPathComponent)
        }
        let data = try key.unseal(sealed, name: url.lastPathComponent)
        do {
            return try JSONDecoder().decode(LockedPayload.self, from: data)
        } catch {
            throw LockError.damaged(url.lastPathComponent)
        }
    }

    func writePayload(_ payload: LockedPayload, to url: URL) throws {
        try FileIO.write(key.seal(JSONEncoder().encode(payload)), to: url)
    }

    func newLockedURL(in folder: URL, extension ext: String = VaultLayout.lockedNoteExtension) -> URL {
        while true {
            let name = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
            let url = folder.appendingPathComponent(String(name)).appendingPathExtension(ext)
            if !FileIO.exists(url) { return url }
        }
    }

    // MARK: Items

    /// Adds a copy of a note, PDF or image from elsewhere, sealed from the
    /// start: its clear bytes are never written in `folder`. Returns its
    /// URL.
    @discardableResult
    public func addItem(_ data: Data, named name: String, inFolder folder: URL) throws -> URL {
        let url = newLockedURL(in: folder)
        try writePayload(LockedPayload(name: name, data: data), to: url)
        return url
    }

    /// Decrypts a locked item back to a normal file under its real name,
    /// and its sealed images back into `.assets/`.
    @discardableResult
    public func unlockItem(at url: URL) throws -> URL {
        let payload = try readPayload(at: url)
        let folder = url.deletingLastPathComponent()
        // A file locked on its own keeps the name it was renamed to.
        let fileName = LockedFile.hasClearName(url) ? url.deletingPathExtension().lastPathComponent : payload.name
        let name = (fileName as NSString).lastPathComponent as NSString
        let destination = store.uniqueFileURL(
            in: folder, title: name.deletingPathExtension, extension: name.pathExtension)
        var data = payload.data
        var sealed: [URL] = []
        if let attachments = payload.attachments {
            (data, sealed) = try restore(attachments, in: folder, note: data)
        }
        try FileIO.write(data, to: destination)
        try FileIO.remove(url)
        // A PDF or image keeps its values, under its name in clear.
        store.moveFileMeta(from: url, to: destination)
        for file in sealed { try? FileIO.remove(file) }
        return destination
    }

    // MARK: Images of locked notes

    /// The `.assets/` images in a note's text, as paths from its base:
    /// Markdown images, links and Image field values alike.
    static func assetPaths(in text: String) -> Set<String> {
        let prefix = VaultLayout.assetsDirectory + "/"
        var paths: Set<String> = []
        var rest = text[...]
        while let found = rest.range(of: prefix) {
            let tail = rest[found.upperBound...]
            let end = tail.firstIndex(where: { ")]|\n\r\"'<>".contains($0) }) ?? tail.endIndex
            rest = tail[end...]
            // `Other/.assets/x.png` belongs to another folder.
            if found.lowerBound > text.startIndex, text[text.index(before: found.lowerBound)] == "/" { continue }
            let raw = tail[..<end].trimmingCharacters(in: .whitespaces)
            let name = raw.removingPercentEncoding ?? raw
            if !name.isEmpty, !name.contains("/") { paths.insert(prefix + name) }
        }
        return paths
    }

    /// The `.assets/` images of `note`'s base that another of its notes,
    /// or `base.json`, still needs in clear: shown by a note in clear, by
    /// the properties of a locked one (they stay in clear), or by a locked
    /// note's text that holds no sealed copy of its own. Made with the
    /// vault key, which opens the other locked notes. Nil when one of them
    /// can't be read: nothing is then known to be free, so nothing in
    /// clear is removed.
    func clearCopyNeeded(besides note: URL) -> Set<String>? {
        let folder = note.deletingLastPathComponent()
        guard let others = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }
        var needed: Set<String> = []
        for other in others where other.standardizedFileURL != note.standardizedFileURL {
            // A file iCloud has not downloaded yet can't be read: unless it
            // is clearly a PDF or an image, it may show the image.
            if let real = VaultSync.realURL(forPlaceholder: other) {
                let kind = ItemKind(fileExtension: real.pathExtension)
                if kind == .pdf || kind == .image { continue }
                return nil
            }
            switch other.pathExtension.lowercased() {
            case "md", "markdown", "json":
                guard let data = try? FileIO.read(other) else { return nil }
                let text = String(decoding: data, as: UTF8.self)
                // In clear: the whole text; a locked note's properties.
                needed.formUnion(Self.assetPaths(in: text))
                if other.pathExtension.lowercased() != "json", let locked = NoteCodec.decode(text).lockedBody {
                    guard let content = try? locked.open(with: open(locked.key)) else { return nil }
                    let copies = Set(content.attachments.map { Array($0.keys) } ?? [])
                    needed.formUnion(Self.assetPaths(in: content.body).subtracting(copies))
                }
            case VaultLayout.lockedNoteExtension:
                // A PDF or image locked on its own shows no image.
                let inner = other.deletingPathExtension().pathExtension.lowercased()
                if !inner.isEmpty, inner != "md", inner != "markdown" { continue }
                // A note locked by the first builds, under the vault key.
                guard let payload = try? readPayload(at: other) else { return nil }
                guard payload.name.lowercased().hasSuffix(".md") else { continue }
                let copies = Set(payload.attachments.map { Array($0.keys) } ?? [])
                needed.formUnion(Self.assetPaths(in: String(decoding: payload.data, as: UTF8.self)).subtracting(copies))
            default:
                continue
            }
        }
        return needed
    }

    /// Writes a locked note's sealed images back into `.assets/` under
    /// `folder`. An image whose name was taken meanwhile gets a free one,
    /// and the note's text follows. Returns the text and the sealed files,
    /// for the caller to remove once the note is written.
    func restore(_ attachments: [String: String], in folder: URL, note: Data) throws -> (Data, [URL]) {
        var text = String(decoding: note, as: UTF8.self)
        var sealed: [URL] = []
        for (path, sealedPath) in attachments.sorted(by: { $0.key < $1.key }) {
            guard var file = Self.contained(sealedPath, in: folder), var target = Self.contained(path, in: folder) else {
                throw LockError.damaged(path)
            }
            if !FileIO.exists(file) {
                // A note moved to another base left its images in the old one.
                guard let elsewhere = sealedAsset(named: (sealedPath as NSString).lastPathComponent) else { continue }
                file = elsewhere
            }
            let payload = try readPayload(at: file)
            // Kept in clear for other notes, or written back by one of them
            // unlocked first: the same image, used as it is.
            if FileIO.exists(target), (try? FileIO.read(target)) == payload.data {
                sealed.append(file)
                continue
            }
            if FileIO.exists(target) {
                let name = (path as NSString).lastPathComponent as NSString
                target = store.uniqueFileURL(
                    in: target.deletingLastPathComponent(), title: name.deletingPathExtension, extension: name.pathExtension)
                let newPath = VaultLayout.assetsDirectory + "/" + target.lastPathComponent
                for (old, new) in [(Self.encoded(path), Self.encoded(newPath)), (path, newPath)] where old != new {
                    text = text.replacingOccurrences(of: old, with: new)
                }
            }
            try FileIO.createDirectory(target.deletingLastPathComponent())
            try FileIO.write(payload.data, to: target)
            sealed.append(file)
        }
        return (Data(text.utf8), sealed)
    }

    /// Where a path read from a sealed file leads under `folder`; nil when
    /// it would lead out of it. Only a key of the vault seals such a path,
    /// but a damaged or forged one must not write anywhere else.
    static func contained(_ relative: String, in folder: URL) -> URL? {
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        return folder.appendingPathComponent(relative)
    }

    /// A sealed image in the `.assets/` folder of any base of the vault.
    func sealedAsset(named name: String) -> URL? {
        for base in (try? FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil)) ?? [] {
            let file = base.appendingPathComponent(VaultLayout.assetsDirectory).appendingPathComponent(name)
            if FileIO.exists(file) { return file }
        }
        return nil
    }

    private static func encoded(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    }

    /// The real name and bytes of a locked item, for a preview.
    public func contents(of url: URL) throws -> (name: String, data: Data) {
        let payload = try readPayload(at: url)
        return (payload.name, payload.data)
    }

    public func readNote(at url: URL) throws -> (title: String, note: Note) {
        let payload = try readPayload(at: url)
        let title = (payload.name as NSString).deletingPathExtension
        return (title, NoteCodec.decode(String(decoding: payload.data, as: UTF8.self)))
    }

    public func writeNote(_ note: Note, title: String, at url: URL) throws {
        let clean = (try? VaultStore.sanitize(title)) ?? L10n.untitled
        let text = try NoteCodec.encode(note)
        // Keep the note's sealed images.
        let attachments = FileIO.exists(url) ? (try? readPayload(at: url))?.attachments : nil
        try writePayload(LockedPayload(name: clean + ".md", data: Data(text.utf8), attachments: attachments), to: url)
    }

    /// Renames a locked item. The file keeps its random name.
    public func renameItem(at url: URL, to title: String) throws {
        var payload = try readPayload(at: url)
        let ext = (payload.name as NSString).pathExtension
        let clean = try VaultStore.sanitize(title)
        payload.name = ext.isEmpty ? clean : clean + "." + ext
        try writePayload(payload, to: url)
    }

    public func updateProperties(at url: URL, _ change: (inout Frontmatter) -> Void) throws {
        let (title, note) = try readNote(at: url)
        var updated = note
        change(&updated.frontmatter)
        try writeNote(updated, title: title, at: url)
    }

    /// A new locked note in a locked base, or a locked note in a normal base.
    @discardableResult
    public func createNote(
        inFolder folder: URL, title: String = L10n.untitled, properties: [Property] = [],
        template: String?, now: Date = Date()
    ) throws -> URL {
        let clean = (try? VaultStore.sanitize(title)) ?? L10n.untitled
        let note = VaultStore.newNote(title: clean, template: template, properties: properties, now: now)
        let url = newLockedURL(in: folder)
        try writeNote(note, title: clean, at: url)
        return url
    }

    /// The decrypted item for a locked file, as the views show it. Its
    /// `url` stays the locked file; `isLocked` tells the app to read and
    /// write it through the locker.
    public func item(for file: VaultStore.ItemFile) throws -> BaseItem {
        let payload = try readPayload(at: file.url)
        let name = payload.name as NSString
        let kind = ItemKind(fileExtension: name.pathExtension) ?? .note
        var item = BaseItem(
            id: store.relativePath(of: file.url), url: file.url, title: name.deletingPathExtension,
            kind: kind == .locked ? .note : kind, modified: file.modified, created: file.created,
            tags: [], excerpt: "", properties: Frontmatter())
        if item.kind == .note {
            let note = NoteCodec.decode(String(decoding: payload.data, as: UTF8.self))
            item.properties = note.frontmatter
            item.tags = note.tags
            item.excerpt = Excerpt.make(from: note.body)
            if let created = note.created { item.created = created }
        }
        return item
    }

    // MARK: Bases

    /// Decrypts a locked base back to a normal base folder. Returns its URL.
    ///
    /// The notes are decrypted out of sight, in a hidden folder at the
    /// vault's root, which then takes the locked base's place in one move:
    /// the app never sees a second base or a half-filled one, and the
    /// locked base stays whole until every note is written.
    @discardableResult
    public func unlockBase(at lockedBase: URL) throws -> URL {
        let header = try header(ofLockedBase: lockedBase)
        let parent = lockedBase.deletingLastPathComponent()
        // A base locked one by one may have been renamed since: its name is
        // its folder's.
        let lock = BaseLock.read(at: lockedBase)
        let name = lock != nil ? BaseLock.name(of: lockedBase) : header.name
        var destination = parent.appendingPathComponent(name, isDirectory: true)
        var counter = 2
        while FileIO.exists(destination) {
            destination = parent.appendingPathComponent("\(name) \(counter)", isDirectory: true)
            counter += 1
        }
        Self.removeLeftovers(in: store.root)
        let staging = try Self.makeStaging(in: store.root)
        let sealedElsewhere: [URL]
        let notes: [(sealed: String, name: String)]
        do {
            let before = try Self.stamps(in: lockedBase)
            (sealedElsewhere, notes) = try decrypt(lockedBase, header: header, into: staging)
            try Self.checkUnchanged(lockedBase, named: name, since: before)
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
        // A sealed copy that could not be removed yet is harmless: it goes
        // as a leftover.
        _ = try Self.put(staging, at: destination, replacing: lockedBase, root: store.root)
        if let id = lock?.key.id {
            let history = NoteHistory(store: store)
            for (sealed, name) in notes {
                history.open(inLockedBase: id, file: sealed, key: key, to: destination.appendingPathComponent(name))
            }
        }
        try store.baseRenamed(lockedBase.lastPathComponent, to: destination.lastPathComponent)
        // Images a note had sealed in another base, back in clear in this one.
        for file in sealedElsewhere { try? FileIO.remove(file) }
        return destination
    }

    /// Writes a locked base's settings and files, decrypted, in `folder`,
    /// each file with the dates of the sealed one. A note or file dropped in
    /// clear in the locked base comes along as it is. Changes nothing in the
    /// locked base; returns the sealed images found in other bases, for
    /// the caller to remove once the base is in clear, and the name each
    /// sealed note got.
    private func decrypt(_ lockedBase: URL, header: (name: String, config: BaseConfig), into folder: URL) throws
        -> (elsewhere: [URL], notes: [(sealed: String, name: String)]) {
        try store.saveBaseConfig(header.config, at: folder)
        var notes: [(sealed: String, name: String)] = []
        var notesWithImages: [(note: URL, attachments: [String: String], source: URL)] = []
        let lockedPath = lockedBase.standardizedFileURL.path + "/"
        let files = try Self.files(in: lockedBase)
        for file in files where file.pathExtension == VaultLayout.lockedNoteExtension {
            let payload = try readPayload(at: file)
            let relative = payload.name
            guard var target = Self.contained(relative, in: folder) else { throw LockError.damaged(file.lastPathComponent) }
            if !relative.contains("/") {
                let name = relative as NSString
                target = store.uniqueFileURL(in: folder, title: name.deletingPathExtension, extension: name.pathExtension)
                if ItemKind.isNote(target) { notes.append((file.lastPathComponent, target.lastPathComponent)) }
                if let attachments = payload.attachments { notesWithImages.append((target, attachments, file)) }
            } else {
                try FileIO.createDirectory(target.deletingLastPathComponent())
            }
            try FileIO.write(payload.data, to: target)
            Self.copyDates(from: file, to: target)
        }
        for file in files where ItemKind(fileExtension: file.pathExtension).map({ $0 != .locked }) ?? false {
            let place = folder.appendingPathComponent(String(file.path.dropFirst(lockedPath.count)))
            try FileIO.createDirectory(place.deletingLastPathComponent())
            let target = store.uniqueFileURL(
                in: place.deletingLastPathComponent(), title: place.deletingPathExtension().lastPathComponent,
                extension: place.pathExtension)
            try FileIO.write(FileIO.read(file), to: target)
            Self.copyDates(from: file, to: target)
        }
        // A note locked on its own before its base comes back in clear with
        // the rest, so its sealed images do too.
        var elsewhere: [URL] = []
        for (note, attachments, source) in notesWithImages {
            let (text, sealed) = try restore(attachments, in: folder, note: FileIO.read(note))
            try FileIO.write(text, to: note)
            Self.copyDates(from: source, to: note)
            elsewhere += sealed.filter { !$0.standardizedFileURL.path.hasPrefix(lockedPath) }
        }
        return (elsewhere, notes)
    }

    // MARK: Out of sight

    /// The start of the hidden folders where a base is sealed or decrypted
    /// before it takes its place, and where the old one goes to be removed.
    static let stagingPrefix = ".agate-staging-"
    /// Their end. iCloud Drive leaves a folder ending in `.nosync` on the
    /// device: a half-made copy, or after an unlock notes in clear, never
    /// uploads; and a copy another device removes as a leftover never
    /// takes that removal with it once it is renamed to the base's name.
    static let stagingSuffix = ".nosync"

    /// A new hidden folder at the vault's root: the sidebar, the index and
    /// the categories skip hidden folders, so nothing written there shows.
    static func makeStaging(in root: URL) throws -> URL {
        let staging = stagingURL(in: root)
        try FileIO.createDirectory(staging)
        return staging
    }

    private static func stagingURL(in root: URL) -> URL {
        root.appendingPathComponent(stagingPrefix + UUID().uuidString + stagingSuffix, isDirectory: true)
    }

    /// Whether a name is one of these folders': the prefix, a UUID, the suffix.
    static func isStagingName(_ name: String) -> Bool {
        guard name.hasPrefix(stagingPrefix), name.hasSuffix(stagingSuffix) else { return false }
        return UUID(uuidString: String(name.dropFirst(stagingPrefix.count).dropLast(stagingSuffix.count))) != nil
    }

    /// Whether a file's path is inside one of these folders, for the file
    /// watchers to pass over what a lock or an unlock writes there.
    public static func isInStaging(_ path: String) -> Bool {
        path.split(separator: "/").contains { isStagingName(String($0)) }
    }

    /// Removes what a lock or an unlock stopped half way left at the vault's
    /// root: after an unlock, notes in clear. Only our own folders, and only
    /// ones older than a quarter of an hour, so one another device is still
    /// filling stays.
    public static func removeLeftovers(in root: URL, now: Date = Date()) {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey], options: [])) ?? []
        for entry in entries where isStagingName(entry.lastPathComponent) {
            guard let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .creationDateKey]),
                  values.isDirectory == true
            else { continue }
            if let created = values.creationDate, now.timeIntervalSince(created) < 15 * 60 { continue }
            try? FileIO.remove(entry)
        }
    }

    /// Puts a folder made out of sight in place of `old`, as one change
    /// the app sees: the new one takes its name, then the old one leaves
    /// by a rename, instant however many files it has, before it is
    /// removed. Stopped in between, nothing is lost: the new folder is
    /// whole, and the old one is either still there or hidden as a
    /// leftover, removed later. Returns the old one when it could not be
    /// removed now.
    static func put(
        _ staging: URL, at destination: URL, replacing old: URL, root: URL,
        removing remove: (URL) throws -> Void = { try FileIO.remove($0) }
    ) throws -> URL? {
        try FileIO.move(staging, to: destination)
        let discarded = stagingURL(in: root)
        try FileIO.move(old, to: discarded)
        do {
            try remove(discarded)
            return nil
        } catch {
            // Removed meanwhile as a leftover, from another window: gone all the same.
            return FileIO.exists(discarded) ? discarded : nil
        }
    }

    /// Gives `target` the creation and modification dates of `source`.
    static func copyDates(from source: URL, to target: URL) {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: source.path) else { return }
        var dates: [FileAttributeKey: Any] = [:]
        if let created = attributes[.creationDate] { dates[.creationDate] = created }
        if let modified = attributes[.modificationDate] { dates[.modificationDate] = modified }
        try? FileManager.default.setAttributes(dates, ofItemAtPath: target.path)
    }

    /// The real name and settings of a locked base.
    public func header(ofLockedBase url: URL) throws -> (name: String, config: BaseConfig) {
        let headerURL = url.appendingPathComponent(Self.headerName)
        let data = try key.unseal(FileIO.read(headerURL), name: headerURL.lastPathComponent)
        guard let header = try? JSONDecoder().decode(LockedBaseHeader.self, from: data) else {
            throw LockError.damaged(headerURL.lastPathComponent)
        }
        return (header.name, header.config)
    }

    public func saveHeader(name: String, config: BaseConfig, ofLockedBase url: URL) throws {
        try writeHeader(LockedBaseHeader(name: name, config: config), in: url)
        // The icon and color it shows while locked follow.
        if var lock = BaseLock.read(at: url), lock.icon != config.icon || lock.color != config.color {
            lock.icon = config.icon
            lock.color = config.color
            try lock.write(to: url)
        }
    }

    func writeHeader(_ header: LockedBaseHeader, in folder: URL) throws {
        try FileIO.write(key.seal(JSONEncoder().encode(header)), to: folder.appendingPathComponent(Self.headerName))
    }

    /// Every item of a locked base, decrypted in memory, newest first.
    /// With `cache`, only the files changed since they were last decrypted
    /// are decrypted again.
    public func items(inLockedBase url: URL, cache: LockedItems? = nil) throws -> [BaseItem] {
        try store.itemFiles(inBase: url)
            .filter { $0.kind == .locked }
            .map { file in try cache.map { try $0.item(for: file, locker: self) } ?? item(for: file) }
            .sorted { $0.modified > $1.modified }
    }

    /// Every regular file under `folder`, hidden ones included. One iCloud
    /// has not downloaded is listed under its own name, not its
    /// placeholder's: reading it downloads it, or fails. A file or folder
    /// that can't be looked at throws, since what is not listed here is
    /// deleted with the base.
    static func files(in folder: URL) throws -> [URL] {
        guard FileIO.exists(folder) else { return [] }
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [],
            errorHandler: { _, error in
                failure = error
                return false
            })
        else { throw CocoaError(.fileReadUnknown) }
        var files: [URL] = []
        for case let url as URL in enumerator {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            guard let real = VaultSync.realURL(forPlaceholder: url) else {
                files.append(url.standardizedFileURL)
                continue
            }
            if !FileIO.exists(real) { files.append(real.standardizedFileURL) }
        }
        if let failure { throw failure }
        return files
    }

    /// A file's size and last change, to tell whether another app or
    /// device wrote it since.
    struct Stamp: Equatable {
        var size: Int?
        var modified: Date?
    }

    /// The state of every file under `folder`, by path, once they are all
    /// on this device. Compared before a base is replaced: one changed
    /// while it was sealed or decrypted would take the change with it.
    static func stamps(in folder: URL) throws -> [String: Stamp] {
        var stamps: [String: Stamp] = [:]
        for file in try files(in: folder) where file.lastPathComponent != ".DS_Store" {
            if !FileIO.exists(file) { _ = try FileIO.read(file) }
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            stamps[file.path] = Stamp(size: attributes[.size] as? Int, modified: attributes[.modificationDate] as? Date)
        }
        return stamps
    }

    /// Throws when a file of `base` changed since `stamps` were taken.
    static func checkUnchanged(_ base: URL, named name: String, since stamps: [String: Stamp]) throws {
        guard try Self.stamps(in: base) == stamps else { throw LockError.changedMeanwhile(name) }
    }
}
