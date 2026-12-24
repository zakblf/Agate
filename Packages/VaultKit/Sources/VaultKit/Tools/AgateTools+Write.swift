import Foundation

// The tools that change notes. Each one can be tried first with
// `dry_run`, which says what it would do and writes nothing, and each
// follows docs/format/writing-safely.md: whole files written at once,
// unknown keys kept in their order, locked notes left alone, nothing
// erased.
extension AgateTools {
    static let writeDefinitions: [ToolDefinition] = [
        ToolDefinition(
            name: "create_note",
            title: "Create a note",
            description: """
                Creates a note in a base, from the base's template (its default one, or "template"), \
                with a created date as Agate gives it. "properties" sets values by field id, in the \
                shape the field's type expects (get_base lists the fields): text, a number, true or \
                false, a list of texts for a multi-select, YYYY-MM-DD for a date. "body" is its \
                Markdown text, and replaces the template's. A title already taken gets " 2", " 3"… \
                Gives the note's path and version.
                """,
            inputSchema: schema([
                "base": baseArgument,
                "title": ["type": "string", "description": "The note's title, which is its file's name."],
                "properties": propertiesArgument,
                "body": ["type": "string", "description": "The note's Markdown text."],
                "template": ["type": "string", "description": "The id of one of the base's templates."],
                "dry_run": dryRunArgument,
            ], required: ["base", "title"]),
            isReadOnly: false),
        ToolDefinition(
            name: "update_note",
            title: "Update a note",
            description: """
                Changes a note's values, its text, or both. "version" is the one read_note gave: \
                when the note changed since, nothing is written, and you read it again. \
                "properties" sets the values given, by field id, and removes those set to null; the \
                others stay as they are, in their order. "body" replaces the whole text; "append" \
                adds to its end. A locked note can't be changed. Gives the new version.
                """,
            inputSchema: schema([
                "path": pathArgument,
                "version": versionArgument,
                "properties": propertiesArgument,
                "body": ["type": "string", "description": "The note's new Markdown text, in place of the old."],
                "append": ["type": "string", "description": "Markdown to add at the end of the text, on a line of its own."],
                "dry_run": dryRunArgument,
            ], required: ["path", "version"]),
            isReadOnly: false),
        ToolDefinition(
            name: "rename_note",
            title: "Rename a note",
            description: """
                Gives a note a new title, which renames its file, and rewrites the [[links]] to it \
                in the other notes, as Agate does. Gives the new path and the notes whose links \
                changed.
                """,
            inputSchema: schema([
                "path": pathArgument,
                "title": ["type": "string", "description": "The new title."],
                "dry_run": dryRunArgument,
            ], required: ["path", "title"]),
            isReadOnly: false),
        ToolDefinition(
            name: "move_note",
            title: "Move a note",
            description: """
                Moves a note or file to another base, with the images its text shows and, for a \
                PDF or image, its values. Its values keep their keys: the new base shows those its \
                fields have. A name taken in the new base gets " 2", " 3"… Gives the new path.
                """,
            inputSchema: schema([
                "path": pathArgument,
                "base": ["type": "string", "description": "The base to move it to, by its folder's name."],
                "dry_run": dryRunArgument,
            ], required: ["path", "base"]),
            isReadOnly: false),
        ToolDefinition(
            name: "trash_note",
            title: "Move a note to the Trash",
            description: """
                Moves a note or file to the system's Trash, where the person can still take it back. \
                Nothing is erased. Ask the person before you call it.
                """,
            inputSchema: schema([
                "path": pathArgument,
                "version": ["type": "string", "description": "The version read_note gave: when the note changed since, it stays."],
                "dry_run": dryRunArgument,
            ], required: ["path"]),
            isReadOnly: false, isDestructive: true),
    ]

    static let propertiesArgument: ToolValue = [
        "type": "object",
        "description": "Values by field id. null removes one.",
        "additionalProperties": ["type": ["string", "number", "boolean", "array", "null"], "items": ["type": "string"]],
    ]
    static let versionArgument: ToolValue = ["type": "string", "description": "The version read_note gave for the note."]
    static let dryRunArgument: ToolValue = [
        "type": "boolean", "default": false, "description": "Say what would change, and write nothing.",
    ]

    // MARK: create_note

    func createNote(_ arguments: ToolArguments) throws -> ToolValue {
        let base = try baseURL(arguments.requiredString("base"))
        let config = try readableConfig(of: base)
        let title: String
        do {
            title = try VaultStore.sanitize(arguments.requiredString("title"))
        } catch let error as ToolError {
            throw error
        } catch {
            throw ToolError.invalidArgument("title", "It can't be a file's name.")
        }
        if let template = try arguments.string("template"), !config.templates.contains(where: { $0.id == template }) {
            let ids = config.templates.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
            throw ToolError.invalidArgument("template", config.templates.isEmpty
                ? "This base has no templates."
                : "This base has no template “\(template)”. Its templates are: \(ids).")
        }
        var warnings: [String] = []
        var properties: [Property] = []
        if let given = arguments["properties"] {
            for (key, value) in try Self.changes(given, config: config, warnings: &warnings) {
                if let value { properties.append(Property(key: key, value: value)) }
            }
        }
        let url = store.uniqueFileURL(in: base, title: title, extension: "md")
        var note = VaultStore.newNote(
            title: store.title(of: url), template: config.template(id: try arguments.string("template"))?.text,
            properties: properties, now: Date())
        if let body = try arguments.string("body") { note.body = body }
        let text = try NoteCodec.encode(note)
        var result: [String: ToolValue] = ["path": .string(store.relativePath(of: url)), "title": .string(store.title(of: url))]
        if !warnings.isEmpty { result["warnings"] = ToolValue(warnings) }
        if try arguments.bool("dry_run", default: false) {
            result["dryRun"] = true
            result["text"] = .string(text)
            return .object(result)
        }
        try FileIO.write(text, to: url)
        result["version"] = .string(Self.version(of: Data(text.utf8)))
        return .object(result)
    }

    // MARK: update_note

    func updateNote(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        guard ItemKind.isNote(url) else {
            throw ToolError.invalidArgument("path", "Only a note can be changed this way. A PDF's or image's values are in its base's base.json, under \"files\".")
        }
        let data = try FileIO.read(url)
        try Self.check(arguments.requiredString("version"), against: data)
        var note = NoteCodec.decode(String(decoding: data, as: UTF8.self))
        guard note.lockedBody == nil else {
            throw ToolError.locked("This note is locked: only Agate can change it, once the user unlocks it.")
        }
        let body = try arguments.string("body")
        let append = try arguments.string("append")
        guard arguments["properties"] != nil || body != nil || append != nil else {
            throw ToolError.missingArgument("properties, body or append")
        }
        if body != nil, append != nil {
            throw ToolError.invalidArgument("append", "Give “body” or “append”, not both.")
        }

        var warnings: [String] = []
        var changed: [String] = []
        if let given = arguments["properties"] {
            // A header Agate can't read is kept as text: a value set now
            // would go in a second one above it.
            if note.frontmatter.isEmpty, NoteCodec.splitFrontmatter(note.body) != nil {
                throw ToolError.invalidArgument("properties", "The note's frontmatter is not valid YAML, so no value can be set. Correct it with “body” first.")
            }
            let config = try? store.baseConfig(at: url.deletingLastPathComponent())
            for (key, value) in try Self.changes(given, config: config, warnings: &warnings) where note.frontmatter[key] != value {
                note.frontmatter[key] = value
                changed.append(key)
            }
        }
        if let body, body != note.body {
            note.body = body
            changed.append("body")
        }
        if let append, !append.isEmpty {
            let separator = note.body.isEmpty || note.body.hasSuffix("\n") ? "" : "\n"
            note.body += separator + append + (append.hasSuffix("\n") ? "" : "\n")
            changed.append("body")
        }

        let text = try NoteCodec.encode(note)
        var result: [String: ToolValue] = ["path": .string(store.relativePath(of: url)), "changed": ToolValue(changed)]
        if !warnings.isEmpty { result["warnings"] = ToolValue(warnings) }
        if try arguments.bool("dry_run", default: false) {
            result["dryRun"] = true
            result["text"] = .string(text)
            return .object(result)
        }
        if !changed.isEmpty {
            history?.keepVersion(of: url, force: true)
            try FileIO.write(text, to: url)
        }
        result["version"] = .string(Self.version(of: changed.isEmpty ? data : Data(text.utf8)))
        return .object(result)
    }

    // MARK: rename_note

    func renameNote(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        guard store.itemKind(of: url) != .locked else {
            throw ToolError.locked("This item is locked whole: only Agate can rename it, once the user unlocks it.")
        }
        let title: String
        do {
            title = try VaultStore.sanitize(arguments.requiredString("title"))
        } catch let error as ToolError {
            throw error
        } catch {
            throw ToolError.invalidArgument("title", "It can't be a file's name.")
        }
        let old = store.title(of: url)
        let destination = url.deletingLastPathComponent().appendingPathComponent(title).appendingPathExtension(url.pathExtension)
        if title != old, FileIO.exists(destination), destination.path.lowercased() != url.path.lowercased() {
            throw ToolError.invalidArgument("title", "“\(title)” is taken in this base.")
        }
        // What links to it now: the notes whose links will change.
        var linking: [String] = []
        if ItemKind.isNote(url), title != old {
            try refreshIndex()
            linking = try index.backlinks(to: old, in: store).map(\.id).filter { $0 != store.relativePath(of: url) }
        }
        var result: [String: ToolValue] = [
            "path": .string(store.relativePath(of: destination)),
            "title": .string(title),
            "linksRewrittenIn": ToolValue(linking),
        ]
        if try arguments.bool("dry_run", default: false) {
            result["dryRun"] = true
            return .object(result)
        }
        if title != old {
            history?.keepVersion(of: url, force: true)
            result["path"] = .string(store.relativePath(of: try store.renameNote(at: url, to: title)))
        }
        return .object(result)
    }

    // MARK: move_note

    func moveNote(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        let base = try baseURL(arguments.requiredString("base"))
        if store.relativePath(of: base) == store.relativePath(of: url.deletingLastPathComponent()) {
            throw ToolError.invalidArgument("base", "The note is in this base already.")
        }
        if try arguments.bool("dry_run", default: false) {
            let destination = store.uniqueFileURL(
                in: base, title: url.deletingPathExtension().lastPathComponent, extension: url.pathExtension)
            return ["path": .string(store.relativePath(of: destination)), "dryRun": true]
        }
        let moved = try store.moveItem(url, toBase: base)
        var result: [String: ToolValue] = ["path": .string(store.relativePath(of: moved.url))]
        if !moved.imagesLeft.isEmpty {
            result["imagesLeft"] = ToolValue(moved.imagesLeft)
            result["warnings"] = ["These images could not come with the note, which no longer shows them: copy them to the new base's .assets folder."]
        }
        return .object(result)
    }

    // MARK: trash_note

    func trashNote(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        if let version = try arguments.string("version") {
            try Self.check(version, against: try FileIO.read(url))
        }
        let path = store.relativePath(of: url)
        if try arguments.bool("dry_run", default: false) {
            return ["trashed": .string(path), "dryRun": true]
        }
        try store.moveToTrash(url)
        return ["trashed": .string(path)]
    }

    // MARK: Checks

    /// The settings of a base, or why they can't be used.
    func readableConfig(of base: URL) throws -> BaseConfig {
        do {
            return try store.baseConfig(at: base)
        } catch {
            throw ToolError.invalidArgument("base", "Its base.json can't be read (\(error.localizedDescription)). get_base shows it.")
        }
    }

    /// Throws unless the file is still the version the caller read.
    static func check(_ version: String, against data: Data) throws {
        guard version.trimmingCharacters(in: .whitespaces) == Self.version(of: data) else {
            throw ToolError.conflict("The note changed since you read it, so nothing was written. Read it again with read_note, then retry with its new version.")
        }
    }

    /// The values to set, by key, nil for those to remove, checked
    /// against the fields' types. What Agate would still read but show
    /// oddly goes in `warnings`.
    static func changes(_ value: ToolValue, config: BaseConfig?, warnings: inout [String]) throws -> [(String, PropertyValue?)] {
        guard let object = value.object else {
            throw ToolError.invalidArgument("properties", "It must be an object of values by field id.")
        }
        let fields = Dictionary((config?.fields ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [(String, PropertyValue?)] = []
        for key in object.keys.sorted() {
            let given = object[key] ?? .null
            guard !key.trimmingCharacters(in: .whitespaces).isEmpty, !key.contains("\n") else {
                throw ToolError.invalidArgument("properties", "“\(key)” can't be a key.")
            }
            if key == "title" || key == "modified" {
                throw ToolError.invalidArgument("properties", key == "title"
                    ? "A note's title is its file's name: rename_note changes it."
                    : "“modified” is the file's date: it changes on its own.")
            }
            if fields[key] == nil, !["created", "tags", BannerPosition.key].contains(key) {
                warnings.append("The base has no field “\(key)”: the value is kept in the note, but no view shows it.")
            }
            result.append((key, try propertyValue(given, key: key, field: fields[key], warnings: &warnings)))
        }
        return result
    }

    /// A value given as JSON, as the note will hold it.
    static func propertyValue(_ value: ToolValue, key: String, field: FieldDefinition?, warnings: inout [String]) throws -> PropertyValue? {
        func wrong(_ shape: String) -> ToolError {
            .invalidArgument("properties", "“\(key)” is a \(field.map { "\($0.type.rawValue) field" } ?? "date"): its value must be \(shape).")
        }
        let plain: PropertyValue?
        switch value {
        case .null: return nil
        case .string(let text): plain = .text(text)
        case .number(let number): plain = .number(number)
        case .bool(let bool): plain = .bool(bool)
        case .array(let array):
            plain = .list(try array.map { element -> String in
                switch element {
                case .string(let text): return text
                case .number(let number): return PropertyValue.format(number)
                default: throw ToolError.invalidArgument("properties", "The list of “\(key)” must hold texts.")
                }
            })
        case .object:
            throw ToolError.invalidArgument("properties", "“\(key)” can't hold an object: Agate keeps texts, numbers, true or false, and lists of texts.")
        }
        guard let plain else { return nil }
        let type: FieldType? = key == "created" ? .date : field?.type
        switch type {
        case .number?:
            if let number = plain.numberValue, case .text = plain { return .number(number) }
            guard case .number = plain else { throw wrong("a number") }
        case .rating?:
            let max = Double(field?.starCount ?? 5)
            guard plain.boolValue == nil, let number = plain.numberValue, number >= 0, number <= max else {
                throw wrong("a number from 0 to \(Int(max))")
            }
            return .number(number)
        case .checkbox?:
            if case .text(let text) = plain, ["true", "false"].contains(text.lowercased()) { return .bool(text.lowercased() == "true") }
            guard case .bool = plain else { throw wrong("true or false") }
        case .date?:
            guard case .text(let text) = plain, DateParsing.parse(text) != nil else {
                throw wrong("a day, YYYY-MM-DD, or an ISO 8601 date-time")
            }
        case .multiSelect?:
            var list = plain.listValue
            if case .text = plain {} else if case .list = plain {} else { throw wrong("a list of texts") }
            list = list.filter { !$0.isEmpty }
            if let options = field?.options {
                let others = list.filter { !options.contains($0) }
                if !others.isEmpty {
                    warnings.append("\(others.joined(separator: ", ")) \(others.count == 1 ? "is" : "are") not among the options of “\(key)”: kept, and shown as \(others.count == 1 ? "a value" : "values") outside them.")
                }
            }
            return .list(list)
        case .select?:
            if case .number(let number) = plain { return .text(PropertyValue.format(number)) }
            guard case .text(let text) = plain else { throw wrong("one text") }
            if let options = field?.options, !text.isEmpty, !options.contains(text) {
                warnings.append("“\(text)” is not among the options of “\(key)”: kept, and shown as a value outside them.")
            }
        case .text?, .url?, .image?, .link?:
            if case .number(let number) = plain { return .text(PropertyValue.format(number)) }
            guard case .text = plain else { throw wrong("a text") }
        case nil:
            break
        }
        return plain
    }
}
