import Foundation
import Yams

/// Makes bases out of a folder of Markdown notes or an Obsidian vault, in
/// an Agate vault. The source is only read: its notes and the files they
/// embed are copied, and only the copies change.
///
/// - Each folder of notes becomes a base at the top of the vault; a base
///   from inside a folder goes in the category of the folder at the top.
/// - Links by path (`[[Books/Dune]]`) become links by title (`[[Dune]]`),
///   and `#tags` written in the text are added to the note's tags.
/// - Images and PDFs a note embeds go in its base's `.assets/` folder.
/// - From Obsidian, also: the templates become the templates of the bases
///   they belong to, daily notes get a date, and views of Obsidian's own
///   bases (`.base` files) become views of the base they show.
/// - Canvases, drawings and files no note uses stay behind, listed in the
///   report.
public enum VaultConverter {
    // MARK: Which folders become bases

    /// Which folders of the source become bases. Every folder of notes by
    /// default; or only the folders at one depth, the notes of the folders
    /// below going into the base above them, with a Folder property that
    /// says where they were.
    public struct Structure: Sendable, Hashable {
        /// The depth of the folders that become bases, 1 for those at the
        /// top; nil makes a base of every folder of notes.
        public var baseLevel: Int?
        /// With `baseLevel` 2 or more: the bases of the same name under
        /// different folders above are one base, whose notes say in an
        /// Area property which folder they were in. Otherwise the folder at
        /// the top is the bases' collection.
        public var mergesAbove: Bool

        public static let everyFolder = Structure()

        public init(baseLevel: Int? = nil, mergesAbove: Bool = false) {
            self.baseLevel = baseLevel
            self.mergesAbove = mergesAbove
        }

        /// The property naming the folders under a base.
        public static let folderField = "folder"
        /// The property naming the folders above a merged base.
        public static let areaField = "area"
    }

    // MARK: What it would do

    public struct Plan: Sendable, Identifiable {
        public var source: URL
        public var isObsidian: Bool
        public var bases: [PlannedBase]
        /// Images and PDFs embedded in notes, which go in `.assets/`.
        public var attachmentCount: Int
        /// The names of the templates found.
        public var templates: [String]
        /// Files left behind, by path in the source.
        public var skipped: [String]
        /// Which folders became bases.
        public var structure: Structure = .everyFolder
        /// How deep the folders of notes go: 0 when every note is at the
        /// top, 1 for folders at the top, and so on.
        public var depth: Int = 0
        /// The source's folders, a parent before its children, each with
        /// what it becomes: the import's preview draws them as a tree.
        public var folders: [PlannedFolder] = []

        public var id: String { source.path }
        public var noteCount: Int { bases.reduce(0) { $0 + $1.noteCount } }
    }

    /// A folder of the source, as the preview's tree shows it.
    public struct PlannedFolder: Sendable, Hashable, Identifiable {
        /// What a folder becomes with the structure planned.
        public enum Role: Sendable, Hashable {
            /// A base, by its `PlannedBase.id`.
            case base(String)
            /// A value of the Folder property of the notes of a base, by
            /// the base's `PlannedBase.id`.
            case folder(String)
            /// A value of the Area property of the bases under it.
            case area
            /// The collection of the bases under it.
            case collection
            /// Only a step on the way to the folders under it.
            case none
        }

        /// The folder's path in the source.
        public var id: String
        public var name: String
        /// 0 for a folder at the top, 1 for one inside it, and so on.
        public var level: Int
        /// The notes right in the folder, not in the folders under it.
        public var noteCount: Int
        public var role: Role
    }

    /// A folder of notes, and the base it becomes.
    public struct PlannedBase: Sendable, Hashable, Identifiable {
        /// The folder's path in the source; "" for the notes at its top.
        public var id: String
        public var name: String
        public var category: String?
        public var noteCount: Int
        /// Images and PDFs of the folder no note embeds, kept as items.
        public var fileCount: Int
        /// The fields read from the notes' properties, most used first.
        public var fields: [FieldDefinition]
        /// Obsidian's daily notes, which get a date from their name.
        public var isJournal: Bool
    }

    /// What was done.
    public struct Report: Sendable, Equatable {
        /// The bases made, by their name in the vault.
        public var bases: [String] = []
        public var notes = 0
        public var files = 0
        public var attachments = 0
        public var linksRewritten = 0
        public var notesTagged = 0
        public var templates = 0
        public var views = 0
        public var skipped: [String] = []
        /// Templates no base was found for.
        public var unusedTemplates: [String] = []
        /// Note titles found in more than one base, which a `[[link]]`
        /// can no longer tell apart.
        public var duplicateTitles: [String] = []

        public init() {}
    }

    /// Whether a folder is an Obsidian vault.
    public static func isObsidianVault(_ folder: URL) -> Bool {
        FileIO.isDirectory(folder.appendingPathComponent(".obsidian", isDirectory: true))
    }

    /// Reads the source and says what converting it would make. `progress`
    /// hears how many of its notes are read, from the thread that reads
    /// them. Cancelling the task it runs in stops it.
    public static func plan(
        for source: URL, structure: Structure = .everyFolder,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
    ) throws -> Plan {
        let analysis = try Analysis(source: source, structure: structure, progress: progress)
        let referenced = Set(analysis.notes.flatMap(\.media))
        return Plan(
            source: source, isObsidian: analysis.settings != nil,
            bases: analysis.bases.map { base in
                var planned = base.planned
                planned.fileCount = base.media.filter { !referenced.contains($0) }.count
                return planned
            },
            attachmentCount: referenced.count,
            templates: analysis.templates.map(\.name),
            skipped: analysis.skipped(referenced: referenced),
            structure: structure, depth: analysis.depth, folders: analysis.folders)
    }

    /// Converts the source into the vault of `store`, for the bases in
    /// `bases` (by `PlannedBase.id`, as planned with the same structure),
    /// or all of them. `progress` hears how many of the notes and files
    /// to copy are copied, from the thread that copies them: at the start,
    /// every half percent or so, and at the end. Cancelling the task it runs
    /// in stops it, and leaves nothing of it in the vault.
    @discardableResult
    public static func convert(
        _ source: URL, into store: VaultStore, bases chosenIDs: Set<String>? = nil, structure: Structure = .everyFolder,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
    ) throws -> Report {
        // Read again and again while planning, never once imported.
        defer { Reading.cache.clear() }
        let analysis = try Analysis(source: source, structure: structure)
        var report = Report()
        let chosen = analysis.bases.filter { chosenIDs?.contains($0.planned.id) ?? true }
        let chosenFolders = Set(chosen.map(\.planned.id))
        let referenced = Set(analysis.notes.filter { chosenFolders.contains($0.folder) }.flatMap(\.media))

        // What there is to copy: the notes, the files they embed, and the
        // files no note embeds.
        let total = analysis.notes.filter { chosenFolders.contains($0.folder) }.count
            + referenced.count
            + chosen.reduce(0) { sum, base in sum + base.media.filter { !referenced.contains($0) }.count }
        let step = max(1, total / 200)
        var done = 0
        func advance(by count: Int = 1) {
            let before = done
            done += count
            if done / step > before / step || done == total { progress?(done, total) }
        }
        progress?(0, total)
        // The pictures and PDFs to copy, asked for together as the notes were.
        let wanted = referenced.union(chosen.flatMap(\.media)).compactMap(analysis.mediaURL)
        Analysis.bringFromICloud(wanted, in: analysis.root)

        // The bases' folders, named so none takes the place of another.
        var taken = Set(try FileManager.default.contentsOfDirectory(atPath: store.root.path).map { $0.lowercased() })
        var folderOf: [String: URL] = [:]
        var nameOf: [String: String] = [:]
        for base in chosen {
            let name = freeName(base.planned.name, taken: &taken)
            folderOf[base.planned.id] = store.root.appendingPathComponent(name, isDirectory: true)
            nameOf[base.planned.id] = name
        }

        // The names taken in the folders made here, which hold nothing else:
        // no need to ask the disk for each.
        var namesIn: [URL: Set<String>] = [:]
        func freeURL(in folder: URL, name: String) -> URL {
            let ns = name as NSString
            func key(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }
            let free = VaultStore.freeName(ns.deletingPathExtension, extension: ns.pathExtension) {
                namesIn[folder]?.contains(key($0)) ?? false
            }
            namesIn[folder, default: []].insert(key(free))
            return folder.appendingPathComponent(free)
        }

        // Each embedded file goes in the assets of the first base using it.
        var placed: [String: (folder: String, name: String)] = [:]
        func place(_ media: String, for folder: String) throws -> (folder: String, name: String)? {
            if let spot = placed[media] { return spot }
            guard let base = folderOf[folder], let source = analysis.mediaURL(media) else { return nil }
            let assets = base.appendingPathComponent(VaultLayout.assetsDirectory, isDirectory: true)
            if namesIn[assets] == nil { try FileIO.createDirectory(assets) }
            let target = freeURL(in: assets, name: source.lastPathComponent)
            try Task.checkCancellation()
            try FileManager.default.copyItem(at: source, to: target)
            FileIO.copyDates(from: source, to: target)
            report.attachments += 1
            advance()
            placed[media] = (folder, target.lastPathComponent)
            return placed[media]
        }

        var titles: [String: Int] = [:]
        var unused = analysis.templates
        let notesOf = Dictionary(grouping: analysis.notes, by: \.folder)
        // The folders are the import's own: were a file not to be read, or
        // the disk full, none stays behind, half filled.
        var made: [URL] = []
        do {
            for base in chosen {
                guard let folder = folderOf[base.planned.id] else { continue }
                try FileIO.createDirectory(folder)
                made.append(folder)
                // The fields made of single values, whose one-value lists the
                // notes now write as that value.
                let singleValued = Set(base.planned.fields.filter { $0.type != .multiSelect && $0.id.lowercased() != "tags" }.map(\.id))
                let id = base.planned.id
                let isJournal = base.planned.isJournal
                // The files they embed and their names first, in their
                // order; then they are written side by side.
                let notes = notesOf[id] ?? []
                var targets: [URL] = []
                for note in notes {
                    for media in note.media { _ = try place(media, for: id) }
                    targets.append(freeURL(in: folder, name: note.url.lastPathComponent))
                    titles[note.title.lowercased(), default: 0] += 1
                }
                let spots = placed
                let names = targets
                var copied = 0
                let results = try SideBySide.map(notes.count, advanced: { count in
                    advance(by: count - copied)
                    copied = count
                }) { index -> (links: Int, addedTags: Bool) in
                    let note = notes[index]
                    let converted = note.converted(isJournal: isJournal, singleValued: singleValued) { media in
                        guard let spot = spots[media] else { return nil }
                        return (spot.name, spot.folder == id)
                    }
                    if converted.changed {
                        // The folder is the import's own: no one else to
                        // wait for, as a coordinated write does.
                        try Data(converted.text.utf8).write(to: names[index], options: .atomic)
                    } else {
                        try FileManager.default.copyItem(at: note.url, to: names[index])
                    }
                    // It is as old as its source, not as the import.
                    FileIO.copyDates(from: note.url, to: names[index])
                    return (converted.linksRewritten, converted.addedTags)
                }
                report.linksRewritten += results.reduce(0) { $0 + $1.links }
                report.notesTagged += results.filter { $0.addedTags }.count
                report.notes += notes.count
                for media in base.media where !referenced.contains(media) {
                    guard let source = analysis.mediaURL(media) else { continue }
                    try Task.checkCancellation()
                    let target = freeURL(in: folder, name: source.lastPathComponent)
                    try FileManager.default.copyItem(at: source, to: target)
                    FileIO.copyDates(from: source, to: target)
                    report.files += 1
                    advance()
                }
            }

            // A file a note names but the source lacks is not copied: done all the same.
            if done < total { progress?(total, total) }

            // The bases' settings: fields, views, templates.
            var config = try store.vaultConfig()
            let obsidianBases = analysis.obsidianBases()
            for base in chosen {
                guard let folder = folderOf[base.planned.id], let name = nameOf[base.planned.id] else { continue }
                var baseConfig = VaultImporter.config(for: ImportCandidate(
                    id: name, name: name, itemCount: base.planned.noteCount, fields: base.planned.fields, sourcePath: name))
                // A base Obsidian already shows gets its views, not the default ones.
                let views = analysis.views(for: base, in: obsidianBases)
                if !views.isEmpty { baseConfig.views = [] }
                let templates = analysis.templates(for: base)
                unused.removeAll { used in templates.contains { $0.url == used.url } }
                baseConfig.templates = templates.map { NamedTemplate(name: $0.name, text: $0.text) }
                report.templates += templates.count
                for view in views {
                    var view = view
                    view.id = freeViewID(view.id, in: baseConfig.views)
                    baseConfig.views.append(view)
                    report.views += 1
                }
                try store.saveBaseConfig(baseConfig, at: folder)
                if let category = base.planned.category {
                    config.addCategory(category)
                    let existing = config.categories.first { $0.name.lowercased() == category.lowercased() }?.name ?? category
                    config.add(base: name, to: existing)
                } else if !config.baseOrder.contains(name) {
                    config.baseOrder.append(name)
                }
                report.bases.append(name)
            }
            try Task.checkCancellation()
            try store.saveVaultConfig(config)
        } catch {
            for folder in made { try? FileManager.default.removeItem(at: folder) }
            throw error
        }

        report.skipped = analysis.skipped(referenced: referenced)
        report.unusedTemplates = unused.map(\.name)
        report.duplicateTitles = analysis.notes
            .filter { chosenFolders.contains($0.folder) && (titles[$0.title.lowercased()] ?? 0) > 1 }
            .map(\.title)
            .reduce(into: [String]()) { list, title in if !list.contains(title) { list.append(title) } }
        return report
    }

    /// Makes a vault at `root` from the chosen folders of the source. When
    /// that fails or is cancelled, a folder made for it is not left behind.
    public static func createVault(
        at root: URL, from source: URL, bases: Set<String>? = nil, structure: Structure = .everyFolder,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
    ) throws -> Report {
        let isNew = !FileIO.exists(root)
        do {
            let store = try VaultStore.create(at: root)
            return try convert(source, into: store, bases: bases, structure: structure, progress: progress)
        } catch {
            if isNew { try? FileManager.default.removeItem(at: root) }
            throw error
        }
    }

    // MARK: Names

    private static func freeName(_ name: String, taken: inout Set<String>) -> String {
        let clean = (try? VaultStore.sanitize(name)) ?? "Notes"
        let candidate = VaultStore.freeName(clean) { taken.contains($0.lowercased()) }
        taken.insert(candidate.lowercased())
        return candidate
    }

    private static func freeViewID(_ id: String, in views: [ViewConfig]) -> String {
        var candidate = id
        var counter = 2
        while views.contains(where: { $0.id == candidate }) {
            candidate = "\(id)-\(counter)"
            counter += 1
        }
        return candidate
    }
}

// MARK: - Reading the source

extension VaultConverter {
    /// What `.obsidian/` says about the vault.
    struct ObsidianSettings {
        var attachments: String?
        var templates: String?
        /// A template for the new notes of a folder, from Templater.
        var folderTemplates: [(folder: String, template: String)] = []
        var dailyNotes: String?
        /// The type Obsidian gives each property: `text`, `multitext`,
        /// `number`, `checkbox`, `date`, `datetime`, `tags` or `aliases`.
        var types: [String: String] = [:]

        init(vault: URL) {
            let folder = vault.appendingPathComponent(".obsidian", isDirectory: true)
            func json(_ path: String) -> [String: Any] {
                guard let data = try? Data(contentsOf: folder.appendingPathComponent(path)),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { return [:] }
                return object
            }
            func path(_ value: Any?) -> String? {
                guard let text = (value as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !text.isEmpty,
                      text != "." else { return nil }
                return text.hasPrefix("./") ? String(text.dropFirst(2)) : text
            }
            attachments = path(json("app.json")["attachmentFolderPath"])
            types = json("types.json")["types"] as? [String: String] ?? [:]
            let templater = json("plugins/templater-obsidian/data.json")
            templates = path(json("templates.json")["folder"]) ?? path(templater["templates_folder"])
            for entry in templater["folder_templates"] as? [[String: Any]] ?? [] {
                if let folder = (entry["folder"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
                   let template = path(entry["template"]) {
                    folderTemplates.append((folder, template))
                }
            }
            if FileIO.exists(folder.appendingPathComponent("daily-notes.json")) {
                dailyNotes = path(json("daily-notes.json")["folder"])
            }
        }
    }

    struct Template {
        var url: URL
        /// Its path in the source, without `.md`.
        var path: String
        var name: String
        /// In Agate's placeholders.
        var text: String
        var keys: Set<String>
    }

    struct SourceBase {
        var planned: PlannedBase
        /// Images and PDFs in its folder, by path in the source.
        var media: [String]
    }

    /// The whole source, read once.
    struct Analysis {
        let root: URL
        let settings: ObsidianSettings?
        var bases: [SourceBase] = []
        var notes: [SourceNote] = []
        var templates: [Template] = []
        var baseFiles: [URL] = []
        /// Images and PDFs by path, and their paths by lowercased name.
        var media: [String: URL] = [:]
        var mediaByName: [String: [String]] = [:]
        var others: [String] = []
        /// The folders whose notes went into a base, as in the source.
        var noteFolders = Set<String>()
        var depth = 0
        var folders: [PlannedFolder] = []

        init(
            source: URL, structure: Structure = .everyFolder,
            progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
        ) throws {
            root = source.standardizedFileURL
            settings = VaultConverter.isObsidianVault(root) ? ObsidianSettings(vault: root) : nil
            let templatesFolder = settings?.templates
            var notesByFolder: [String: [URL]] = [:]
            var mediaByFolder: [String: [String]] = [:]

            // Read with the listing, not asked for file by file.
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { return }
            var listed = 0
            for case let url as URL in enumerator {
                listed += 1
                if listed.isMultiple(of: 256) { try Task.checkCancellation() }
                let path = Self.relative(url, to: root)
                let values = try? url.resourceValues(forKeys: keys)
                if values?.isDirectory ?? FileIO.isDirectory(url) || (values?.isSymbolicLink == true && FileIO.isDirectory(url)) {
                    // A code project's dependencies hold thousands of files
                    // and READMEs that are no one's notes: not read at all.
                    if Self.isTooling(url) {
                        enumerator.skipDescendants()
                        continue
                    }
                    // A base or an Agate vault inside is left alone.
                    if FileIO.exists(url.appendingPathComponent(VaultLayout.baseConfigFile)) {
                        others.append(path + "/")
                        enumerator.skipDescendants()
                    }
                    continue
                }
                let folder = (path as NSString).deletingLastPathComponent
                let ext = url.pathExtension.lowercased()
                let isTemplate = templatesFolder.map { path.hasPrefix($0 + "/") } ?? false
                switch ext {
                case "md":
                    if isTemplate {
                        if let template = Self.template(at: url, path: path) { templates.append(template) }
                    } else if url.lastPathComponent.lowercased().hasSuffix(".excalidraw.md") {
                        others.append(path)
                    } else {
                        notesByFolder[folder, default: []].append(url)
                    }
                case _ where ext == "pdf" || VaultLayout.imageExtensions.contains(ext):
                    media[path] = url
                    mediaByName[url.lastPathComponent.lowercased(), default: []].append(path)
                    mediaByFolder[folder, default: []].append(path)
                case "base" where settings != nil:
                    baseFiles.append(url)
                default:
                    if url.lastPathComponent != VaultLayout.baseConfigFile { others.append(path) }
                }
            }
            for key in mediaByName.keys { mediaByName[key]?.sort() }

            // The notes read and parsed side by side, once.
            let noteURLs = notesByFolder.values.flatMap { $0 }
            Self.bringFromICloud(noteURLs, in: root)
            progress?(0, noteURLs.count)
            let read = try SideBySide.map(noteURLs.count, advanced: { progress?($0, noteURLs.count) }) { index in
                (url: noteURLs[index], reading: Reading.cache.reading(of: noteURLs[index]))
            }
            let readings = Dictionary(read.map { ($0.url, $0.reading) }, uniquingKeysWith: { first, _ in first })

            // The bases, the top's notes first, then folder by folder.
            let folders = notesByFolder.keys.sorted { lhs, rhs in
                lhs.isEmpty != rhs.isEmpty ? lhs.isEmpty : lhs.localizedStandardCompare(rhs) == .orderedAscending
            }
            noteFolders = Set(folders)
            depth = folders.map { $0.split(separator: "/").count }.max() ?? 0
            self.folders = Self.tree(of: notesByFolder.mapValues(\.count), structure: structure)
            var groups: [Group] = []
            var names = Set<String>()
            for folder in folders {
                let spot = Self.spot(of: folder, in: folders, structure: structure)
                if let index = groups.firstIndex(where: { $0.id == spot.id }) {
                    groups[index].folders.append((folder, spot.extra))
                    continue
                }
                var name = spot.name
                if names.contains(name.lowercased()), let parent = spot.parent { name = "\(name) (\(parent))" }
                names.insert(name.lowercased())
                groups.append(Group(id: spot.id, name: name, category: spot.category, folders: [(folder, spot.extra)]))
            }
            for group in groups {
                let isJournal = settings?.dailyNotes.map { $0 == group.id } ?? false
                var sourceNotes: [SourceNote] = []
                var groupMedia: [String] = []
                for (folder, extra) in group.folders {
                    let urls = (notesByFolder[folder] ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                    for url in urls {
                        guard let reading = readings[url] ?? nil else { continue }
                        var note = SourceNote(url: url, folder: group.id, reading: reading, extra: extra)
                        for reference in note.references where note.mediaByReference[reference] == nil {
                            if let path = resolve(reference, from: folder) { note.mediaByReference[reference] = path }
                        }
                        note.media = note.references.compactMap { note.mediaByReference[$0] }
                        sourceNotes.append(note)
                    }
                    groupMedia += mediaByFolder[folder] ?? []
                }
                var fields = VaultImporter.inferFields(from: sourceNotes.map(\.parsed), declared: settings?.types ?? [:])
                // The folders' properties last, Area before Folder, whatever
                // the notes' order: they say where a note was, not what it is.
                if sourceNotes.contains(where: \.hasExtra) {
                    let moved = [Structure.areaField, Structure.folderField].compactMap { id in fields.first { $0.id == id } }
                    fields.removeAll { field in moved.contains { $0.id == field.id } }
                    fields += moved
                }
                if isJournal, !fields.contains(where: { $0.id == "date" }) {
                    fields.insert(FieldDefinition(id: "date", name: "Date", type: .date), at: 0)
                }
                bases.append(SourceBase(
                    planned: PlannedBase(
                        id: group.id, name: group.name, category: group.category, noteCount: sourceNotes.count,
                        fileCount: 0, fields: fields, isJournal: isJournal),
                    media: groupMedia))
                notes += sourceNotes
            }
        }

        /// Asks iCloud at once for the files that are not on this device
        /// yet: read one after the other, each would wait for its own.
        static func bringFromICloud(_ files: [URL], in root: URL) {
            guard FileManager.default.isUbiquitousItem(at: root) else { return }
            for url in files {
                let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
                if status == .notDownloaded { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
            }
        }

        /// The notes of one base, from one folder of the source or several.
        struct Group {
            let id: String
            let name: String
            let category: String?
            var folders: [(folder: String, extra: [(String, String)])]
        }

        /// Which base the notes of `folder` go in, and the properties they
        /// get for the folders that are not bases.
        static func spot(of folder: String, in folders: [String], structure: Structure)
            -> (id: String, name: String, category: String?, parent: String?, extra: [(String, String)]) {
            let parts = folder.split(separator: "/").map(String.init)
            let parent = parts.count > 1 ? parts[parts.count - 2] : nil
            guard let level = structure.baseLevel, parts.count >= level, level >= 1 else {
                // Every folder of notes is a base; one from inside a folder,
                // or with bases below, goes in the collection of the top one.
                // Bases merged across the folders above have no collections,
                // so a folder above them with notes of its own has none either.
                let hasBasesBelow = folders.contains { $0.hasPrefix(folder + "/") }
                let isMerged = structure.mergesAbove && (structure.baseLevel ?? 0) > 1
                let category = !isMerged && (parts.count > 1 || (parts.count == 1 && hasBasesBelow)) ? parts.first : nil
                return (folder, parts.last ?? "Notes", category, parent, [])
            }
            var extra: [(String, String)] = []
            if parts.count > level {
                extra.append((Structure.folderField, parts[level...].joined(separator: " / ")))
            }
            let name = parts[level - 1]
            if structure.mergesAbove, level > 1 {
                extra.append((Structure.areaField, parts[..<(level - 1)].joined(separator: " / ")))
                return ("*/" + name.lowercased(), name, nil, nil, extra)
            }
            return (parts[..<level].joined(separator: "/"), name, level > 1 ? parts.first : nil,
                    level > 1 ? parts[level - 2] : nil, extra)
        }

        /// The folders of notes and those above them, a parent before its
        /// children, each with what it becomes.
        static func tree(of noteCounts: [String: Int], structure: Structure) -> [PlannedFolder] {
            let noteFolders = noteCounts.keys.filter { !$0.isEmpty }.sorted()
            var paths = Set<String>()
            for folder in noteFolders {
                let parts = folder.split(separator: "/")
                for end in 1...parts.count { paths.insert(parts[..<end].joined(separator: "/")) }
            }
            let collections = Set(noteFolders.compactMap { spot(of: $0, in: noteFolders, structure: structure).category })
            let ordered = paths.sorted { lhs, rhs in
                lhs.split(separator: "/").map(String.init).lexicographicallyPrecedes(rhs.split(separator: "/").map(String.init)) {
                    $0.localizedStandardCompare($1) == .orderedAscending
                }
            }
            return ordered.map { path in
                let parts = path.split(separator: "/").map(String.init)
                let role: PlannedFolder.Role
                if noteCounts[path] != nil {
                    let spot = spot(of: path, in: noteFolders, structure: structure)
                    role = spot.extra.contains { $0.0 == Structure.folderField } ? .folder(spot.id) : .base(spot.id)
                } else if let level = structure.baseLevel, parts.count >= level {
                    let isMerged = structure.mergesAbove && level > 1
                    let id = isMerged ? "*/" + parts[level - 1].lowercased() : parts[..<level].joined(separator: "/")
                    role = parts.count == level ? .base(id) : .folder(id)
                } else if structure.mergesAbove, (structure.baseLevel ?? 0) > 1 {
                    role = .area
                } else {
                    role = collections.contains(path) ? .collection : .none
                }
                return PlannedFolder(id: path, name: parts.last ?? path, level: parts.count - 1,
                                     noteCount: noteCounts[path] ?? 0, role: role)
            }
        }

        /// Folders a code project fills with what it downloads or builds:
        /// JavaScript packages, Python environments and caches.
        static let toolingFolders: Set<String> = ["node_modules", "venv", "__pycache__", "site-packages", "bower_components"]

        /// Whether a folder is one of `toolingFolders`, or a Python
        /// environment under another name.
        static func isTooling(_ folder: URL) -> Bool {
            toolingFolders.contains(folder.lastPathComponent)
                || FileIO.exists(folder.appendingPathComponent("pyvenv.cfg"))
        }

        static func relative(_ url: URL, to root: URL) -> String {
            let base = root.path.hasSuffix("/") ? root.path : root.path + "/"
            let listed = url.path
            if listed.hasPrefix(base) { return String(listed.dropFirst(base.count)) }
            let path = url.standardizedFileURL.path
            return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : url.lastPathComponent
        }

        func mediaURL(_ path: String) -> URL? { media[path] }

        /// The image or PDF a note means by `reference`, as Obsidian finds
        /// it: from the note's folder, from the top, in the attachments
        /// folder, then by name anywhere, nearest first.
        func resolve(_ reference: String, from folder: String) -> String? {
            let decoded = reference.removingPercentEncoding ?? reference
            let ext = (decoded as NSString).pathExtension.lowercased()
            guard ext == "pdf" || VaultLayout.imageExtensions.contains(ext) else { return nil }
            func normalized(_ path: String) -> String {
                var parts: [String] = []
                for part in path.split(separator: "/") {
                    if part == "." { continue }
                    if part == ".." { _ = parts.popLast() } else { parts.append(String(part)) }
                }
                return parts.joined(separator: "/")
            }
            var candidates = [normalized(folder.isEmpty ? decoded : folder + "/" + decoded), normalized(decoded)]
            if let attachments = settings?.attachments { candidates.append(normalized(attachments + "/" + decoded)) }
            if let found = candidates.first(where: { media[$0] != nil }) { return found }
            let named = mediaByName[(decoded as NSString).lastPathComponent.lowercased()] ?? []
            return named.first { ($0 as NSString).deletingLastPathComponent == folder } ?? named.first
        }

        /// What is left behind: canvases, drawings, other files, and the
        /// images and PDFs of folders without notes that no note uses.
        func skipped(referenced: Set<String>) -> [String] {
            let unused = media.keys.filter { path in
                !referenced.contains(path) && !noteFolders.contains((path as NSString).deletingLastPathComponent)
            }
            return (others + unused).sorted()
        }

        // MARK: Templates

        static func template(at url: URL, path: String) -> Template? {
            guard let raw = try? FileIO.readSourceString(url) else { return nil }
            let text = VaultConverter.agatePlaceholders(raw)
            let keys = Set(NoteCodec.decode(NoteTemplate.normalize(text)).frontmatter.keys.map { $0.lowercased() })
                .subtracting(["created", "tags", "aliases"])
            return Template(
                url: url, path: (path as NSString).deletingPathExtension,
                name: url.deletingPathExtension().lastPathComponent, text: text, keys: keys)
        }

        /// The templates of a base: those Templater gives its folder, then
        /// those named after it, then those whose properties are mostly
        /// the base's fields. Each template goes to its best base only.
        func templates(for base: SourceBase) -> [Template] {
            templates.filter { owner(of: $0) == base.planned.id }
        }

        private func owner(of template: Template) -> String? {
            let folders = bases.map(\.planned)
            if let rule = settings?.folderTemplates.first(where: { ($0.template as NSString).deletingPathExtension == template.path }),
               folders.contains(where: { $0.id == rule.folder }) {
                return rule.folder
            }
            let name = Self.simplified(template.name)
            if let base = folders.first(where: { base in
                let other = Self.simplified(base.name)
                return other == name || (min(other.count, name.count) >= 4 && (other.hasPrefix(name) || name.hasPrefix(other)))
            }) {
                return base.id
            }
            guard template.keys.count >= 2 else { return nil }
            let scored = folders.map { base -> (String, Double) in
                let fields = Set(base.fields.map { $0.id.lowercased() })
                return (base.id, Double(template.keys.intersection(fields).count) / Double(template.keys.count))
            }
            guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 0.6 else { return nil }
            return best.0
        }

        /// "Livres", "Template - Livre" and "livre" all read "livre".
        static func simplified(_ name: String) -> String {
            var text = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            for word in ["template", "modele", "model"] { text = text.replacingOccurrences(of: word, with: "") }
            text = text.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            if text.count > 3, text.hasSuffix("s") || text.hasSuffix("x") { text.removeLast() }
            return text
        }

        // MARK: Obsidian's bases

        /// The `.base` files, read.
        func obsidianBases() -> [(url: URL, object: [String: Any])] {
            baseFiles.compactMap { url in
                guard let text = try? FileIO.readSourceString(url), YAMLLimits.compose(text) != nil,
                      let object = try? Yams.load(yaml: text) as? [String: Any]
                else { return nil }
                return (url, object)
            }
        }

        /// The views of the `.base` files that show this base's folder: a
        /// view's own `file.inFolder` says which, or else its file's, or
        /// else the folder the file is in.
        func views(for base: SourceBase, in obsidianBases: [(url: URL, object: [String: Any])]) -> [ViewConfig] {
            obsidianBases.flatMap { url, object in
                let folder = ObsidianBase.folder(of: object["filters"])
                    ?? (Self.relative(url, to: root) as NSString).deletingLastPathComponent
                let known = Set(base.planned.fields.map(\.id) + ViewEngine.builtInFields.map(\.id))
                return ObsidianBase.views(of: object, known: known, file: url.deletingPathExtension().lastPathComponent) { view in
                    (ObsidianBase.folder(of: view["filters"]) ?? folder) == base.planned.id
                }
            }
        }
    }
}

// MARK: - A note being converted

extension VaultConverter {
    struct SourceNote {
        let url: URL
        let folder: String
        let text: String
        /// Its properties, with the tags written in its text.
        let parsed: Note
        let addedTags: [String]
        /// Images and PDFs it embeds or points to, as written.
        let references: [String]
        /// The same, by path in the source.
        var media: [String] = []
        /// The path in the source each reference leads to; a reference to
        /// a file that is not there has none.
        var mediaByReference: [String: String] = [:]

        var title: String { url.deletingPathExtension().lastPathComponent }

        /// Properties it gets for the folders that are not bases.
        let hasExtra: Bool

        init(url: URL, folder: String, reading: Reading, extra: [(String, String)] = []) {
            self.url = url
            self.folder = folder
            self.text = reading.text
            var note = reading.note
            var hasExtra = false
            for (key, value) in extra where note.frontmatter[key] == nil {
                note.frontmatter[key] = .text(value)
                hasExtra = true
            }
            self.hasExtra = hasExtra
            parsed = note
            addedTags = reading.addedTags
            references = reading.references
        }

        struct Converted {
            var text: String
            var changed: Bool
            var linksRewritten: Int
            var addedTags: Bool
        }

        /// The note's text in the vault. `spot` gives the file name of an
        /// embedded file in `.assets/`, and whether that is its own base's.
        func converted(
            isJournal: Bool, singleValued: Set<String> = [], spot: (String) -> (name: String, isOwnBase: Bool)?
        ) -> Converted {
            var note = parsed
            var changed = !addedTags.isEmpty || hasExtra
            for property in note.frontmatter.properties where singleValued.contains(property.key) {
                guard case .list = property.value else { continue }
                note.frontmatter[property.key] = VaultImporter.single(property.value) ?? .null
                changed = true
            }
            if isJournal, note.frontmatter["date"] == nil,
               let day = title.range(of: "^\\d{4}-\\d{2}-\\d{2}", options: .regularExpression) {
                note.frontmatter["date"] = .text(String(title[day]))
                changed = true
            }
            let rewritten = Inline.rewrite(note.body) { reference in
                guard let path = resolve(reference) else { return nil }
                return spot(path)
            }
            if rewritten.count > 0 {
                note.body = rewritten.text
                changed = true
            }
            guard changed, let encoded = try? NoteCodec.encode(note) else {
                return Converted(text: text, changed: false, linksRewritten: 0, addedTags: false)
            }
            return Converted(text: encoded, changed: true, linksRewritten: rewritten.count, addedTags: !addedTags.isEmpty)
        }

        private func resolve(_ reference: String) -> String? {
            mediaByReference[reference]
        }
    }

    /// A note of the source, read and parsed once: the structure can be
    /// changed in the preview and the source read again at once, even with
    /// thousands of notes.
    struct Reading: Sendable {
        let text: String
        /// Its properties, with the tags written in its text.
        let note: Note
        let addedTags: [String]
        /// Images and PDFs it embeds or points to, as written.
        let references: [String]

        init(text: String) {
            self.text = text
            var note = NoteCodec.decode(text)
            // Found once for both, in a note that has tags or links.
            let code = note.body.contains("#") || note.body.contains("[") ? Inline.codeRanges(in: note.body) : []
            let inline = Inline.tags(in: note.body, code: code)
            let known = Set(note.tags.map { $0.lowercased() })
            var added: [String] = []
            for tag in inline where !known.contains(tag.lowercased()) && !added.contains(where: { $0.lowercased() == tag.lowercased() }) {
                added.append(tag)
            }
            if !added.isEmpty { note.tags += added }
            self.note = note
            addedTags = added
            var references = Inline.mediaReferences(in: note.body, code: code)
            for property in note.frontmatter.properties {
                for value in property.value.listValue {
                    references += Inline.mediaReferences(in: value)
                }
            }
            self.references = references
        }

        static let cache = ReadingCache()
    }

    /// The notes last read, by path, while their file is unchanged.
    final class ReadingCache: @unchecked Sendable {
        private let lock = NSLock()
        private var readings: [String: (date: Date?, reading: Reading)] = [:]

        func clear() {
            lock.lock()
            readings = [:]
            lock.unlock()
        }

        func reading(of url: URL) -> Reading? {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            lock.lock()
            let kept = readings[url.path]
            lock.unlock()
            if let kept, kept.date == date, date != nil { return kept.reading }
            guard let text = try? FileIO.readSourceString(url) else { return nil }
            let reading = Reading(text: text)
            lock.lock()
            // A few thousand notes at most: the last sources imported.
            if readings.count > 20_000 { readings.removeAll() }
            readings[url.path] = (date, reading)
            lock.unlock()
            return reading
        }
    }

    /// Obsidian's placeholders, written as Agate's.
    static func agatePlaceholders(_ text: String) -> String {
        var result = text
        let rules: [(String, String)] = [
            ("\\{\\{\\s*date(:[^}]*)?\\s*\\}\\}", "{{date}}"),
            ("\\{\\{\\s*time(:[^}]*)?\\s*\\}\\}", "{{time}}"),
            ("\\{\\{\\s*title\\s*\\}\\}", "{{title}}"),
            ("<%[-_]?\\s*tp\\.file\\.title\\s*[-_]?%>", "{{title}}"),
            ("<%[-_]?\\s*tp\\.(date\\.now|file\\.creation_date)\\([^%]*\\)\\s*[-_]?%>", "{{date}}"),
        ]
        for (pattern, replacement) in rules {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return result
    }
}

// MARK: - Links, embeds and tags in a note's text

extension VaultConverter {
    enum Inline {
        private static let wiki = try! NSRegularExpression(pattern: "(!?)\\[\\[([^\\]\\n]+)\\]\\]")
        private static let markdown = try! NSRegularExpression(pattern: "(!?)\\[([^\\]\\n]*)\\]\\(<?([^)\\s>]+)>?\\)")
        private static let tag = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_/&#\\]])#([\\p{L}\\p{N}_/-]+)")
        private static let fence = try! NSRegularExpression(pattern: "(?m)^(```|~~~)[^\\n]*\\n[\\s\\S]*?^\\1[^\\n]*$")
        private static let code = try! NSRegularExpression(pattern: "`[^`\\n]*`")

        private static func isMedia(_ path: String) -> Bool {
            let ext = ((path.removingPercentEncoding ?? path) as NSString).pathExtension.lowercased()
            return ext == "pdf" || VaultLayout.imageExtensions.contains(ext)
        }

        private static func isLocal(_ link: String) -> Bool {
            let lower = link.lowercased()
            return !lower.contains("://") && !lower.hasPrefix("mailto:") && !lower.hasPrefix("#")
        }

        /// The ranges of code, where nothing is read or rewritten.
        static func codeRanges(in text: String) -> [NSRange] {
            guard text.contains("`") || text.contains("~~~") else { return [] }
            let range = NSRange(location: 0, length: (text as NSString).length)
            return (fence.matches(in: text, range: range) + code.matches(in: text, range: range)).map(\.range)
        }

        private static func outsideCode(_ matches: [NSTextCheckingResult], code: [NSRange]) -> [NSTextCheckingResult] {
            matches.filter { match in !code.contains { NSIntersectionRange($0, match.range).length > 0 } }
        }

        static func tags(in text: String, code: [NSRange]? = nil) -> [String] {
            guard text.contains("#") else { return [] }
            let ns = text as NSString
            let found = outsideCode(tag.matches(in: text, range: NSRange(location: 0, length: ns.length)), code: code ?? codeRanges(in: text))
            return found.compactMap { match in
                let name = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: "/-"))
                // A tag needs something else than digits, as in Obsidian.
                return name.isEmpty || name.allSatisfy(\.isNumber) ? nil : name
            }
        }

        /// The images and PDFs a text embeds or links to, as written.
        static func mediaReferences(in text: String, code: [NSRange]? = nil) -> [String] {
            guard text.contains("[") else { return [] }
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            let code = code ?? codeRanges(in: text)
            var references: [String] = []
            for match in outsideCode(wiki.matches(in: text, range: range), code: code) {
                let target = WikiLinks.target(of: ns.substring(with: match.range(at: 2)))
                if isMedia(target) { references.append(target) }
            }
            for match in outsideCode(markdown.matches(in: text, range: range), code: code) {
                let link = ns.substring(with: match.range(at: 3))
                if isLocal(link), isMedia(link) { references.append(link) }
            }
            return references
        }

        /// Links by path become links by title, a link to a `.md` file a
        /// `[[link]]`, and embeds point to where `spot` put the file.
        static func rewrite(_ text: String, spot: (String) -> (name: String, isOwnBase: Bool)?) -> (text: String, count: Int) {
            guard text.contains("[") else { return (text, 0) }
            var result = text
            var count = 0
            let code = codeRanges(in: text)
            // Replaced from the end, so earlier ranges stay right.
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            var replacements: [(NSRange, String)] = []
            for match in outsideCode(wiki.matches(in: text, range: range), code: code) {
                let isEmbed = match.range(at: 1).length > 0
                let inner = ns.substring(with: match.range(at: 2))
                let target = WikiLinks.target(of: inner)
                let suffix = String(inner[(inner.range(of: target)?.upperBound ?? inner.startIndex)...])
                if isMedia(target) {
                    guard let spot = spot(target) else { continue }
                    if spot.name != (target as NSString).lastPathComponent || target.contains("/") {
                        replacements.append((match.range, "\(isEmbed ? "!" : "")[[\(spot.name)\(suffix)]]"))
                    }
                } else {
                    var title = (target as NSString).lastPathComponent
                    if title.lowercased().hasSuffix(".md") { title = String(title.dropLast(3)) }
                    if title != target, !title.isEmpty {
                        replacements.append((match.range, "\(isEmbed ? "!" : "")[[\(title)\(suffix)]]"))
                    }
                }
            }
            for match in outsideCode(markdown.matches(in: text, range: range), code: code) {
                let isEmbed = match.range(at: 1).length > 0
                let label = ns.substring(with: match.range(at: 2))
                let link = ns.substring(with: match.range(at: 3))
                guard isLocal(link) else { continue }
                let decoded = link.removingPercentEncoding ?? link
                if isMedia(link) {
                    guard let spot = spot(link) else { continue }
                    if spot.isOwnBase {
                        let path = VaultLayout.assetsDirectory + "/" + spot.name
                        let encoded = VaultStore.percentEncoded(path)
                        if encoded != link { replacements.append((match.range, "\(isEmbed ? "!" : "")[\(label)](\(encoded))")) }
                    } else {
                        replacements.append((match.range, "\(isEmbed ? "!" : "")[[\(spot.name)]]"))
                    }
                } else if decoded.lowercased().hasSuffix(".md") {
                    let title = ((decoded as NSString).lastPathComponent as NSString).deletingPathExtension
                    replacements.append((match.range, label.isEmpty || label == title ? "[[\(title)]]" : "[[\(title)|\(label)]]"))
                }
            }
            for (range, replacement) in replacements.sorted(by: { $0.0.location > $1.0.location }) {
                result = (result as NSString).replacingCharacters(in: range, with: replacement)
                count += 1
            }
            return (result, count)
        }
    }
}

// MARK: - Obsidian's bases

extension VaultConverter {
    /// Reads the views of an Obsidian `.base` file: its filters say which
    /// folder it shows; each table, card or list view becomes a view, with
    /// its columns and their widths, sort, cover, card size and the
    /// filters Agate can express, the file's own with the view's.
    enum ObsidianBase {
        private static let inFolder = try! NSRegularExpression(pattern: "^\\s*file\\.inFolder\\(\\s*[\"']([^\"']+)[\"']\\s*\\)\\s*$|^\\s*file\\.folder\\s*==\\s*[\"']([^\"']+)[\"']\\s*$")
        private static let comparison = try! NSRegularExpression(pattern: "^\\s*([\\w.]+)\\s*(==|!=|>=|<=|>|<)\\s*(.+?)\\s*$")
        private static let call = try! NSRegularExpression(pattern: "^\\s*(!?)\\s*([\\w.]+)\\.(contains|containsAny|containsAll|isEmpty|hasTag)\\(\\s*(.*?)\\s*\\)\\s*$")
        private static let negated = try! NSRegularExpression(pattern: "^\\s*!\\s*([\\w.]+)\\s*$")

        /// The folder a filter tree keeps notes to: its first `file.inFolder`
        /// or `file.folder ==` that is not negated.
        static func folder(of filters: Any?) -> String? {
            for text in strings(in: filters) {
                let ns = text as NSString
                guard let match = inFolder.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { continue }
                let group = match.range(at: 1).location != NSNotFound ? 1 : 2
                return ns.substring(with: match.range(at: group)).trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            }
            return nil
        }

        static func views(
            of object: [String: Any], known: Set<String>, file: String, shows: ([String: Any]) -> Bool = { _ in true }
        ) -> [ViewConfig] {
            let views = object["views"] as? [[String: Any]] ?? []
            // The file's filters hold for each of its views.
            let shared = conditions(in: object["filters"]).flatMap { filters($0, known: known) }
            return views.enumerated().compactMap { index, view -> ViewConfig? in
                let type: ViewType
                switch (view["type"] as? String)?.lowercased() {
                case "table": type = .table
                case "cards": type = .cards
                case "list": type = .list
                default: return nil
                }
                guard shows(view) else { return nil }
                let name = (view["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? file
                let order = (view["order"] as? [String] ?? []).compactMap { field($0, known: known) }.filter { $0 != "title" }
                let sort = (view["sort"] as? [[String: Any]] ?? []).compactMap { rule -> SortRule? in
                    guard let property = rule["property"] as? String, let id = field(property, known: known) else { return nil }
                    let descending = (rule["direction"] as? String)?.uppercased() == "DESC"
                    return SortRule(field: id, dir: descending ? .desc : .asc)
                }
                let rules = shared + conditions(in: view["filters"]).flatMap { Self.filters($0, known: known) }
                let groupBy = ((view["groupBy"] as? [String: Any])?["property"] as? String).flatMap { field($0, known: known) }
                let cover = (view["image"] as? String).flatMap { field($0, known: known) }
                var config = ViewConfig(
                    id: "obsidian-\(index + 1)", name: name, type: type,
                    sort: sort.isEmpty ? nil : sort, filter: rules.isEmpty ? nil : rules,
                    show: order.isEmpty ? nil : order,
                    groupBy: type == .list ? nil : groupBy, cover: type == .table ? nil : cover)
                if type == .table {
                    var widths: [String: Double] = [:]
                    for (property, width) in view["columnSize"] as? [String: Any] ?? [:] {
                        if let id = field(property, known: known), let width = number(width) { widths[id] = width }
                    }
                    config.widths = widths.isEmpty ? nil : widths
                }
                if type == .cards {
                    // Both are a cover's height for its width, and a card's width in points.
                    config.coverRatio = number(view["imageAspectRatio"])
                    config.cardWidth = number(view["cardSize"])
                }
                return config
            }
        }

        private static func number(_ value: Any?) -> Double? {
            switch value {
            case let number as Double: number
            case let number as Int: Double(number)
            case let text as String: Double(text)
            default: nil
            }
        }

        /// A property of Obsidian, as the id of an Agate field it knows.
        static func field(_ property: String, known: Set<String>) -> String? {
            let id: String
            switch property {
            case "file.name", "file.basename": id = "title"
            case "file.mtime": id = "modified"
            case "file.ctime": id = "created"
            case "file.tags", "tags": id = "tags"
            default:
                guard !property.hasPrefix("file."), !property.hasPrefix("formula.") else { return nil }
                id = property.hasPrefix("note.") ? String(property.dropFirst(5)) : property
            }
            return known.contains(id) ? id : nil
        }

        /// The rules of one condition: none when Agate has no way to say
        /// it, or when it only names the folder, which the base already is.
        static func filters(_ text: String, known: Set<String>) -> [FilterRule] {
            let ns = text as NSString
            let range = NSRange(location: 0, length: ns.length)
            func group(_ match: NSTextCheckingResult, _ index: Int) -> String {
                match.range(at: index).location == NSNotFound ? "" : ns.substring(with: match.range(at: index))
            }
            if text.contains("file.inFolder") || text.contains("file.folder") { return [] }
            if let match = call.firstMatch(in: text, range: range) {
                let isNegated = !group(match, 1).isEmpty
                let property = group(match, 2), method = group(match, 3)
                let values = literals(group(match, 4))
                if property == "file", method == "hasTag" {
                    guard !isNegated, values.count == 1, known.contains("tags") else { return [] }
                    return [FilterRule(field: "tags", op: .contains, value: values[0])]
                }
                guard let id = field(property, known: known) else { return [] }
                switch method {
                case "isEmpty":
                    return [FilterRule(field: id, op: isNegated ? .isNotEmpty : .isEmpty)]
                case "contains", "containsAll":
                    guard !isNegated, !values.isEmpty else { return [] }
                    return values.map { FilterRule(field: id, op: .contains, value: $0) }
                case "containsAny":
                    guard !isNegated, values.count == 1 else { return [] }
                    return [FilterRule(field: id, op: .contains, value: values[0])]
                default:
                    return []
                }
            }
            if let match = negated.firstMatch(in: text, range: range), let id = field(group(match, 1), known: known) {
                return [FilterRule(field: id, op: .isEmpty)]
            }
            guard let match = comparison.firstMatch(in: text, range: range),
                  let id = field(group(match, 1), known: known)
            else { return [] }
            let values = literals(group(match, 3))
            switch group(match, 2) {
            case "==":
                // `category == ["Anime"]`: the list holds each of them.
                return values.map { FilterRule(field: id, op: .is, value: $0) }
            case "!=":
                guard values.count == 1 else { return [] }
                return [FilterRule(field: id, op: .isNot, value: values[0])]
            case ">":
                guard values.count == 1 else { return [] }
                return [FilterRule(field: id, op: .after, value: values[0])]
            case "<":
                guard values.count == 1 else { return [] }
                return [FilterRule(field: id, op: .before, value: values[0])]
            default:
                // `>=` and `<=` have no rule here: "after" would leave out the day itself.
                return []
            }
        }

        /// The values a condition compares with: `"a"`, `a`, `["a", "b"]`,
        /// or a call's arguments; nothing for an expression.
        static func literals(_ text: String) -> [String] {
            var inner = text.trimmingCharacters(in: .whitespaces)
            if inner.hasPrefix("["), inner.hasSuffix("]") { inner = String(inner.dropFirst().dropLast()) }
            guard !inner.isEmpty else { return [] }
            var values: [String] = []
            for part in inner.split(separator: ",", omittingEmptySubsequences: false) {
                var value = part.trimmingCharacters(in: .whitespaces)
                if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
                    value = String(value.dropFirst().dropLast())
                } else if value.contains(where: { "()+*/&|".contains($0) }) || value.isEmpty {
                    return []
                }
                values.append(value)
            }
            return values
        }

        /// The conditions a view's notes must all meet: one text, or the
        /// texts of its `and`. Any `or` is left out, since views here only
        /// filter with "and".
        private static func conditions(in node: Any?) -> [String] {
            switch node {
            case let text as String: [text]
            case let map as [String: Any] where map["or"] == nil: (map["and"] as? [Any] ?? []).compactMap { $0 as? String }
            default: []
            }
        }

        /// Every text in a filter tree (`and`, `or`, or one text).
        private static func strings(in node: Any?) -> [String] {
            switch node {
            case let text as String: [text]
            case let list as [Any]: list.flatMap(strings(in:))
            case let map as [String: Any]: (map["and"].map(strings(in:)) ?? []) + (map["or"].map(strings(in:)) ?? [])
            default: []
            }
        }
    }
}
