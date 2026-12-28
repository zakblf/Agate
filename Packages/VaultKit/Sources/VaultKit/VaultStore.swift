import Foundation

/// File operations on one vault. It holds no cached state: every call reads
/// the disk, so it always reflects changes made by other apps or devices.
public final class VaultStore: Sendable {
    public let root: URL
    /// The root's path with its last slash, for `relativePath(of:)`.
    private let rootPrefix: String

    /// Opens an existing folder as a vault, adding `.agate/vault.json` if the
    /// folder does not have one yet (an Obsidian vault, for example).
    public init(root: URL) throws {
        let root = root.standardizedFileURL
        guard FileIO.isDirectory(root) else { throw VaultError.notADirectory(root.path) }
        self.root = root
        rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        // One iCloud has not downloaded yet is not missing: an empty one
        // written here would take its place, and the vault's key check.
        if !FileIO.exists(vaultConfigURL), !FileIO.exists(vaultConfigPlaceholder) {
            try saveVaultConfig(VaultConfig())
        }
    }

    /// Creates a new, empty vault folder at `url`: no base until the user
    /// makes one.
    @discardableResult
    public static func create(at url: URL) throws -> VaultStore {
        if FileIO.exists(url) {
            let contents = try FileManager.default.contentsOfDirectory(atPath: url.path)
            if contents.contains(where: { !$0.hasPrefix(".") }) {
                throw VaultError.alreadyExists(url.lastPathComponent)
            }
        }
        try FileIO.createDirectory(url)
        return try VaultStore(root: url)
    }

    public var name: String { root.lastPathComponent }

    public var vaultConfigURL: URL {
        root.appendingPathComponent(VaultLayout.configDirectory).appendingPathComponent(VaultLayout.vaultConfigFile)
    }

    var oldTrashURL: URL { root.appendingPathComponent(VaultLayout.oldTrashDirectory) }

    // MARK: Paths

    /// The path from the root, which tells an item or a base from the
    /// others; empty for the root itself, the place of the notes in no base.
    public func relativePath(of url: URL) -> String {
        // One of the two reached through /private (/var is /private/var),
        // compared by name: a note moved away is no longer there to resolve.
        func unprivate(_ path: String) -> String {
            path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
        }
        let base = unprivate(rootPrefix)
        func relative(_ path: String) -> String? {
            path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path + "/" == base ? "" : nil
        }
        // Nothing to standardize: no lookup on the disk.
        let path = unprivate(url.path)
        if Self.standardized(path) != nil, let found = relative(path) { return found }
        let full = url.standardizedFileURL.path
        return relative(unprivate(full)) ?? full
    }

    /// The path as `standardizedFileURL` gives it, when that is the path
    /// itself: nothing to take out, and no `/private` it would look up on
    /// the disk. A stat a file cost a third of the index's check of the
    /// vault. Nil for the others.
    static func standardized(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.hasPrefix("/private/"), !path.hasPrefix("/var/automount") else { return nil }
        // One pass over the bytes: no empty, `.` or `..` component, which
        // would leave `//`, `/./`, `/../` or a last slash. Six `contains`
        // were most of the vault's check against the index.
        var (length, dots) = (0, 0)
        func isPlain() -> Bool { length > 0 && !(dots == length && length <= 2) }
        for byte in path.utf8.dropFirst() {
            if byte == UInt8(ascii: "/") {
                guard isPlain() else { return nil }
                (length, dots) = (0, 0)
            } else {
                length += 1
                if byte == UInt8(ascii: ".") { dots += 1 }
            }
        }
        return isPlain() ? path : nil
    }

    /// A file's URL, without asking the disk whether it is a folder as
    /// `appendingPathComponent` does: a third of reading the index.
    public func fileURL(forRelativePath path: String) -> URL {
        root.appending(path: path, directoryHint: .notDirectory)
    }

    public func url(forRelativePath path: String) -> URL {
        root.appendingPathComponent(path)
    }

    // MARK: Vault config

    /// iCloud shows a `vault.json` not downloaded yet as this file.
    var vaultConfigPlaceholder: URL {
        vaultConfigURL.deletingLastPathComponent().appendingPathComponent("." + VaultLayout.vaultConfigFile + ".icloud")
    }

    public func vaultConfig() throws -> VaultConfig {
        try storedVaultConfig() ?? VaultConfig()
    }

    /// `vault.json` as it is on disk; nil when there is none. One iCloud has
    /// not downloaded yet is read through the coordinator, which downloads
    /// it, rather than taken for missing.
    private func storedVaultConfig() throws -> VaultConfig? {
        guard FileIO.exists(vaultConfigURL) || FileIO.exists(vaultConfigPlaceholder) else { return nil }
        return try JSONCoding.decode(VaultConfig.self, from: FileIO.read(vaultConfigURL))
    }

    /// Writes `vault.json`. The vault's id and key check on disk always
    /// stay: a copy read before encryption was set up, on another device,
    /// or one that could not be read, would otherwise drop them, and with
    /// them the way to every locked note. Only `Locker.setUp` writes them,
    /// once.
    public func saveVaultConfig(_ config: VaultConfig) throws {
        var config = config
        if let stored = try storedVaultConfig() {
            config.id = stored.id ?? config.id
            config.keyCheck = stored.keyCheck ?? config.keyCheck
            // What another build or tool wrote since it was read.
            config.unknownKeys.add(stored.unknownKeys)
        }
        try FileIO.createDirectory(vaultConfigURL.deletingLastPathComponent())
        try FileIO.write(JSONCoding.encode(config), to: vaultConfigURL)
    }

    // MARK: Sidebar

    /// The bases in no category, in the user's order, then each category
    /// with its bases. Every base is a folder at the top of the vault;
    /// other folders are not shown. `countItems: false` skips listing
    /// every base to count its notes, for callers that count them already.
    public func sidebar(countItems: Bool = true) throws -> [SidebarNode] {
        let config = (try? vaultConfig()) ?? VaultConfig()
        let entries = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        var bases: [String: SidebarNode] = [:]
        for entry in entries where FileIO.isDirectory(entry) {
            let name = entry.lastPathComponent
            if entry.pathExtension == VaultLayout.lockedBaseExtension {
                let lock = BaseLock.read(at: entry)
                bases[name] = SidebarNode(
                    id: name, name: lock == nil ? L10n.string("Locked base") : BaseLock.name(of: entry), url: entry, kind: .lockedBase,
                    children: [], itemCount: 0, config: nil, lock: lock)
            } else if isBase(entry) {
                // Nil when they can't be read: shown as new ones, but never
                // saved over what is there.
                let config = try? baseConfig(at: entry)
                let count = countItems ? (try? itemFiles(inBase: entry).count) ?? 0 : 0
                bases[name] = SidebarNode(
                    id: name, name: name, url: entry, kind: .base,
                    children: [], itemCount: count, config: config)
            }
        }
        // Categories first take their bases; the rest have none.
        let categories = config.categories.map { category in
            SidebarNode(
                id: SidebarNode.categoryID(category.name), name: category.name, url: root, kind: .category,
                children: category.bases.compactMap { bases.removeValue(forKey: $0) }, itemCount: 0, config: nil)
        }
        let loose = bases.values.sorted { lhs, rhs in
            let left = config.baseOrder.firstIndex(of: lhs.id) ?? Int.max
            let right = config.baseOrder.firstIndex(of: rhs.id) ?? Int.max
            if left != right { return left < right }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return loose + categories
    }

    // MARK: Bases

    public func isBase(_ directory: URL) -> Bool {
        FileIO.exists(directory.appendingPathComponent(VaultLayout.baseConfigFile))
    }

    public func baseConfig(at base: URL) throws -> BaseConfig {
        let url = base.appendingPathComponent(VaultLayout.baseConfigFile)
        guard FileIO.exists(url) else { throw VaultError.notABase(relativePath(of: base)) }
        let data = try FileIO.read(url)
        if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) {
            return BaseConfig()
        }
        return try JSONCoding.decode(BaseConfig.self, from: data)
    }

    public func saveBaseConfig(_ config: BaseConfig, at base: URL) throws {
        try FileIO.write(JSONCoding.encode(config), to: base.appendingPathComponent(VaultLayout.baseConfigFile))
    }

    /// Creates a base folder with its `base.json` at the top of the vault.
    @discardableResult
    public func createBase(named name: String, config: BaseConfig = BaseConfig()) throws -> URL {
        let clean = try Self.sanitize(name)
        let url = root.appendingPathComponent(clean, isDirectory: true)
        if FileIO.exists(url) { throw VaultError.alreadyExists(clean) }
        try FileIO.createDirectory(url)
        try saveBaseConfig(config, at: url)
        return url
    }

    /// Renames a base's folder; Favorites, its category and the order
    /// follow. Returns the new URL.
    @discardableResult
    public func renameFolder(_ url: URL, to newName: String) throws -> URL {
        let clean = try Self.sanitize(newName)
        let destination = url.deletingLastPathComponent().appendingPathComponent(clean, isDirectory: true)
        if destination.standardizedFileURL == url.standardizedFileURL { return url }
        if FileIO.exists(destination), destination.path.lowercased() != url.path.lowercased() {
            throw VaultError.alreadyExists(clean)
        }
        try FileIO.move(url, to: destination)
        try baseRenamed(url.lastPathComponent, to: clean)
        return destination
    }

    /// Keeps `vault.json` naming a base whose folder changed name.
    func baseRenamed(_ name: String, to newName: String) throws {
        let config = try vaultConfig()
        var renamed = config
        renamed.renameBase(name, to: newName)
        if renamed != config { try saveVaultConfig(renamed) }
    }

    // MARK: Items

    public struct ItemFile: Sendable, Hashable {
        public var url: URL
        public var kind: ItemKind
        public var modified: Date
        public var created: Date
        public var size: Int
    }

    /// The files that are items of a base: notes, PDFs, images and locked
    /// notes directly inside it. Subfolders are ignored: a base is flat.
    /// Given the vault's root, its notes in no base: only notes are items
    /// there, as a PDF or image keeps its values in its base.
    public func itemFiles(inBase base: URL) throws -> [ItemFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .creationDateKey, .fileSizeKey]
        let entries = try FileManager.default.contentsOfDirectory(
            at: base, includingPropertiesForKeys: keys, options: [])
        let wanted = Set(keys)
        let isRoot = relativePath(of: base).isEmpty
        func wantedKind(of url: URL) -> ItemKind? {
            ItemKind(fileExtension: url.pathExtension).flatMap { isRoot && $0 != .note ? nil : $0 }
        }
        var files: [ItemFile] = []
        for entry in entries {
            if entry.lastPathComponent.hasPrefix(".") {
                // A file iCloud has not downloaded yet: listed under its real
                // name so it shows right away, filled in once it arrives.
                guard let real = VaultSync.realURL(forPlaceholder: entry),
                      let kind = wantedKind(of: real),
                      !FileIO.exists(real) else { continue }
                let values = try? entry.resourceValues(forKeys: wanted)
                let modified = values?.contentModificationDate ?? .distantPast
                files.append(ItemFile(url: real, kind: kind, modified: modified, created: modified, size: -1))
                continue
            }
            guard let kind = wantedKind(of: entry) else { continue }
            let values = try? entry.resourceValues(forKeys: wanted)
            guard values?.isRegularFile ?? false else { continue }
            let modified = values?.contentModificationDate ?? .distantPast
            files.append(ItemFile(
                url: entry, kind: kind, modified: modified,
                created: values?.creationDate ?? modified, size: values?.fileSize ?? 0))
        }
        return files
    }

    /// The kind of item a file is, from its extension; nil if it is none.
    public func itemKind(of url: URL) -> ItemKind? {
        ItemKind(fileExtension: url.pathExtension)
    }

    /// The item file at `url`, or nil when it is not an item of a base or
    /// no longer exists.
    public func itemFile(at url: URL) -> ItemFile? {
        guard let kind = ItemKind(fileExtension: url.pathExtension),
              kind == .note || !relativePath(of: url.deletingLastPathComponent()).isEmpty else { return nil }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .creationDateKey, .fileSizeKey]
        // A URL keeps the values it read before; this file may have
        // changed or gone since.
        var url = url
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile ?? false else { return nil }
        let modified = values.contentModificationDate ?? .distantPast
        return ItemFile(url: url, kind: kind, modified: modified, created: values.creationDate ?? modified, size: values.fileSize ?? 0)
    }

    public func title(of url: URL) -> String {
        if url.pathExtension == VaultLayout.lockedNoteExtension {
            // `Name.pdf.locked`, or a random name from the first builds.
            guard LockedFile.hasClearName(url) else { return L10n.string("Locked note") }
            return url.deletingPathExtension().deletingPathExtension().lastPathComponent
        }
        return url.deletingPathExtension().lastPathComponent
    }

    // MARK: Notes

    public func readNote(at url: URL) throws -> Note {
        NoteCodec.decode(try FileIO.readString(url))
    }

    /// Reads a note for the search index, a copy the next change reads
    /// again: without file coordination, which costs about a millisecond a
    /// file and makes indexing a vault the first time ten times slower,
    /// and would wait for a file iCloud has not downloaded yet. A file
    /// whose size is not the one listed may be being written: it is read
    /// the careful way.
    func readNoteForIndex(_ file: ItemFile) throws -> Note {
        guard file.size >= 0, let data = try? Data(contentsOf: file.url), data.count == file.size else {
            return try readNote(at: file.url)
        }
        return NoteCodec.decode(String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self))
    }

    public func writeNote(_ note: Note, at url: URL) throws {
        try FileIO.write(try NoteCodec.encode(note), to: url)
    }

    /// Creates a note with a unique title from the base's template, then
    /// sets `created` and `properties` (the values a view's filters or
    /// column expect). Returns its URL.
    @discardableResult
    public func createNote(
        inBase base: URL, title: String = L10n.untitled, properties: [Property] = [], templateID: String? = nil, now: Date = Date()
    ) throws -> URL {
        let config = (try? baseConfig(at: base)) ?? BaseConfig()
        let clean = (try? Self.sanitize(title)) ?? L10n.untitled
        let url = uniqueFileURL(in: base, title: clean, extension: "md")
        let note = Self.newNote(title: self.title(of: url), template: config.template(id: templateID)?.text, properties: properties, now: now)
        try writeNote(note, at: url)
        return url
    }

    /// A new note from a base's template: `created` first, then the
    /// template's properties, then `properties`.
    static func newNote(title: String, template: String?, properties: [Property], now: Date) -> Note {
        var note = NoteTemplate.render(template, title: title, now: now)
        var frontmatter = Frontmatter()
        frontmatter["created"] = .text(DateParsing.format(now))
        for property in note.frontmatter.properties where property.key != "created" {
            frontmatter[property.key] = property.value
        }
        note.frontmatter = frontmatter
        for property in properties {
            note.frontmatter[property.key] = property.value
        }
        return note
    }

    /// Changes the frontmatter of a note, or the values of a PDF or image
    /// (kept in `base.json`, since those files have no frontmatter).
    public func updateProperties(at url: URL, _ change: (inout Frontmatter) -> Void) throws {
        if ItemKind.isNote(url) {
            var note = try readNote(at: url)
            // Properties that are not valid YAML stay in the text: a value
            // set now would go in a second header above them.
            if note.frontmatter.isEmpty, NoteCodec.splitFrontmatter(note.body) != nil {
                throw VaultError.brokenProperties(title(of: url))
            }
            change(&note.frontmatter)
            try writeNote(note, at: url)
            return
        }
        let base = url.deletingLastPathComponent()
        var config = try baseConfig(at: base)
        let name = url.lastPathComponent
        var frontmatter = config.files[name]?.frontmatter ?? Frontmatter()
        change(&frontmatter)
        config.files[name] = FileMeta(frontmatter)
        try saveBaseConfig(config, at: base)
    }

    /// Carries the values `base.json` keeps for a PDF or image, in clear or
    /// locked on its own, to where the file went, so a rename, a move, a
    /// lock or its removal does not lose them.
    func moveFileMeta(from old: URL, to new: URL) {
        Self.moveFileMeta(from: old, to: new)
    }

    /// The same, for the steps that have no store at hand: the values live
    /// in the `base.json` of each file's own folder.
    static func moveFileMeta(from old: URL, to new: URL) {
        guard let kind = ItemKind(fileExtension: old.pathExtension), kind != .note else { return }
        let from = old.deletingLastPathComponent().appendingPathComponent(VaultLayout.baseConfigFile)
        let to = new.deletingLastPathComponent().appendingPathComponent(VaultLayout.baseConfigFile)
        func read(_ url: URL) -> BaseConfig? {
            guard FileIO.exists(url), let data = try? FileIO.read(url) else { return nil }
            return try? JSONCoding.decode(BaseConfig.self, from: data)
        }
        func write(_ config: BaseConfig, _ url: URL) {
            if let data = try? JSONCoding.encode(config) { try? FileIO.write(data, to: url) }
        }
        guard var source = read(from), let meta = source.files[old.lastPathComponent] else { return }
        source.files[old.lastPathComponent] = nil
        if from.standardizedFileURL == to.standardizedFileURL {
            source.files[new.lastPathComponent] = meta
            write(source, from)
            return
        }
        guard var target = read(to) else { return }
        target.files[new.lastPathComponent] = meta
        write(target, to)
        write(source, from)
    }

    /// Renames a note and rewrites the `[[links]]` that point to it in the
    /// rest of the vault, unless `rewritingLinks` is false: the caller then
    /// calls `rewriteLinks` itself, off the main thread. Returns the new URL.
    @discardableResult
    public func renameNote(at url: URL, to newTitle: String, rewritingLinks: Bool = true) throws -> URL {
        let clean = try Self.sanitize(newTitle)
        let oldTitle = title(of: url)
        if clean == oldTitle { return url }
        let destination = url.deletingLastPathComponent().appendingPathComponent(clean).appendingPathExtension(url.pathExtension)
        if FileIO.exists(destination), destination.path.lowercased() != url.path.lowercased() {
            throw VaultError.alreadyExists(clean)
        }
        try FileIO.move(url, to: destination)
        NoteHistory(store: self).moved(from: url, to: destination)
        if ItemKind.isNote(url) {
            if rewritingLinks { try rewriteLinks(from: oldTitle, to: clean, renamed: destination) }
        } else {
            moveFileMeta(from: url, to: destination)
        }
        return destination
    }

    /// Points the `[[links]]` to `oldTitle` at `newTitle` in every note:
    /// reads the whole vault. Links are matched as they are resolved, case
    /// ignored, and those in code are left alone. With `renamed`, the
    /// note's new URL, a note only has its links rewritten when they led to
    /// that note, not to another of the same title: one in the note's own
    /// base first, then a note before a file, then the latest changed.
    public func rewriteLinks(from oldTitle: String, to newTitle: String, renamed: URL? = nil) throws {
        var notes: [URL] = []
        var namesakes: [URL] = []
        if let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in enumerator {
                guard let kind = ItemKind(fileExtension: url.pathExtension) else { continue }
                if kind == .note { notes.append(url) }
                if let renamed, url.standardizedFileURL != renamed.standardizedFileURL,
                   title(of: url).caseInsensitiveCompare(oldTitle) == .orderedSame {
                    namesakes.append(url)
                }
            }
        }
        for file in Self.mayLink(to: oldTitle, among: notes) {
            if let renamed, !Self.linkLeads(to: renamed, from: file, notTo: namesakes) { continue }
            let text = try FileIO.readString(file)
            let updated = LinkRewriter.rewrite(text, from: oldTitle, to: newTitle)
            if updated != text {
                try FileIO.write(updated, to: file)
            }
        }
    }

    /// The notes whose text may hold a `[[link]]` to `title`, found on
    /// every core without file coordination, which costs about a
    /// millisecond a file: renaming a note in a vault of 5,000 held the
    /// write queue for seconds. Only these are then read the careful way
    /// and rewritten. A note that can't be read here is kept, to be sure.
    static func mayLink(to title: String, among notes: [URL]) -> [URL] {
        let needle = "[[" + title
        let found = UnsafeFlags(count: notes.count)
        DispatchQueue.concurrentPerform(iterations: notes.count) { index in
            guard let data = try? Data(contentsOf: notes[index]) else { return found.set(index) }
            let text = String(decoding: data, as: UTF8.self)
            if text.range(of: needle, options: .caseInsensitive) != nil { found.set(index) }
        }
        return notes.indices.filter(found.isSet).map { notes[$0] }
    }

    /// Flags set from concurrent work, each at its own index.
    final class UnsafeFlags: @unchecked Sendable {
        private var flags: [Bool]
        private let lock = NSLock()
        init(count: Int) { flags = Array(repeating: false, count: count) }
        func set(_ index: Int) { lock.withLock { flags[index] = true } }
        func isSet(_ index: Int) -> Bool { lock.withLock { flags[index] } }
    }

    /// Whether a `[[link]]` written in `note` resolves to `target` rather
    /// than to one of `namesakes`, items of the same title: the order
    /// `SearchIndex.item(titled:)` follows.
    static func linkLeads(to target: URL, from note: URL, notTo namesakes: [URL]) -> Bool {
        let base = note.deletingLastPathComponent().standardizedFileURL
        func rank(_ url: URL) -> (Int, Int, Date) {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return (url.deletingLastPathComponent().standardizedFileURL == base ? 1 : 0, ItemKind.isNote(url) ? 1 : 0, modified)
        }
        let own = rank(target)
        return !namesakes.contains { rank($0) > own }
    }

    /// Moves a note or file into another base, keeping its name unique.
    @discardableResult
    public func move(_ url: URL, toBase base: URL) throws -> URL {
        try moveItem(url, toBase: base).url
    }

    /// Where a moved item went, and the images it shows that could not be
    /// carried along: the app says which, since the note no longer shows
    /// them.
    public struct Moved: Sendable {
        public var url: URL
        public var imagesLeft: [String]
    }

    /// Moves a note or file into another base, keeping its name unique,
    /// with its images and values.
    public func moveItem(_ url: URL, toBase base: URL) throws -> Moved {
        let destination = uniqueFileURL(in: base, title: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension)
        try FileIO.move(url, to: destination)
        moveFileMeta(from: url, to: destination)
        NoteHistory(store: self).moved(from: url, to: destination)
        var left: [String] = []
        if ItemKind.isNote(destination) {
            left = carryAssets(of: destination, from: url.deletingLastPathComponent(), to: base)
        }
        return Moved(url: destination, imagesLeft: left)
    }

    /// Takes the `.assets/` images a moved note shows along to its new
    /// base, so they stay its own even when the new base has an image of
    /// the same name: that one keeps its name, and the note's comes in
    /// under a free one, its paths in the note following. An image other
    /// notes of the old base show is copied; one only this note shows is
    /// moved. Locked bases are left as they are. An image that can't be
    /// carried stays where it was, and is returned, relative to the vault.
    func carryAssets(of note: URL, from source: URL, to target: URL) -> [String] {
        guard source.standardizedFileURL != target.standardizedFileURL,
              source.pathExtension != VaultLayout.lockedBaseExtension,
              target.pathExtension != VaultLayout.lockedBaseExtension,
              var text = try? FileIO.readString(note) else { return [] }
        let paths = Locker.assetPaths(in: text).filter { FileIO.exists(source.appendingPathComponent($0)) }
        guard !paths.isEmpty else { return [] }
        let elsewhere = assetsShown(in: source, except: note)
        let folder = target.appendingPathComponent(VaultLayout.assetsDirectory, isDirectory: true)
        let all = paths.sorted().map { relativePath(of: source.appendingPathComponent($0)) }
        guard (try? FileIO.createDirectory(folder)) != nil else { return all }
        var left: [String] = []
        // Images that came in under another name: the note's text must
        // follow them, or they are taken back.
        var renamed: [(source: URL, destination: URL, moved: Bool)] = []
        let original = text
        for path in paths.sorted() {
            let file = source.appendingPathComponent(path)
            guard let data = try? FileIO.read(file) else {
                left.append(relativePath(of: file))
                continue
            }
            let onlyHere = elsewhere.map { !$0.contains(path) } ?? false
            var destination = target.appendingPathComponent(path)
            if FileIO.exists(destination) {
                if (try? FileIO.read(destination)) == data {
                    if onlyHere { try? FileIO.remove(file) }
                    continue
                }
                let name = (path as NSString).lastPathComponent as NSString
                destination = uniqueFileURL(in: folder, title: name.deletingPathExtension, extension: name.pathExtension)
            }
            do {
                if onlyHere { try FileIO.move(file, to: destination) } else { try FileIO.write(data, to: destination) }
            } catch {
                left.append(relativePath(of: file))
                continue
            }
            let newPath = VaultLayout.assetsDirectory + "/" + destination.lastPathComponent
            guard newPath != path else { continue }
            renamed.append((file, destination, onlyHere))
            for (old, new) in [(Self.percentEncoded(path), Self.percentEncoded(newPath)), (path, newPath)] where old != new {
                text = text.replacingOccurrences(of: old, with: new)
            }
        }
        if text != original {
            do {
                try FileIO.write(text, to: note)
            } catch {
                // The note still names them as they were: the ones that came
                // under another name go back, and are what it no longer shows.
                for image in renamed {
                    if image.moved { try? FileIO.move(image.destination, to: image.source) } else { try? FileIO.remove(image.destination) }
                    left.append(relativePath(of: image.source))
                }
                return left.sorted()
            }
        }
        return left
    }

    /// The `.assets/` images the notes and `base.json` of `folder` show,
    /// but for `note`'s; nil when a locked note there hides what it shows.
    func assetsShown(in folder: URL, except note: URL) -> Set<String>? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }
        var shown: Set<String> = []
        for file in files where file.standardizedFileURL != note.standardizedFileURL {
            let ext = file.pathExtension.lowercased()
            if ext == VaultLayout.lockedNoteExtension {
                let inner = file.deletingPathExtension().pathExtension.lowercased()
                if inner.isEmpty || inner == "md" || inner == "markdown" { return nil }
                continue
            }
            guard ext == "md" || ext == "markdown" || ext == "json" else { continue }
            guard let text = try? FileIO.readString(file) else { return nil }
            if ext != "json", NoteCodec.decode(text).lockedBody != nil { return nil }
            shown.formUnion(Locker.assetPaths(in: text))
        }
        return shown
    }

    static func percentEncoded(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    }

    /// Copies a note, PDF or image from elsewhere into a base under a free
    /// name, leaving the original where it was. A Markdown file is named
    /// `.md`. Returns the copy's URL; nil for a file that is not an item.
    @discardableResult
    public func copyItem(from file: URL, toBase base: URL) throws -> URL? {
        guard let kind = ItemKind(fileExtension: file.pathExtension), kind != .locked else { return nil }
        let data = try FileIO.read(file)
        let ext = kind == .note ? "md" : file.pathExtension.lowercased()
        let title = (try? Self.sanitize(file.deletingPathExtension().lastPathComponent)) ?? L10n.untitled
        let destination = uniqueFileURL(in: base, title: title, extension: ext)
        try FileIO.write(data, to: destination)
        FileIO.copyDates(from: file, to: destination)
        return destination
    }

    // MARK: Assets

    /// Saves a pasted or dropped image in the base's `.assets/` folder and
    /// returns the Markdown that shows it in a note of that base.
    /// A large photo or screenshot is scaled down first (`ImageShrink`).
    public func saveAsset(_ data: Data, extension ext: String, inBase base: URL, now: Date = Date()) throws -> String {
        let (data, ext) = ImageShrink.shrink(data, extension: ext)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let path = try addAsset(data, named: "Pasted \(formatter.string(from: now)).\(ext)", inBase: base)
        return "![](\(Self.percentEncoded(path)))"
    }

    /// Copies a file into the base's `.assets/` folder under a free name and
    /// returns its path relative to the base, such as `.assets/dune.jpg`.
    /// A locked base gets none: the image would be saved in clear.
    public func addAsset(_ data: Data, named name: String, inBase base: URL) throws -> String {
        guard base.pathExtension != VaultLayout.lockedBaseExtension else { throw LockError.imageInLockedItem }
        let folder = base.appendingPathComponent(VaultLayout.assetsDirectory, isDirectory: true)
        try FileIO.createDirectory(folder)
        let ns = name as NSString
        let title = (try? Self.sanitize(ns.deletingPathExtension)) ?? "Image"
        let url = uniqueFileURL(in: folder, title: title, extension: ns.pathExtension.lowercased())
        try FileIO.write(data, to: url)
        return VaultLayout.assetsDirectory + "/" + url.lastPathComponent
    }

    /// Every image file in the vault by lowercased file name, to resolve
    /// Obsidian-style `[[cover.png]]` values wherever the file sits. An
    /// image iCloud has not brought down yet counts by its real name, not
    /// its `.cover.png.icloud` placeholder's, so its cover is found and
    /// shows once it arrives.
    public func imageFilesByName() -> [String: URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants]) else { return [:] }
        var map: [String: URL] = [:]
        for case var url as URL in enumerator {
            // Not what was deleted, nor a base being locked.
            let name = url.lastPathComponent
            if [VaultLayout.oldTrashDirectory, VaultLayout.configDirectory].contains(name) || Locker.isStagingName(name) {
                enumerator.skipDescendants()
                continue
            }
            if let real = VaultSync.realURL(forPlaceholder: url) { url = real }
            if VaultLayout.imageExtensions.contains(url.pathExtension.lowercased()) {
                map[url.lastPathComponent.lowercased()] = map[url.lastPathComponent.lowercased()] ?? url
            }
        }
        return map
    }

    // MARK: Names

    func uniqueFileURL(in directory: URL, title: String, extension ext: String) -> URL {
        let name = Self.freeName(title) { FileIO.exists(directory.appendingPathComponent($0).appendingPathExtension(ext)) }
        return directory.appendingPathComponent(name).appendingPathExtension(ext)
    }

    /// `stem`, or "stem 2", "stem 3"…, with `ext` after it: the first one
    /// `isTaken` says no to.
    static func freeName(_ stem: String, extension ext: String = "", isTaken: (String) -> Bool) -> String {
        func named(_ stem: String) -> String { ext.isEmpty ? stem : "\(stem).\(ext)" }
        var candidate = named(stem)
        var counter = 2
        while isTaken(candidate) {
            candidate = named("\(stem) \(counter)")
            counter += 1
        }
        return candidate
    }

    /// A free folder named `stem` in `folder`, as `freeName` numbers them.
    static func freeFolder(_ stem: String, extension ext: String = "", in folder: URL) -> URL {
        let name = freeName(stem, extension: ext) { FileIO.exists(folder.appendingPathComponent($0)) }
        return folder.appendingPathComponent(name, isDirectory: true)
    }

    /// Makes a user-typed name safe as a file or folder name on macOS, iOS
    /// and in iCloud Drive.
    public static func sanitize(_ name: String) throws -> String {
        var clean = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        // A file name holds 255 bytes, counted with accents apart from
        // their letters as the disk keeps them: 200 leave room for " 2",
        // " (Other Version)" and an extension such as ".pdf.locked".
        if clean.count > 200 { clean = String(clean.prefix(200)) }
        while clean.decomposedStringWithCanonicalMapping.utf8.count > 200 { clean.removeLast() }
        clean = clean.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { throw VaultError.invalidName(name) }
        return clean
    }
}

/// Rewrites `[[Old]]`, `[[Old|alias]]` and `[[Old#heading]]` to a new title.
enum LinkRewriter {
    /// Points `[[oldTitle]]`, `[[oldTitle|…]]` and `[[oldTitle#…]]`, in
    /// any case, at `newTitle`, outside code blocks and code spans.
    static func rewrite(_ text: String, from oldTitle: String, to newTitle: String) -> String {
        guard text.contains("[["), !oldTitle.isEmpty else { return text }
        let pattern = "\\[\\[" + NSRegularExpression.escapedPattern(for: oldTitle) + "(?=\\]\\]|\\||#)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let replacement = "[[" + NSRegularExpression.escapedTemplate(for: newTitle)
        func rewritten(_ prose: Substring) -> String {
            let string = String(prose)
            return regex.stringByReplacingMatches(
                in: string, range: NSRange(string.startIndex..., in: string), withTemplate: replacement)
        }
        var result = ""
        var fence: String?
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if number > 0 { result += "\n" }
            let trimmed = line.drop(while: { $0 == " " })
            if let open = fence {
                result += line
                if trimmed.hasPrefix(open) { fence = nil }
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let mark = trimmed.first!
                fence = String(trimmed.prefix(while: { $0 == mark }))
                result += line
                continue
            }
            result += rewrittenOutsideCodeSpans(line, rewritten)
        }
        return result
    }

    /// `line` with `rewrite` applied to the text outside its code spans.
    private static func rewrittenOutsideCodeSpans(_ line: Substring, _ rewrite: (Substring) -> String) -> String {
        guard line.contains("`") else { return rewrite(line) }
        var result = ""
        var prose = line.startIndex
        var index = line.startIndex
        while index < line.endIndex {
            guard line[index] == "`" else { index = line.index(after: index); continue }
            let run = line[index...].prefix(while: { $0 == "`" })
            // The span ends at the next run of as many backticks.
            var search = run.endIndex
            var close: Range<Substring.Index>?
            while search < line.endIndex {
                guard line[search] == "`" else { search = line.index(after: search); continue }
                let other = line[search...].prefix(while: { $0 == "`" })
                if other.count == run.count { close = other.startIndex..<other.endIndex; break }
                search = other.endIndex
            }
            guard let close else { index = run.endIndex; continue }
            result += rewrite(line[prose..<index])
            result += line[index..<close.upperBound]
            prose = close.upperBound
            index = close.upperBound
        }
        result += rewrite(line[prose...])
        return result
    }
}
