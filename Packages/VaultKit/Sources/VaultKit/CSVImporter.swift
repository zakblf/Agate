import Foundation

/// Writes a CSV file's rows as Markdown notes in a new or existing base.
public enum CSVImporter {
    public enum Destination: Sendable, Hashable {
        case newBase(name: String)
        case base(URL)
    }

    public struct Report: Sendable, Equatable {
        /// Folder name of the base the notes went into.
        public var base: String
        /// Notes written.
        public var notes: Int
        /// Rows left out because a note of that title already existed.
        public var skipped: Int
        /// Values that did not fit their field's type and were kept as text.
        public var keptAsText: Int

        public init(base: String, notes: Int = 0, skipped: Int = 0, keptAsText: Int = 0) {
            self.base = base
            self.notes = notes
            self.skipped = skipped
            self.keptAsText = keptAsText
        }
    }

    /// Imports every row of `file` as a `.md` note in `destination`.
    /// `progress` hears how many notes are written, from the calling thread:
    /// at the start, every half percent or so, and at the end. Cancelling
    /// the task or hitting an error leaves nothing written behind.
    @discardableResult
    public static func importFile(
        _ file: CSVFile, columns: [CSVColumn], into store: VaultStore, destination: Destination,
        skipsExisting: Bool, progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
    ) throws -> Report {
        try Task.checkCancellation()
        switch destination {
        case .newBase(let name):
            return try importIntoNewBase(
                file, columns: columns, into: store, name: name, progress: progress)
        case .base(let url):
            return try importIntoExistingBase(
                file, columns: columns, into: store, base: url,
                skipsExisting: skipsExisting, progress: progress)
        }
    }

    /// The note a row makes, without writing anything: used for both the
    /// import and its preview.
    public static func note(for row: [String], columns: [CSVColumn]) -> (title: String, note: Note, keptAsText: Int) {
        let built = buildNote(for: row, columns: columns)
        return (built.title, built.note, built.keptAsText)
    }

    // MARK: New base

    private static func importIntoNewBase(
        _ file: CSVFile, columns: [CSVColumn], into store: VaultStore, name: String,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)?
    ) throws -> Report {
        let clean = try VaultStore.sanitize(name)
        let takenBases = Set(
            try FileManager.default.contentsOfDirectory(atPath: store.root.path).map(nameKey))
        let baseName = VaultStore.freeName(clean) { takenBases.contains(nameKey($0)) }
        let folder = store.root.appendingPathComponent(baseName, isDirectory: true)

        let (planned, skipped) = try planRows(
            file.rows, columns: columns, in: folder,
            takenFiles: [], existingNoteTitles: [], skipsExisting: false)

        var createdFolder: URL?
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            createdFolder = folder

            let outcomes = try writeNotes(
                planned: planned, rows: file.rows, columns: columns,
                isNewBase: true, choiceFields: [], written: nil, progress: progress)

            let baseConfig = VaultImporter.config(for: ImportCandidate(
                id: baseName, name: baseName, itemCount: planned.count,
                fields: uniqueFields(from: columns), sourcePath: baseName))
            try Task.checkCancellation()
            try store.saveBaseConfig(baseConfig, at: folder)

            var vaultConfig = try store.vaultConfig()
            if !vaultConfig.baseOrder.contains(baseName) {
                vaultConfig.baseOrder.append(baseName)
                try store.saveVaultConfig(vaultConfig)
            }

            let keptAsText = outcomes.reduce(0) { $0 + $1.keptAsText }
            return Report(base: baseName, notes: planned.count, skipped: skipped, keptAsText: keptAsText)
        } catch {
            if let createdFolder { try? FileManager.default.removeItem(at: createdFolder) }
            throw error
        }
    }

    // MARK: Existing base

    private static func importIntoExistingBase(
        _ file: CSVFile, columns: [CSVColumn], into store: VaultStore, base url: URL,
        skipsExisting: Bool, progress: (@Sendable (_ done: Int, _ total: Int) -> Void)?
    ) throws -> Report {
        let folder = url.standardizedFileURL
        if folder.pathExtension.lowercased() == VaultLayout.lockedBaseExtension {
            throw LockError.locked
        }
        guard FileIO.isDirectory(folder), store.isBase(folder) else {
            throw VaultError.notABase(store.relativePath(of: folder))
        }
        let existingConfig = try store.baseConfig(at: folder)
        if existingConfig.encrypted {
            throw LockError.locked
        }

        // Read the folder once so name and skip checks stay off disk.
        let (takenFiles, existingNoteTitles) = try existingEntries(in: folder)
        let effectiveColumns = columnsUsingExistingTypes(columns, from: existingConfig)
        let (planned, skipped) = try planRows(
            file.rows, columns: effectiveColumns, in: folder,
            takenFiles: takenFiles, existingNoteTitles: existingNoteTitles,
            skipsExisting: skipsExisting)

        let mappedIDs = Set(effectiveColumns.compactMap { column -> String? in
            if case .field(let field) = column.target { field.id } else { nil }
        })
        let choiceFields: [ChoiceField] = existingConfig.fields.compactMap { field in
            guard mappedIDs.contains(field.id) else { return nil }
            switch field.type {
            case .select: return ChoiceField(id: field.id, isList: false)
            case .multiSelect: return ChoiceField(id: field.id, isList: true)
            default: return nil
            }
        }

        let written = WrittenFiles()
        do {
            let outcomes = try writeNotes(
                planned: planned, rows: file.rows, columns: effectiveColumns,
                isNewBase: false, choiceFields: choiceFields, written: written, progress: progress)

            // Read again: they may have changed, here or on another device,
            // while a long file was written.
            let latestConfig = try store.baseConfig(at: folder)
            let updatedConfig = mergedBaseConfig(existing: latestConfig, columns: columns, outcomes: outcomes)
            try Task.checkCancellation()
            if updatedConfig != latestConfig {
                try store.saveBaseConfig(updatedConfig, at: folder)
            }

            let keptAsText = outcomes.reduce(0) { $0 + $1.keptAsText }
            return Report(
                base: folder.lastPathComponent, notes: planned.count,
                skipped: skipped, keptAsText: keptAsText)
        } catch {
            // Only files created by this import go; pre-existing ones and
            // files that appeared meanwhile stay untouched.
            for file in written.all { try? FileManager.default.removeItem(at: file) }
            throw error
        }
    }

    // MARK: Planning and writing

    private struct PlannedNote: Sendable {
        let rowIndex: Int
        let url: URL
    }

    private struct ChoiceField: Sendable {
        let id: String
        let isList: Bool
    }

    private struct ChoiceValues: Sendable {
        let fieldID: String
        let values: [String]
    }

    private struct RowOutcome: Sendable {
        let keptAsText: Int
        let choices: [ChoiceValues]
    }

    /// Files written by this import, collected across concurrent workers so a
    /// failure or cancellation removes only them.
    private final class WrittenFiles: @unchecked Sendable {
        private let lock = NSLock()
        private var files: [URL] = []

        func append(_ url: URL) {
            lock.withLock { files.append(url) }
        }

        var all: [URL] {
            lock.withLock { files }
        }
    }

    /// Assigns unique `.md` file names in amortized O(1) per title by
    /// remembering the next counter for each normalized title.
    private struct NameAllocator {
        private var taken: Set<String>
        private var nextNumber: [String: Int] = [:]

        init(taken: Set<String>) {
            self.taken = taken
        }

        mutating func allocate(for title: String) -> String {
            let plain = "\(title).md"
            if taken.insert(CSVImporter.nameKey(plain)).inserted {
                return plain
            }
            let stemKey = CSVImporter.nameKey(title)
            var counter = nextNumber[stemKey] ?? 2
            while true {
                let candidate = "\(title) \(counter).md"
                counter += 1
                if taken.insert(CSVImporter.nameKey(candidate)).inserted {
                    nextNumber[stemKey] = counter
                    return candidate
                }
            }
        }
    }

    private static func planRows(
        _ rows: [[String]], columns: [CSVColumn], in folder: URL,
        takenFiles: Set<String>, existingNoteTitles: Set<String>, skipsExisting: Bool
    ) throws -> (planned: [PlannedNote], skipped: Int) {
        var allocator = NameAllocator(taken: takenFiles)
        var planned: [PlannedNote] = []
        planned.reserveCapacity(rows.count)
        var skipped = 0

        for index in rows.indices {
            if index.isMultiple(of: 1000) { try Task.checkCancellation() }
            let (title, hasTitle) = resolveTitle(for: rows[index], columns: columns)
            if skipsExisting, hasTitle, existingNoteTitles.contains(nameKey(title)) {
                skipped += 1
                continue
            }
            let fileName = allocator.allocate(for: title)
            planned.append(PlannedNote(rowIndex: index, url: folder.appendingPathComponent(fileName)))
        }
        return (planned, skipped)
    }

    private static func writeNotes(
        planned: [PlannedNote], rows: [[String]], columns: [CSVColumn],
        isNewBase: Bool, choiceFields: [ChoiceField], written: WrittenFiles?,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)?
    ) throws -> [RowOutcome] {
        let total = planned.count
        // Written side by side, the notes would come in any order in a list
        // sorted by date: each is a thousandth of a second older than the
        // one before, so the file's first line comes first.
        let start = Date()
        let step = max(1, total / 200)
        var done = 0
        progress?(0, total)
        return try SideBySide.map(total, advanced: { count in
            if count / step > done / step || count == total { progress?(count, total) }
            done = count
        }) { index in
            let item = planned[index]
            let built = buildNote(for: rows[item.rowIndex], columns: columns)
            let text = try NoteCodec.encode(built.note)
            // A new base folder is ours alone; an existing base may gain a
            // file meanwhile, which must never be overwritten.
            let options: Data.WritingOptions = isNewBase ? .atomic : .withoutOverwriting
            do {
                try Data(text.utf8).write(to: item.url, options: options)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                throw error
            } catch {
                // Cut short, as by a full disk: the piece of it is ours.
                written?.append(item.url)
                throw error
            }
            written?.append(item.url)
            try? FileManager.default.setAttributes(
                [.modificationDate: start.addingTimeInterval(-Double(index) / 1000)], ofItemAtPath: item.url.path)

            var choices: [ChoiceValues] = []
            if !choiceFields.isEmpty {
                for field in choiceFields {
                    guard let value = built.note.frontmatter[field.id] else { continue }
                    let values = field.isList ? value.listValue : (value.textValue.map { [$0] } ?? [])
                    if !values.isEmpty {
                        choices.append(ChoiceValues(fieldID: field.id, values: values))
                    }
                }
            }
            return RowOutcome(keptAsText: built.keptAsText, choices: choices)
        }
    }

    // MARK: Building a note

    private static func buildNote(
        for row: [String], columns: [CSVColumn]
    ) -> (title: String, hasTitle: Bool, note: Note, keptAsText: Int) {
        let (title, hasTitle) = resolveTitle(for: row, columns: columns)

        var seenKeys: Set<String> = []
        var createdProperty: Property?
        var otherProperties: [Property] = []
        var contentParts: [String] = []
        var keptAsText = 0

        for column in columns {
            let raw = cell(of: row, at: column.id)
            switch column.target {
            case .title, .skipped:
                continue
            case .content:
                let normalized = raw.utf8.contains(13) ? raw.replacingOccurrences(of: "\r\n", with: "\n") : raw
                if !CSVFile.isBlank(normalized) {
                    contentParts.append(normalized)
                }
            case .created:
                addProperty(
                    key: "created", type: .date, raw: raw, writing: column.writing,
                    seenKeys: &seenKeys, createdProperty: &createdProperty,
                    otherProperties: &otherProperties, keptAsText: &keptAsText)
            case .field(let field):
                addProperty(
                    key: field.id, type: field.type, raw: raw, writing: column.writing,
                    seenKeys: &seenKeys, createdProperty: &createdProperty,
                    otherProperties: &otherProperties, keptAsText: &keptAsText)
            }
        }

        let properties = (createdProperty.map { [$0] } ?? []) + otherProperties
        let frontmatter = Frontmatter(properties)
        var body = contentParts.count <= 1 ? (contentParts.first ?? "") : contentParts.joined(separator: "\n\n")
        // A body without properties starting with a `---` block would be read
        // back as frontmatter: a leading newline keeps it as body text.
        if frontmatter.isEmpty, NoteCodec.splitFrontmatter(body) != nil {
            body = "\n" + body
        }
        return (title, hasTitle, Note(frontmatter: frontmatter, body: body), keptAsText)
    }

    private static func addProperty(
        key: String, type: FieldType, raw: String, writing: CSVWriting,
        seenKeys: inout Set<String>, createdProperty: inout Property?,
        otherProperties: inout [Property], keptAsText: inout Int
    ) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !seenKeys.contains(key) else { return }
        let value: PropertyValue
        if let parsed = writing.value(of: raw, as: type) {
            if case .list(let items) = parsed, items.isEmpty { return }
            value = parsed
        } else {
            value = .text(trimmed)
            keptAsText += 1
        }
        seenKeys.insert(key)
        if key == "created" {
            createdProperty = Property(key: key, value: value)
        } else {
            otherProperties.append(Property(key: key, value: value))
        }
    }

    private static func resolveTitle(for row: [String], columns: [CSVColumn]) -> (title: String, hasTitle: Bool) {
        for column in columns {
            guard case .title = column.target else { continue }
            if let clean = try? VaultStore.sanitize(cell(of: row, at: column.id)) {
                return (clean, true)
            }
        }
        return (L10n.untitled, false)
    }

    private static func cell(of row: [String], at index: Int) -> String {
        row.indices.contains(index) ? row[index] : ""
    }

    // MARK: Base settings and names

    private static func uniqueFields(from columns: [CSVColumn]) -> [FieldDefinition] {
        var seen: Set<String> = []
        var fields: [FieldDefinition] = []
        for column in columns {
            guard case .field(let field) = column.target, seen.insert(field.id).inserted else { continue }
            fields.append(field.shaped)
        }
        return fields
    }

    private static func columnsUsingExistingTypes(_ columns: [CSVColumn], from config: BaseConfig) -> [CSVColumn] {
        columns.map { column in
            guard case .field(let field) = column.target, let existing = config.field(field.id) else { return column }
            var updated = column
            updated.target = .field(existing)
            return updated
        }
    }

    /// The settings with the new options and fields at the end, and nothing
    /// else changed.
    private static func mergedBaseConfig(
        existing: BaseConfig, columns: [CSVColumn], outcomes: [RowOutcome]
    ) -> BaseConfig {
        var updated = existing
        var known = Dictionary(existing.fields.map { ($0.id, Set($0.options ?? [])) }, uniquingKeysWith: { first, _ in first })
        var added: [String: [String]] = [:]
        for choice in outcomes.lazy.flatMap(\.choices) {
            for value in choice.values where known[choice.fieldID, default: []].insert(value).inserted {
                added[choice.fieldID, default: []].append(value)
            }
        }
        for index in updated.fields.indices {
            guard let new = added[updated.fields[index].id] else { continue }
            updated.fields[index].options = (updated.fields[index].options ?? []) + new
        }

        var knownIDs = Set(existing.fields.map(\.id))
        for column in columns {
            guard case .field(let field) = column.target, knownIDs.insert(field.id).inserted else { continue }
            updated.fields.append(field.shaped)
        }
        return updated
    }

    private static func existingEntries(in folder: URL) throws -> (files: Set<String>, noteTitles: Set<String>) {
        let entries = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [])
        var files: Set<String> = []
        var noteTitles: Set<String> = []
        for entry in entries {
            let effective: URL
            if entry.lastPathComponent.hasPrefix(".") {
                guard let real = VaultSync.realURL(forPlaceholder: entry) else { continue }
                effective = real
            } else {
                effective = entry
            }
            files.insert(nameKey(effective.lastPathComponent))
            let isDirectory = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if !isDirectory, ItemKind.isNote(effective) {
                noteTitles.insert(nameKey(effective.deletingPathExtension().lastPathComponent))
            }
        }
        return (files, noteTitles)
    }

    private static func nameKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }
}
