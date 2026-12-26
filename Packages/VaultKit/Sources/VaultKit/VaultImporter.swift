import Foundation

/// A folder of notes that the import assistant can turn into a base.
public struct ImportCandidate: Sendable, Hashable, Identifiable {
    /// Path of the base to create, relative to the vault.
    public var id: String
    public var name: String
    /// Notes, PDFs and images the base will hold.
    public var itemCount: Int
    /// Fields read from the notes' YAML, most used first.
    public var fields: [FieldDefinition]
    /// The folder the items are in now. When it also holds subfolders of
    /// notes, its own items move into a new base folder inside it (`id`),
    /// since a base cannot hold folders.
    public var sourcePath: String

    public var movesItems: Bool { sourcePath != id }
}

/// Turns an Obsidian vault (or any folder of Markdown notes) into bases:
/// every folder with notes becomes a base whose fields come from the YAML
/// already in its notes, then moves to the top of the vault, in the
/// category of its top folder. Nothing is rewritten in the notes themselves.
public enum VaultImporter {
    /// Keys Obsidian or Agate manage themselves, never offered as fields.
    static let ignoredKeys: Set<String> = ["created", "title", "modified", "aliases", "alias", "cssclasses", "cssclass", "position", "publish",
                                           BannerPosition.key.lowercased()]

    /// What the assistant would do with this vault, folder by folder.
    public static func plan(for store: VaultStore) throws -> [ImportCandidate] {
        var candidates: [ImportCandidate] = []
        try visit(store.root, store: store, into: &candidates)
        return candidates
    }

    private static func visit(_ folder: URL, store: VaultStore, into candidates: inout [ImportCandidate]) throws {
        let isRoot = folder.standardizedFileURL.path == store.root.path
        if !isRoot, store.isBase(folder) || folder.pathExtension == VaultLayout.lockedBaseExtension { return }
        // A symbolic link may lead out of the vault: it is left as it is.
        let entries = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            .filter { !FileIO.isSymbolicLink($0) }
        let items = entries.filter { !FileIO.isDirectory($0) && ItemKind(fileExtension: $0.pathExtension) != nil }
        let subfolders = entries.filter { FileIO.isDirectory($0) }
        let notes = items.filter { $0.pathExtension.lowercased() == "md" }

        if !notes.isEmpty {
            let folderPath = isRoot ? "" : store.relativePath(of: folder)
            let hasNotesBelow = subfolders.contains { containsNotes($0, store: store) }
            let needsOwnFolder = isRoot || hasNotesBelow
            let name = needsOwnFolder ? uniqueName("Notes", in: folder) : folder.lastPathComponent
            let id = needsOwnFolder ? (folderPath.isEmpty ? name : folderPath + "/" + name) : folderPath
            let parsed = notes.compactMap { try? store.readNote(at: $0) }
            candidates.append(ImportCandidate(
                id: id, name: name, itemCount: items.count, fields: inferFields(from: parsed), sourcePath: folderPath))
        }
        for subfolder in subfolders {
            try visit(subfolder, store: store, into: &candidates)
        }
    }

    private static func containsNotes(_ folder: URL, store: VaultStore) -> Bool {
        if store.isBase(folder) { return false }
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return false }
        for case let url as URL in enumerator {
            if FileIO.isSymbolicLink(url) {
                enumerator.skipDescendants()
                continue
            }
            if url.pathExtension.lowercased() == "md" { return true }
        }
        return false
    }

    private static func uniqueName(_ name: String, in folder: URL) -> String {
        VaultStore.freeName(name) { FileIO.exists(folder.appendingPathComponent($0)) }
    }

    /// Creates the bases. Items of a folder that stays a group are moved
    /// into the new base folder; `[[links]]` use titles, so they still work.
    public static func apply(_ candidates: [ImportCandidate], in store: VaultStore) throws {
        for candidate in candidates {
            let destination = store.url(forRelativePath: candidate.id)
            if store.isBase(destination) { continue }
            try FileIO.createDirectory(destination)
            if candidate.movesItems {
                let source = candidate.sourcePath.isEmpty ? store.root : store.url(forRelativePath: candidate.sourcePath)
                let entries = try FileManager.default.contentsOfDirectory(
                    at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                for entry in entries where !FileIO.isDirectory(entry) && ItemKind(fileExtension: entry.pathExtension) != nil
                    && !FileIO.isSymbolicLink(entry) {
                    try FileIO.move(entry, to: destination.appendingPathComponent(entry.lastPathComponent))
                }
            }
            try store.saveBaseConfig(config(for: candidate), at: destination)
        }
        // Bases live at the top of the vault, in their top folder's category.
        try store.bringBasesToTop()
    }

    /// The new base's settings: its fields, a list and a table of the
    /// first few fields.
    static func config(for candidate: ImportCandidate) -> BaseConfig {
        var views: [ViewConfig] = [.defaultList]
        if !candidate.fields.isEmpty {
            views.append(ViewConfig(
                id: "table", name: "Table", type: .table,
                show: Array(candidate.fields.prefix(5).map(\.id))))
        }
        return BaseConfig(fields: candidate.fields, views: views)
    }

    /// Guesses a field for each YAML key the notes use: yes/no values make a
    /// checkbox, numbers a number, dates a date, pictures an image, links a
    /// URL, lists a multi-select, a few repeated words a select, anything
    /// else text.
    /// `declared` gives the types a vault says its keys have, as Obsidian's
    /// `types.json` does; values that do not fit are still guessed.
    public static func inferFields(from notes: [Note], declared: [String: String] = [:]) -> [FieldDefinition] {
        var order: [String] = []
        var values: [String: [PropertyValue]] = [:]
        for note in notes {
            for property in note.frontmatter.properties where !ignoredKeys.contains(property.key.lowercased()) {
                if values[property.key] == nil { order.append(property.key) }
                if property.value != .null {
                    values[property.key, default: []].append(property.value)
                }
            }
        }
        let ranked = order.enumerated().sorted { lhs, rhs in
            let l = values[lhs.element]?.count ?? 0
            let r = values[rhs.element]?.count ?? 0
            return l != r ? l > r : lhs.offset < rhs.offset
        }.map(\.element)
        return ranked.map { key in field(for: key, values: values[key] ?? [], declared: declared[key]) }
    }

    static func field(for key: String, values: [PropertyValue], declared: String? = nil) -> FieldDefinition {
        let name = displayName(for: key)
        func make(_ type: FieldType, options: [String]? = nil, max: Int? = nil) -> FieldDefinition {
            FieldDefinition(id: key, name: name, type: type, options: options, max: max)
        }
        // Lists that never hold more than one value are single values, as
        // Obsidian writes a "list" property: `status: [Done]` is a choice.
        let isTags = key.lowercased() == "tags" || declared == "tags"
        let values = isTags ? values.filter { $0 != .null } : values.compactMap(single)
        guard !values.isEmpty else { return make(.text) }
        switch declared {
        case "checkbox" where values.allSatisfy({ $0.boolValue != nil }):
            return make(.checkbox)
        case "number" where values.allSatisfy({ $0.numberValue != nil }):
            return make(.number)
        case let type? where type.hasPrefix("date") && values.allSatisfy({ $0.textValue.flatMap(DateParsing.parse) != nil }):
            return make(.date)
        default:
            break
        }
        if values.allSatisfy({ $0.boolValue != nil }) { return make(.checkbox) }
        if values.allSatisfy({ if case .number = $0 { true } else { false } }) {
            let lower = key.lowercased()
            let isRating = (lower.contains("rating") || lower.contains("stars") || lower == "note")
                && values.allSatisfy { ($0.numberValue ?? -1) >= 0 && ($0.numberValue ?? 6) <= 5 }
            return isRating ? make(.rating, max: 5) : make(.number)
        }
        if values.contains(where: { if case .list = $0 { true } else { false } }) {
            return make(.multiSelect, options: distinct(values.flatMap(\.listValue), limit: 60))
        }
        let texts = values.compactMap(\.textValue)
        if texts.count == values.count {
            if texts.allSatisfy({ DateParsing.parse($0) != nil }) { return make(.date) }
            if texts.allSatisfy({ ImageSource.isImage($0, namedBy: key) }) { return make(.image) }
            if texts.allSatisfy({ $0.hasPrefix("http://") || $0.hasPrefix("https://") }) { return make(.url) }
            if texts.allSatisfy({ $0.hasPrefix("[[") && $0.hasSuffix("]]") }) { return make(.link) }
            let options = distinct(texts, limit: 100)
            if texts.count >= 3, options.count <= 12, options.count < texts.count,
               options.allSatisfy({ $0.count <= 40 }) {
                return make(.select, options: options)
            }
        }
        return make(.text)
    }

    /// A one-value list as that value, an empty one as nothing; anything
    /// else as it is.
    static func single(_ value: PropertyValue) -> PropertyValue? {
        guard case .list(let list) = value, list.count <= 1 else { return value == .null ? nil : value }
        guard let only = list.first, !only.isEmpty else { return nil }
        if let number = NoteCodec.number(only) { return .number(number) }
        if only == "true" || only == "false" { return .bool(only == "true") }
        return .text(only)
    }

    private static func distinct(_ strings: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for string in strings where !string.isEmpty && seen.insert(string).inserted {
            result.append(string)
            if result.count == limit { break }
        }
        return result
    }

    static func displayName(for key: String) -> String {
        let words = key.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
