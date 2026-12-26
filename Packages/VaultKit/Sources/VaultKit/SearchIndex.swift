import CryptoKit
import Foundation
import GRDB

/// A local SQLite cache of every item's metadata, plus a full-text index.
///
/// It lives outside the vault (never synced) and can be deleted at any time:
/// `refresh` rebuilds it from the files. Only files whose modification date
/// or size changed are parsed again, which keeps opening a large base fast.
public final class SearchIndex: Sendable {
    /// A pool on disk, so searches read while a refresh writes; a queue in
    /// memory, where a pool cannot be.
    private let db: any DatabaseWriter
    /// Whether removing a row also takes its words out of the text index
    /// at once; older SQLite only does it when the index is merged.
    private let forgetsWordsAtOnce: Bool

    /// Opens or creates the index at `url`. Pass nil for an in-memory index.
    public init(url: URL?) throws {
        var configuration = Configuration()
        // Two windows' or two agents' writes at the same moment wait for
        // each other rather than fail.
        configuration.busyMode = .timeout(5)
        // Freed space is zeroed, so the text of a note that was locked or
        // deleted does not stay readable in the file.
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA secure_delete = ON") }
        let db: any DatabaseWriter
        if let url {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Rebuilt from the notes when missing: no need for it in the
            // device's backups.
            NoteHistory.excludeFromBackup(url.deletingLastPathComponent())
            db = try DatabasePool(path: url.path, configuration: configuration)
        } else {
            db = try DatabaseQueue(configuration: configuration)
        }
        try Self.migrate(db)
        self.db = db
        forgetsWordsAtOnce = try db.write { db in
            (try? db.execute(sql: "INSERT INTO item_fts(item_fts, rank) VALUES('secure-delete', 1)")) != nil
        }
    }

    /// Where the index of a vault lives: the app's own Application Support
    /// folder, one file per vault, named after a hash of the vault's path.
    /// `reader` names another program that keeps its own, agate-mcp: it and
    /// the app may be of two versions, and each knows what it indexed.
    public static func defaultLocation(forVault root: URL, reader: String? = nil) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let digest = SHA256.hash(data: Data(root.standardizedFileURL.path.utf8))
        let name = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return support.appendingPathComponent("Agate/Index/\(name)\(reader.map { "-" + $0 } ?? "").sqlite")
    }

    /// Deletes, in the background, the indexes of other vaults left
    /// untouched for `age`: each vault path ever opened, a test vault or a
    /// moved one among them, kept its own file for good. One is rebuilt
    /// from the files if its vault opens again.
    public static func removeStale(besides kept: URL, olderThan age: TimeInterval = 30 * 24 * 3600) {
        let folder = kept.deletingLastPathComponent()
        let keptName = kept.lastPathComponent
        Task.detached(priority: .background) {
            let manager = FileManager.default
            guard let files = try? manager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
            else { return }
            let limit = Date().addingTimeInterval(-age)
            for file in files where !file.lastPathComponent.hasPrefix(keptName) {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let modified, modified < limit { try? manager.removeItem(at: file) }
            }
        }
    }

    private static func migrate(_ db: any DatabaseWriter) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE item (
                    path TEXT PRIMARY KEY NOT NULL,
                    base TEXT NOT NULL,
                    title TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    modified REAL NOT NULL,
                    created REAL NOT NULL,
                    size INTEGER NOT NULL,
                    tags TEXT NOT NULL,
                    excerpt TEXT NOT NULL,
                    properties TEXT NOT NULL
                );
                CREATE INDEX item_base ON item(base);
                CREATE VIRTUAL TABLE item_fts USING fts5(
                    path UNINDEXED, title, body, props,
                    tokenize = 'unicode61 remove_diacritics 2'
                );
                """)
        }
        migrator.registerMigration("v2-links") { db in
            try db.execute(sql: """
                CREATE TABLE link (
                    source TEXT NOT NULL,
                    target TEXT NOT NULL COLLATE NOCASE
                );
                CREATE INDEX link_target ON link(target);
                CREATE INDEX link_source ON link(source);
                DELETE FROM item;
                DELETE FROM item_fts;
                """)
        }
        // Previews without Markdown's marks: every note is read again.
        migrator.registerMigration("v3-plain-excerpts") { db in
            try db.execute(sql: "DELETE FROM item; DELETE FROM item_fts; DELETE FROM link;")
        }
        // The #tags written in a note's text, apart from its tags
        // property, which views show and edit: every note is read again.
        migrator.registerMigration("v4-inline-tags") { db in
            try db.execute(sql: """
                ALTER TABLE item ADD COLUMN inline_tags TEXT NOT NULL DEFAULT '[]';
                DELETE FROM item; DELETE FROM item_fts; DELETE FROM link;
                """)
        }
        // The text table finds a note's row by the note's rowid instead of
        // an unindexed path, which made every save read every note's text:
        // every note is read again, once.
        migrator.registerMigration("v5-fts-rowid") { db in
            try db.execute(sql: """
                DROP TABLE item_fts;
                CREATE VIRTUAL TABLE item_fts USING fts5(
                    title, body, props,
                    tokenize = 'unicode61 remove_diacritics 2'
                );
                DELETE FROM item; DELETE FROM link;
                """)
        }
        // Indexes made before freed space was zeroed are rewritten once.
        migrator.registerMigration("v6-secure-delete") { _ in }
        // A note locked on its own keeps its file, title and properties,
        // with its key's id: every note is read again, once.
        migrator.registerMigration("v7-lock-id") { db in
            try db.execute(sql: """
                ALTER TABLE item ADD COLUMN lock_id TEXT;
                DELETE FROM item; DELETE FROM item_fts; DELETE FROM link;
                """)
        }
        // Notes that couldn't be read when they were indexed kept an empty
        // text: each is read again once.
        migrator.registerMigration("v8-reread-unread-notes") { db in
            try db.execute(sql: "UPDATE item SET size = -1 WHERE kind = 'note' AND excerpt = '' AND lock_id IS NULL")
        }
        // A migration that changes what is read from the notes should keep
        // their rows and set `modified` to -1: they stay on screen and the
        // next refresh reads each again. Emptying the table, as v2 to v7
        // did, leaves every base empty until the whole vault is read again.
        let rewrite = try !db.read { try migrator.appliedIdentifiers($0) }.contains("v6-secure-delete")
        try migrator.migrate(db)
        if rewrite { try db.vacuum() }
    }

    /// Once rows are removed, or a note's text gives way to its sealed
    /// form, merges the text index if its words linger and empties the
    /// write-ahead log, where older copies of the pages stay until then. Best effort: a busy reader leaves it to the next time.
    private func scrub() {
        if !forgetsWordsAtOnce {
            try? db.write { db in try db.execute(sql: "INSERT INTO item_fts(item_fts) VALUES('optimize')") }
        }
        _ = try? db.writeWithoutTransaction { db in try db.checkpoint(.truncate) }
    }

    // MARK: Refresh

    /// Brings the rows of one base in line with its files and returns its
    /// items, newest first.
    @discardableResult
    public func refresh(base: URL, in store: VaultStore) throws -> [BaseItem] {
        try update(base: base, in: store)
        return try items(inBase: base, store: store)
    }

    /// Brings the rows of one base in line with its files. Returns whether
    /// any row changed.
    @discardableResult
    private func update(base: URL, in store: VaultStore) throws -> Bool {
        let baseID = store.relativePath(of: base)
        let files = try store.itemFiles(inBase: base)
        let config = try? store.baseConfig(at: base)

        let known: [String: (modified: Double, size: Int, properties: String)] = try db.read { db in
            var map: [String: (modified: Double, size: Int, properties: String)] = [:]
            let rows = try Row.fetchAll(db, sql: "SELECT path, modified, size, properties FROM item WHERE base = ?", arguments: [baseID])
            for row in rows {
                let path: String = row["path"]
                let modified: Double = row["modified"]
                let size: Int = row["size"]
                let properties: String = row["properties"]
                map[path] = (modified: modified, size: size, properties: properties)
            }
            return map
        }

        var stale: [(file: VaultStore.ItemFile, path: String)] = []
        var present = Set<String>()
        for file in files {
            let path = store.relativePath(of: file.url)
            present.insert(path)
            let modified = file.modified.timeIntervalSinceReferenceDate
            if let row = known[path], row.modified == modified, row.size == file.size {
                // The values of a PDF or image live in `base.json`, which
                // another device can change without touching the file.
                guard file.kind == .pdf || file.kind == .image || file.kind == .locked else { continue }
                let meta = config?.files[file.url.lastPathComponent]?.frontmatter ?? Frontmatter()
                if row.properties == Self.json(meta) { continue }
            }
            stale.append((file, path))
        }
        let changed = Self.entries(for: stale, base: baseID, store: store, config: config)
        let removed = Set(known.keys).subtracting(present)

        if !changed.isEmpty || !removed.isEmpty {
            try db.write { db in
                for path in removed {
                    try Self.delete(path: path, in: db)
                }
                for entry in changed {
                    try Self.upsert(entry, in: db)
                }
            }
            if !removed.isEmpty || changed.contains(where: \.isSealed) { scrub() }
        }
        return !changed.isEmpty || !removed.isEmpty
    }

    /// Refreshes every base of the vault, and the notes in none, at its
    /// root. Rows of bases that no longer exist are dropped. Returns whether any row changed, so a caller that holds
    /// the rows already need not read them all again.
    @discardableResult
    public func refreshAll(in store: VaultStore) throws -> Bool {
        let bases = [store.root] + (try store.sidebar(countItems: false).flatMap(\.allBases).filter(\.isBase).map(\.url))
        // The items are read once, by the caller, not base by base here.
        var changed = false
        for base in bases {
            if try update(base: base, in: store) { changed = true }
        }
        let baseIDs = bases.map(store.relativePath)
        let removed = try db.write { db in
            let placeholders = baseIDs.map { _ in "?" }.joined(separator: ",")
            let stale = try String.fetchAll(
                db, sql: "SELECT path FROM item WHERE base NOT IN (\(placeholders))", arguments: StatementArguments(baseIDs))
            for path in stale {
                try Self.delete(path: path, in: db)
            }
            return !stale.isEmpty
        }
        if removed { scrub() }
        return changed || removed
    }

    /// Forgets one item so the next refresh parses it again, for changes the
    /// file's date does not show (the values of a PDF live in `base.json`).
    public func invalidate(file url: URL, in store: VaultStore) throws {
        let path = store.relativePath(of: url)
        try db.write { db in try Self.delete(path: path, in: db) }
    }

    /// Brings the row of one file in line with the disk and returns its
    /// item, or nil when the file is gone. Much cheaper than refreshing its
    /// base: nothing else is listed or read.
    @discardableResult
    public func refresh(file url: URL, in store: VaultStore) throws -> BaseItem? {
        let path = store.relativePath(of: url)
        guard let file = store.itemFile(at: url) else {
            try db.write { db in try Self.delete(path: path, in: db) }
            scrub()
            return nil
        }
        let base = url.deletingLastPathComponent()
        let config = file.kind == .note ? nil : try? store.baseConfig(at: base)
        let entry = Self.entry(for: file, path: path, base: store.relativePath(of: base), store: store, config: config)
        try db.write { db in try Self.upsert(entry, in: db) }
        if entry.isSealed { scrub() }
        return try item(path: path, in: store)
    }

    // MARK: Queries

    /// Every indexed item of the vault, newest first, in one query: what
    /// the app keeps in memory so opening a base reads no disk.
    public func allItems(in store: VaultStore) throws -> [BaseItem] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM item ORDER BY modified DESC")
                .map { Self.item(from: $0, store: store) }
        }
    }

    public func items(inBase base: URL, store: VaultStore) throws -> [BaseItem] {
        let baseID = store.relativePath(of: base)
        return try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM item WHERE base = ? ORDER BY modified DESC", arguments: [baseID])
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// Items whose title, text or properties contain every word of `query`
    /// (prefix match, accents ignored), best matches first. `#tag` keeps
    /// items with that tag and `in:Base` items of bases with that name.
    public func search(_ query: String, in store: VaultStore, limit: Int = 50) throws -> [BaseItem] {
        let parsed = SearchQuery.parse(query)
        guard !parsed.isEmpty else { return [] }
        var conditions: [String] = []
        var arguments: [(any DatabaseValueConvertible)?] = []
        for tag in parsed.tags {
            conditions.append("""
                (EXISTS (SELECT 1 FROM json_each(item.tags) WHERE json_each.value = ? COLLATE NOCASE)
                OR EXISTS (SELECT 1 FROM json_each(item.inline_tags) WHERE json_each.value = ? COLLATE NOCASE))
                """)
            arguments.append(tag)
            arguments.append(tag)
        }
        if !parsed.bases.isEmpty {
            var alternatives: [String] = []
            for base in parsed.bases {
                let escaped = base.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "%", with: "\\%")
                    .replacingOccurrences(of: "_", with: "\\_")
                alternatives.append("item.base LIKE ? ESCAPE '\\' OR item.base LIKE ? ESCAPE '\\'")
                arguments.append(escaped + "%")
                arguments.append("%/" + escaped + "%")
            }
            conditions.append("(" + alternatives.joined(separator: " OR ") + ")")
        }
        let filter = conditions.isEmpty ? "" : " AND " + conditions.joined(separator: " AND ")

        if parsed.terms.isEmpty {
            var withLimit = arguments
            withLimit.append(limit)
            let values = StatementArguments(withLimit)
            return try db.read { db in
                try Row.fetchAll(db, sql: "SELECT item.* FROM item WHERE 1\(filter) ORDER BY item.modified DESC LIMIT ?",
                                 arguments: values)
                    .map { Self.item(from: $0, store: store) }
            }
        }
        let match = parsed.terms
            .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }
            .joined(separator: " ")
        var all: [(any DatabaseValueConvertible)?] = [match]
        all += arguments
        all.append(limit)
        let values = StatementArguments(all)
        return try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT item.* FROM item_fts
                JOIN item ON item.rowid = item_fts.rowid
                WHERE item_fts MATCH ?\(filter)
                ORDER BY bm25(item_fts, 10.0, 1.0, 2.0)
                LIMIT ?
                """, arguments: values)
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// The item at a path relative to the vault, if it is indexed.
    public func item(path: String, in store: VaultStore) throws -> BaseItem? {
        try db.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM item WHERE path = ?", arguments: [path])
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// The most recently modified items across the vault.
    public func recent(limit: Int = 20, in store: VaultStore) throws -> [BaseItem] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM item ORDER BY modified DESC LIMIT ?", arguments: [limit])
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// The notes that link to `title` with `[[title]]`, newest first.
    public func backlinks(to title: String, in store: VaultStore) throws -> [BaseItem] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT DISTINCT item.* FROM link
                JOIN item ON item.path = link.source
                WHERE link.target = ?
                ORDER BY item.modified DESC
                """, arguments: [title])
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// The item a `[[link]]` points to: the note with that title (case
    /// ignored), preferring `preferredBase` when several bases have one.
    public func item(titled title: String, preferredBase: String? = nil, in store: VaultStore) throws -> BaseItem? {
        try db.read { db in
            try Row.fetchOne(db, sql: """
                SELECT * FROM item WHERE title = ? COLLATE NOCASE
                ORDER BY (base = ?) DESC, (kind = 'note') DESC, modified DESC LIMIT 1
                """, arguments: [title, preferredBase])
                .map { Self.item(from: $0, store: store) }
        }
    }

    /// Note titles starting with or containing `prefix`, for `[[`
    /// completion: titles that start with it first.
    public func titles(matching prefix: String, limit: Int = 20) throws -> [String] {
        let pattern = "%" + prefix.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "_", with: "") + "%"
        let start = prefix.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "_", with: "") + "%"
        return try db.read { db in
            try String.fetchAll(db, sql: """
                SELECT DISTINCT title FROM item
                WHERE kind != 'locked' AND title LIKE ?
                ORDER BY (title LIKE ?) DESC, modified DESC LIMIT ?
                """, arguments: [pattern, start, limit])
        }
    }

    /// Every tag of the vault's notes, in their tags property or written
    /// in their text, the most used first, for search's list of tags.
    /// Tags that differ only by case count as one.
    public func tagCounts(limit: Int = 100) throws -> [TagCount] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                WITH tag(path, value) AS (
                    SELECT item.path, value FROM item, json_each(item.tags) WHERE item.kind != 'locked'
                    UNION SELECT item.path, value FROM item, json_each(item.inline_tags) WHERE item.kind != 'locked'
                )
                SELECT value AS name, COUNT(DISTINCT path) AS count FROM tag
                WHERE value != ''
                GROUP BY lower(value) ORDER BY count DESC, lower(value) LIMIT ?
                """, arguments: [limit])
                .map { TagCount(name: $0["name"], count: $0["count"]) }
        }
    }

    /// The paths of the items of one kind, without reading their rows.
    public func paths(ofKind kind: ItemKind) throws -> [String] {
        try db.read { db in
            try String.fetchAll(db, sql: "SELECT path FROM item WHERE kind = ?", arguments: [kind.rawValue])
        }
    }

    public func count() throws -> Int {
        try db.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item") ?? 0 }
    }

    // MARK: Rows

    struct Entry {
        var path: String
        var base: String
        var title: String
        var kind: ItemKind
        var modified: Double
        var created: Double
        var size: Int
        var tags: [String]
        /// The #tags written in the text.
        var inlineTags: [String]
        var excerpt: String
        var body: String
        var properties: Frontmatter
        var links: [String]
        var lockID: String?

        /// Whether its text is sealed, so none of it may linger in the index.
        var isSealed: Bool { lockID != nil || kind == .locked }
    }

    /// The rows of many files, read and parsed on every core: the first
    /// time a vault is indexed, each of its notes is.
    private static func entries(
        for files: [(file: VaultStore.ItemFile, path: String)], base: String, store: VaultStore, config: BaseConfig?
    ) -> [Entry] {
        guard files.count > 8 else {
            return files.map { entry(for: $0.file, path: $0.path, base: base, store: store, config: config) }
        }
        let results = EntryBox(count: files.count)
        DispatchQueue.concurrentPerform(iterations: files.count) { index in
            let file = files[index]
            results.set(entry(for: file.file, path: file.path, base: base, store: store, config: config), at: index)
        }
        return results.all
    }

    /// Where each concurrent read puts its row, at its own index.
    private final class EntryBox: @unchecked Sendable {
        private var entries: [Entry?]
        private let lock = NSLock()
        init(count: Int) { entries = Array(repeating: nil, count: count) }
        func set(_ entry: Entry, at index: Int) { lock.withLock { entries[index] = entry } }
        var all: [Entry] { lock.withLock { entries.compactMap { $0 } } }
    }

    private static func entry(for file: VaultStore.ItemFile, path: String, base: String, store: VaultStore, config: BaseConfig?) -> Entry {
        var tags: [String] = []
        var inlineTags: [String] = []
        var excerpt = ""
        var body = ""
        var properties = Frontmatter()
        var created = file.created
        var kind = file.kind
        var lockID: String?
        var size = file.size
        switch file.kind {
        case .note:
            // A note iCloud is still bringing down, or one being written,
            // can't be read yet: its row keeps no size, so the next refresh
            // reads it again instead of keeping it empty until it changes.
            guard let note = try? store.readNoteForIndex(file) else {
                size = -1
                break
            }
            do {
                properties = note.frontmatter
                tags = note.tags
                if let locked = note.lockedBody {
                    // Its text is sealed: none of it is kept.
                    lockID = locked.key.id
                } else {
                    inlineTags = VaultConverter.Inline.tags(in: note.body)
                    body = note.body
                    excerpt = Excerpt.make(from: note.body)
                }
                if let date = note.created { created = date }
            }
        case .pdf, .image:
            if let meta = config?.files[file.url.lastPathComponent] {
                properties = meta.frontmatter
                tags = meta.tags ?? []
            }
        case .locked:
            // A PDF or image locked on its own shows as one, under its name,
            // with the values `base.json` keeps for it.
            if LockedFile.hasClearName(file.url), let key = try? LockedFile.key(of: file.url) {
                kind = ItemKind(fileExtension: file.url.deletingPathExtension().pathExtension) ?? .locked
                lockID = key.id
                if let meta = config?.files[file.url.lastPathComponent] {
                    properties = meta.frontmatter
                    tags = meta.tags ?? []
                }
            }
        }
        return Entry(
            path: path, base: base, title: store.title(of: file.url), kind: kind,
            modified: file.modified.timeIntervalSinceReferenceDate,
            created: created.timeIntervalSinceReferenceDate,
            size: size, tags: tags, inlineTags: inlineTags, excerpt: excerpt, body: body, properties: properties,
            links: WikiLinks.targets(in: body), lockID: lockID)
    }

    private static func upsert(_ entry: Entry, in db: Database) throws {
        let tagsJSON = String(decoding: try encoder.encode(entry.tags), as: UTF8.self)
        let inlineTagsJSON = String(decoding: try encoder.encode(entry.inlineTags), as: UTF8.self)
        let propertiesJSON = Self.json(entry.properties)
        // An update keeps the row's rowid, which the text table goes by.
        try db.execute(sql: """
            INSERT INTO item (path, base, title, kind, modified, created, size, tags, inline_tags, excerpt, properties, lock_id)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET
                base = excluded.base, title = excluded.title, kind = excluded.kind,
                modified = excluded.modified, created = excluded.created, size = excluded.size,
                tags = excluded.tags, inline_tags = excluded.inline_tags,
                excerpt = excluded.excerpt, properties = excluded.properties, lock_id = excluded.lock_id
            """, arguments: [
                entry.path, entry.base, entry.title, entry.kind.rawValue, entry.modified,
                entry.created, entry.size, tagsJSON, inlineTagsJSON, entry.excerpt, propertiesJSON, entry.lockID,
            ])
        guard let rowid = try Int64.fetchOne(db, sql: "SELECT rowid FROM item WHERE path = ?", arguments: [entry.path]) else { return }
        try db.execute(sql: "DELETE FROM item_fts WHERE rowid = ?", arguments: [rowid])
        try db.execute(sql: "DELETE FROM link WHERE source = ?", arguments: [entry.path])
        for target in entry.links {
            try db.execute(sql: "INSERT INTO link (source, target) VALUES (?, ?)", arguments: [entry.path, target])
        }
        let props = entry.properties.properties
            .compactMap { $0.value.textValue }
            .joined(separator: " ")
        try db.execute(
            sql: "INSERT INTO item_fts (rowid, title, body, props) VALUES (?, ?, ?, ?)",
            arguments: [rowid, entry.title, entry.body, props])
    }

    /// Made once: one per row cost as much as the rest of reading it.
    private static let encoder = JSONEncoder()
    private static let sortedEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
    private static let decoder = JSONDecoder()

    /// How the `properties` column holds a frontmatter.
    private static func json(_ properties: Frontmatter) -> String {
        String(decoding: (try? sortedEncoder.encode(properties)) ?? Data(), as: UTF8.self)
    }

    private static func delete(path: String, in db: Database) throws {
        try db.execute(sql: "DELETE FROM item_fts WHERE rowid = (SELECT rowid FROM item WHERE path = ?)", arguments: [path])
        try db.execute(sql: "DELETE FROM item WHERE path = ?", arguments: [path])
        try db.execute(sql: "DELETE FROM link WHERE source = ?", arguments: [path])
    }

    /// A frontmatter from its `properties` column, read straight from its
    /// bytes: at launch every row is read, and `JSONDecoder`, or
    /// `JSONSerialization` with its casts, took half the time of reading
    /// the index. Anything not in the shape `json(_:)` writes goes the
    /// `Codable` way.
    static func properties(fromJSON json: String) -> Frontmatter {
        if json == #"{"properties":[]}"# { return Frontmatter() }
        var json = json
        if let read = json.withUTF8({ PropertiesJSON.read($0) }) { return read }
        return (try? decoder.decode(Frontmatter.self, from: Data(json.utf8))) ?? Frontmatter()
    }

    private static func item(from row: Row, store: VaultStore) -> BaseItem {
        let path: String = row["path"]
        let tagsJSON: String = row["tags"]
        let propertiesJSON: String = row["properties"]
        let tags = tagsJSON == "[]" ? [] : (try? decoder.decode([String].self, from: Data(tagsJSON.utf8))) ?? []
        let properties = Self.properties(fromJSON: propertiesJSON)
        let kindRaw: String = row["kind"]
        return BaseItem(
            id: path,
            url: store.fileURL(forRelativePath: path),
            title: row["title"],
            kind: ItemKind(rawValue: kindRaw) ?? .note,
            modified: Date(timeIntervalSinceReferenceDate: row["modified"]),
            created: Date(timeIntervalSinceReferenceDate: row["created"]),
            tags: tags,
            excerpt: row["excerpt"],
            properties: properties,
            lockID: row["lock_id"])
    }
}

/// A short plain-text preview of a note body for lists and cards: the
/// words only, without Markdown's marks, images, tables' lines or code.
public enum Excerpt {
    public static func make(from body: String, limit: Int = 220) -> String {
        var pieces: [String] = []
        var length = 0
        // The fence of the code or math block being skipped.
        var fence: String?
        for rawLine in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(open) { fence = nil }
                continue
            }
            if let open = ["```", "~~~", "$$"].first(where: { trimmed.hasPrefix($0) }) {
                if open != "$$" || trimmed == "$$" { fence = open }
                continue
            }
            let line = plain(trimmed)
            if line.isEmpty { continue }
            pieces.append(line)
            length += line.count + 1
            if length >= limit { break }
        }
        let joined = pieces.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) + "…" : joined
    }

    /// One line's words.
    public static func plain(_ line: String) -> String {
        // Most lines and table cells have no mark at all: only their
        // spaces change, and the 17 expressions below are not run.
        if !line.unicodeScalars.contains(where: marks.contains), line.first?.isNumber != true {
            return collapse(line)
        }
        // A table's line under its header, a line across the page, a comment.
        let whole = NSRange(location: 0, length: (line as NSString).length)
        if rule.firstMatch(in: line, range: whole) != nil { return "" }
        var text = line
        for (regex, template) in rules {
            text = regex.stringByReplacingMatches(
                in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
        }
        // A table's cells, side by side.
        if text.hasPrefix("|") {
            text = text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return collapse(text)
    }

    /// Every character a rule below starts from; a line without any is
    /// left as it is but for its spaces.
    private static let marks = CharacterSet(charactersIn: ">[]!#-*+_<%^~=`|")

    private static let spaces = try! NSRegularExpression(pattern: "\\s{2,}")

    private static func collapse(_ text: String) -> String {
        spaces.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static let rule = try! NSRegularExpression(pattern: "^(\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)+\\|?|\\|\\s*:?-+:?\\s*\\||[-*_](\\s*[-*_]){2,}|<!--.*-->|%%.*%%|\\^[\\w-]+)$")

    /// What each mark becomes, in order: the blocks' marks at the start of
    /// the line, then images and embeds, links, then the inline marks.
    private static let rules: [(NSRegularExpression, String)] = ([
        ("^(>\\s?)+", ""),
        ("^\\[![^\\]]+\\][+-]?\\s*", ""),
        ("^#{1,6}\\s+", ""),
        ("^([-*+]|\\d+[.)])\\s+(\\[[ xX]\\]\\s+)?", ""),
        ("!\\[\\[[^\\]]*\\]\\]", ""),
        ("!\\[[^\\]]*\\]\\([^)]*\\)", ""),
        ("\\[\\[[^\\]|]*\\|([^\\]]*)\\]\\]", "$1"),
        ("\\[\\[([^\\]#]*)(#[^\\]]*)?\\]\\]", "$1"),
        ("\\[([^\\]]*)\\]\\([^)]*\\)", "$1"),
        ("\\[\\^[^\\]]*\\]:?", ""),
        ("<[^>]+>", ""),
        ("%%[^%]*%%", ""),
        ("\\s\\^[\\w-]+$", ""),
        ("(\\*\\*|__|~~|==)", ""),
        ("(?<![\\w*])[*_](?=\\S)([^*_]+?)(?<=\\S)[*_](?![\\w*])", "$1"),
        ("`+", ""),
    ] as [(String, String)]).map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
}

/// A search as typed: words, `#tag` filters and `in:Base` filters.
/// A base name with spaces goes in quotes: `in:"Reading list"`.
public struct SearchQuery: Sendable, Equatable {
    public var terms: [String] = []
    public var tags: [String] = []
    public var bases: [String] = []

    public init(terms: [String] = [], tags: [String] = [], bases: [String] = []) {
        self.terms = terms
        self.tags = tags
        self.bases = bases
    }

    public var isEmpty: Bool { terms.isEmpty && tags.isEmpty && bases.isEmpty }

    public static func parse(_ text: String) -> SearchQuery {
        var query = SearchQuery()
        for token in tokens(text) {
            if token.hasPrefix("#"), token.count > 1 {
                query.tags.append(String(token.dropFirst()))
            } else if token.lowercased().hasPrefix("in:"), token.count > 3 {
                query.bases.append(String(token.dropFirst(3)))
            } else {
                query.terms.append(token)
            }
        }
        return query
    }

    /// Splits on spaces, keeping quoted parts together and dropping quotes.
    static func tokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for character in text {
            if character == "\"" {
                inQuotes.toggle()
            } else if character.isWhitespace, !inQuotes {
                if !current.isEmpty { tokens.append(current) }
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

/// A tag and how many notes have it.
public struct TagCount: Sendable, Hashable {
    public let name: String
    public let count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}
