import Foundation

// The tools that only read: what is in the vault, and what Agate shows of it.
extension AgateTools {
    static let readDefinitions: [ToolDefinition] = [
        ToolDefinition(
            name: "vault_overview",
            title: "Vault overview",
            description: """
                Start here. Lists the vault's bases (the folders at its top, each with a base.json), \
                with their categories, how many items each holds, their fields (id, name, type, \
                options) and their views. Locked bases are listed by name only. A note's path is \
                its base's folder then its file, like "Books/Dune.md". The format of a vault is \
                described at \(formatDocs).
                """,
            inputSchema: schema([:]),
            isReadOnly: true),
        ToolDefinition(
            name: "get_base",
            title: "Get a base",
            description: """
                Gives one base's settings: its base.json as it is on disk, with its version for \
                update_base, every field a view can use (the base's own, then title, created and \
                modified), and each view with what it filters, sorts, groups and shows.
                """,
            inputSchema: schema(["base": baseArgument], required: ["base"]),
            isReadOnly: true),
        ToolDefinition(
            name: "search_notes",
            title: "Search notes",
            description: """
                Finds notes and files whose title, text or values contain every word of the query, \
                best matches first. Words match by their start and ignore accents and case. \
                "#tag" keeps the items with that tag, and quotes keep words together. Gives each \
                item's path, title, base and a short excerpt; read_note gives the whole note.
                """,
            inputSchema: schema([
                "query": ["type": "string", "description": "Words to find, and #tags."],
                "base": ["type": "string", "description": "Only search this base, by its folder's name."],
                "limit": ["type": "integer", "minimum": 1, "maximum": 100, "default": 20],
            ], required: ["query"]),
            isReadOnly: true),
        ToolDefinition(
            name: "read_note",
            title: "Read a note",
            description: """
                Reads one note: its values (the YAML frontmatter, by key), its Markdown text, the \
                titles it links to with [[links]], and its version. A PDF or image gives the values \
                its base keeps for it. A locked note gives its values but not its text.
                """,
            inputSchema: schema([
                "path": pathArgument,
                "raw": ["type": "boolean", "default": false,
                        "description": "Also give the file's whole text, frontmatter included, exactly as it is on disk."],
            ], required: ["path"]),
            isReadOnly: true),
        ToolDefinition(
            name: "query_view",
            title: "Query a view",
            description: """
                Lists a base's notes as one of its views shows them: filtered, sorted, and grouped \
                when the view is a board, with the values of the fields the view shows. Without a \
                view, lists every note of the base, newest first. "filter" and "sort" replace the \
                view's own, for this call only: a filter rule is {"field", "op", "value"}, with op \
                one of is, isNot, contains, before, after, isEmpty, isNotEmpty (all rules must \
                match); a sort rule is {"field", "dir"}, with dir asc or desc. Field ids are the \
                ones get_base lists. On a board, limit and offset apply within each group.
                """,
            inputSchema: schema([
                "base": baseArgument,
                "view": ["type": "string", "description": "The view's id or name. Leave out for every note of the base."],
                "filter": filterArgument,
                "sort": sortArgument,
                "fields": fieldsArgument,
                "limit": ["type": "integer", "minimum": 1, "maximum": 500, "default": 50],
                "offset": ["type": "integer", "minimum": 0, "default": 0],
            ], required: ["base"]),
            isReadOnly: true),
        ToolDefinition(
            name: "backlinks",
            title: "Backlinks",
            description: """
                Lists the notes that link to a note with [[its title]], newest first. Links go by \
                title, so a note links to any note of that title.
                """,
            inputSchema: schema(["path": pathArgument], required: ["path"]),
            isReadOnly: true),
        ToolDefinition(
            name: "list_tags",
            title: "List tags",
            description: """
                Lists the vault's tags, from the notes' tags values and the #tags in their text, \
                the most used first, with how many notes have each.
                """,
            inputSchema: schema(["limit": ["type": "integer", "minimum": 1, "maximum": 1000, "default": 100]]),
            isReadOnly: true),
    ]

    static let filterRule: ToolValue = [
        "type": "object",
        "properties": [
            "field": ["type": "string"],
            "op": ["enum": .array(FilterRule.Operator.allCases.map { ToolValue.string($0.rawValue) })],
            "value": ["type": "string"],
        ],
        "required": ["field", "op"],
    ]
    static let filterArgument: ToolValue = ["type": "array", "items": filterRule]
    static let sortRule: ToolValue = [
        "type": "object",
        "properties": ["field": ["type": "string"], "dir": ["enum": ["asc", "desc"]]],
        "required": ["field", "dir"],
    ]
    static let sortArgument: ToolValue = ["type": "array", "items": sortRule]
    static let fieldIDsArray: ToolValue = ["type": "array", "items": ["type": "string"]]
    static let fieldsArgument: ToolValue = [
        "description": "The fields to give the values of: an array of field ids, or \"all\". By default, the ones the view shows.",
        "anyOf": [fieldIDsArray, ["const": "all"]],
    ]
    static let baseArgument: ToolValue = ["type": "string", "description": "The base's name: its folder at the top of the vault."]
    static let pathArgument: ToolValue = [
        "type": "string", "description": "The note's path, relative to the vault: its base's folder then its file, like \"Books/Dune.md\", or its file alone for a note in no base.",
    ]

    static func schema(_ properties: [String: ToolValue], required: [String] = []) -> ToolValue {
        var object: [String: ToolValue] = ["type": "object", "properties": .object(properties), "additionalProperties": false]
        if !required.isEmpty { object["required"] = ToolValue(required) }
        return .object(object)
    }

    // MARK: vault_overview

    func vaultOverview() throws -> ToolValue {
        let config = (try? store.vaultConfig()) ?? VaultConfig()
        var bases: [ToolValue] = []
        var locked: [ToolValue] = []
        func add(_ node: SidebarNode, category: String?) {
            switch node.kind {
            case .base:
                var base: [String: ToolValue] = ["name": .string(node.name), "items": .number(Double(node.itemCount))]
                if let category { base["category"] = .string(category) }
                if let config = node.config {
                    if let icon = config.icon { base["icon"] = .string(icon) }
                    if let color = config.color { base["color"] = .string(color) }
                    base["fields"] = .array(config.fields.map(Self.field))
                    base["views"] = .array(config.views.map { Self.view($0, config: config, detailed: false) })
                } else {
                    base["settings"] = "Its base.json can't be read: Agate shows it with default settings and won't write over it."
                }
                bases.append(.object(base))
            case .lockedBase:
                var base: [String: ToolValue] = ["name": .string(node.name)]
                if let category { base["category"] = .string(category) }
                locked.append(.object(base))
            case .category:
                for child in node.children { add(child, category: node.name) }
            }
        }
        for node in try store.sidebar() { add(node, category: nil) }
        var result: [String: ToolValue] = [
            "vault": .string(store.name),
            "bases": .array(bases),
            "categories": .array(config.categories.map { category -> ToolValue in
                ["name": .string(category.name), "bases": ToolValue(category.bases)]
            }),
            "formatDocs": .string(Self.formatDocs),
        ]
        if !locked.isEmpty { result["lockedBases"] = .array(locked) }
        if !config.favorites.isEmpty { result["favorites"] = ToolValue(config.favorites) }
        return .object(result)
    }

    // MARK: get_base

    func getBase(_ arguments: ToolArguments) throws -> ToolValue {
        let base = try baseURL(arguments.requiredString("base"))
        let file = base.appendingPathComponent(VaultLayout.baseConfigFile)
        var result: [String: ToolValue] = [
            "name": .string(base.lastPathComponent),
            "settingsPath": .string(store.relativePath(of: file)),
        ]
        let data = try FileIO.read(file)
        result["version"] = .string(Self.version(of: data))
        let isBlank = data.allSatisfy { $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }
        result["settings"] = isBlank ? .object([:]) : ((try? ToolValue.parse(data)) ?? .string(String(decoding: data, as: UTF8.self)))
        do {
            let config = try store.baseConfig(at: base)
            result["fields"] = .array(ViewEngine.allFields(config).map(Self.field))
            result["views"] = .array(config.views.map { Self.view($0, config: config, detailed: true) })
            if !config.templates.isEmpty {
                result["templates"] = .array(config.templates.map { template -> ToolValue in
                    ["id": .string(template.id), "name": .string(template.name)]
                })
            }
        } catch {
            result["error"] = .string("Agate can't read this base.json (\(error.localizedDescription)), so it shows the base with default settings and won't write over the file. Correct it by hand.")
        }
        return .object(result)
    }

    // MARK: search_notes

    func searchNotes(_ arguments: ToolArguments) throws -> ToolValue {
        let query = try arguments.requiredString("query")
        let limit = try arguments.integer("limit", default: 20, in: 1...100)
        try refreshIndex()
        var items: [BaseItem]
        if let name = try arguments.string("base") {
            let base = store.relativePath(of: try baseURL(name))
            // `in:` matches bases by the start of their name: only this one
            // is kept.
            items = try index.search(query + " \"in:\(base)\"", in: store, limit: 1000)
                .filter { Self.baseName(of: $0) == base }
        } else {
            items = try index.search(query, in: store, limit: limit)
        }
        items = Array(items.prefix(limit))
        return ["results": .array(items.map { item -> ToolValue in
            var summary = Self.summary(item)
            if !item.excerpt.isEmpty { summary["excerpt"] = .string(item.excerpt) }
            if !item.tags.isEmpty { summary["tags"] = ToolValue(item.tags) }
            return .object(summary)
        })]
    }

    // MARK: read_note

    func readNote(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        let raw = try arguments.bool("raw", default: false)
        guard let file = store.itemFile(at: url) else { throw ToolError.notFound("The file is gone.") }
        var result: [String: ToolValue] = [
            "path": .string(store.relativePath(of: url)),
            "title": .string(store.title(of: url)),
            "kind": .string(file.kind.rawValue),
            "modified": ToolValue(file.modified),
        ]
        let base = store.relativePath(of: url.deletingLastPathComponent())
        if !base.isEmpty { result["base"] = .string(base) }
        switch file.kind {
        case .note:
            let data = try FileIO.read(url)
            let text = String(decoding: data, as: UTF8.self)
            let note = NoteCodec.decode(text)
            result["properties"] = ToolValue(note.frontmatter)
            result["version"] = .string(Self.version(of: data))
            if note.lockedBody != nil {
                result["locked"] = true
                result["body"] = "This note is locked: its text can only be read in Agate, once the user unlocks it."
            } else {
                result["body"] = .string(note.body)
                result["links"] = ToolValue(WikiLinks.targets(in: note.body))
                if raw { result["text"] = .string(text) }
            }
            if note.frontmatter.isEmpty, NoteCodec.splitFrontmatter(note.body) != nil {
                result["warning"] = "The note's frontmatter is not valid YAML, so Agate reads it as part of the text and shows no values."
            }
        case .pdf, .image:
            let config = try? store.baseConfig(at: url.deletingLastPathComponent())
            let meta = config?.files[url.lastPathComponent]
            result["properties"] = ToolValue(meta?.frontmatter ?? Frontmatter())
            result["note"] = "A PDF or image has no frontmatter: its values are kept in its base's base.json, under \"files\"."
        case .locked:
            throw ToolError.locked("This item is locked whole: only Agate can open it, once the user unlocks it.")
        }
        return .object(result)
    }

    // MARK: query_view

    func queryView(_ arguments: ToolArguments) throws -> ToolValue {
        let base = try baseURL(arguments.requiredString("base"))
        let config: BaseConfig
        do {
            config = try store.baseConfig(at: base)
        } catch {
            throw ToolError.invalidArgument("base", "Its base.json can't be read (\(error.localizedDescription)). get_base shows it.")
        }
        let limit = try arguments.integer("limit", default: 50, in: 1...500)
        let offset = try arguments.integer("offset", default: 0, in: 0...1_000_000)
        let known = Set(ViewEngine.allFields(config).map(\.id)).union(["tags"])

        var view: ViewConfig
        var named = false
        if let wanted = try arguments.string("view") {
            guard let found = config.views.first(where: { $0.id == wanted })
                ?? config.views.first(where: { $0.name.compare(wanted, options: .caseInsensitive) == .orderedSame })
            else {
                let views = config.views.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
                throw ToolError.invalidArgument("view", config.views.isEmpty
                    ? "This base has no views: leave “view” out."
                    : "This base has no view “\(wanted)”. Its views are: \(views).")
            }
            view = found
            named = true
        } else {
            view = ViewConfig(id: "", name: "", type: .table, show: config.fields.map(\.id))
        }
        if let filter = arguments["filter"] {
            view.filter = try Self.rules(filter, name: "filter", known: known, as: FilterRule.self)
        }
        if let sort = arguments["sort"] {
            view.sort = try Self.rules(sort, name: "sort", known: known, as: SortRule.self)
        }
        let fields = try Self.fieldIDs(arguments["fields"], view: view, config: config, known: known)

        var visible = ViewEngine.apply(view, to: try items(inBase: base), config: config)
        if view.layout == .checklist, view.hideChecked == true, let checkbox = view.checkbox {
            visible.removeAll { ViewEngine.value(of: $0, field: checkbox)?.boolValue == true }
        }
        func page(_ items: [BaseItem]) -> ToolValue {
            .array(items.dropFirst(offset).prefix(limit).map { item -> ToolValue in
                var summary = Self.summary(item)
                summary.removeValue(forKey: "base")
                summary["values"] = Self.values(of: item, fields: fields)
                return .object(summary)
            })
        }
        var result: [String: ToolValue] = [
            "base": .string(base.lastPathComponent),
            "total": .number(Double(visible.count)),
        ]
        if named { result["view"] = Self.view(view, config: config, detailed: false) }
        if let field = view.groupBy, view.layout == .board {
            result["groupedBy"] = .string(field)
            result["groups"] = .array(ViewEngine.groups(visible, by: field, config: config, includeEmptyOptions: true).map { group -> ToolValue in
                [
                    "value": group.value.map(ToolValue.string) ?? .null,
                    "total": .number(Double(group.items.count)),
                    "items": page(group.items),
                ]
            })
        } else {
            result["items"] = page(visible)
            result["hasMore"] = .bool(offset + limit < visible.count)
        }
        return .object(result)
    }

    /// Filter or sort rules given to `query_view`, checked as the app
    /// would read them from `base.json`.
    static func rules<Rule: Decodable>(_ value: ToolValue, name: String, known: Set<String>, as type: Rule.Type) throws -> [Rule] {
        let shape = name == "filter"
            ? "A filter rule is {\"field\", \"op\", \"value\"}, with op one of \(FilterRule.Operator.allCases.map(\.rawValue).joined(separator: ", "))."
            : "A sort rule is {\"field\", \"dir\"}, with dir asc or desc."
        guard let array = value.array else { throw ToolError.invalidArgument(name, "It must be an array of rules. \(shape)") }
        var rules: [Rule] = []
        for element in array {
            guard var object = element.object else { throw ToolError.invalidArgument(name, shape) }
            // A value written as a number or a boolean means its text.
            switch object["value"] {
            case .number(let number)?: object["value"] = .string(PropertyValue.format(number))
            case .bool(let bool)?: object["value"] = .string(bool ? "true" : "false")
            default: break
            }
            if let field = object["field"]?.string, !known.contains(field) {
                throw ToolError.invalidArgument(name, "The base has no field “\(field)”. Its fields are: \(known.sorted().joined(separator: ", ")).")
            }
            do {
                rules.append(try ToolValue.object(object).decoded(as: Rule.self))
            } catch {
                throw ToolError.invalidArgument(name, shape)
            }
        }
        return rules
    }

    /// The fields whose values `query_view` gives.
    static func fieldIDs(_ value: ToolValue?, view: ViewConfig, config: BaseConfig, known: Set<String>) throws -> [String] {
        switch value {
        case nil:
            var ids = ShownFields.ids(for: view, config: config)
            for id in [view.checkbox, view.groupBy].compactMap({ $0 }) where !ids.contains(id) { ids.append(id) }
            return ids
        case .string("all")?:
            return ViewEngine.allFields(config).map(\.id).filter { $0 != "title" }
        case .array(let array)?:
            let ids = array.compactMap(\.string)
            guard ids.count == array.count else { throw ToolError.invalidArgument("fields", "It must be an array of field ids, or \"all\".") }
            if let unknown = ids.first(where: { !known.contains($0) }) {
                throw ToolError.invalidArgument("fields", "The base has no field “\(unknown)”. Its fields are: \(known.sorted().joined(separator: ", ")).")
            }
            return ids
        default:
            throw ToolError.invalidArgument("fields", "It must be an array of field ids, or \"all\".")
        }
    }

    // MARK: backlinks

    func backlinks(_ arguments: ToolArguments) throws -> ToolValue {
        let url = try itemURL(arguments.requiredString("path"))
        let path = store.relativePath(of: url)
        try refreshIndex()
        let items = try index.backlinks(to: store.title(of: url), in: store).filter { $0.id != path }
        return ["title": .string(store.title(of: url)), "backlinks": .array(items.map { .object(Self.summary($0)) })]
    }

    // MARK: list_tags

    func listTags(_ arguments: ToolArguments) throws -> ToolValue {
        let limit = try arguments.integer("limit", default: 100, in: 1...1000)
        try refreshIndex()
        return ["tags": .array(try index.tagCounts(limit: limit).map { tag -> ToolValue in
            ["name": .string(tag.name), "count": .number(Double(tag.count))]
        })]
    }

    // MARK: Shapes

    /// The base an item is in; empty for a note in none.
    static func baseName(of item: BaseItem) -> String {
        (item.id as NSString).deletingLastPathComponent
    }

    /// What every list of items gives of each.
    static func summary(_ item: BaseItem) -> [String: ToolValue] {
        var summary: [String: ToolValue] = [
            "path": .string(item.id),
            "title": .string(item.title),
            "modified": ToolValue(item.modified),
        ]
        let base = baseName(of: item)
        if !base.isEmpty { summary["base"] = .string(base) }
        if item.kind != .note { summary["kind"] = .string(item.kind.rawValue) }
        if item.isLocked { summary["locked"] = true }
        return summary
    }

    /// An item's values for `fields`; empty ones are left out.
    static func values(of item: BaseItem, fields: [String]) -> ToolValue {
        var values: [String: ToolValue] = [:]
        for field in fields {
            switch field {
            case "created": values[field] = ToolValue(item.created)
            case "modified": values[field] = ToolValue(item.modified)
            default:
                if let value = ViewEngine.value(of: item, field: field) { values[field] = ToolValue(value) }
            }
        }
        return .object(values)
    }

    static func field(_ field: FieldDefinition) -> ToolValue {
        var object: [String: ToolValue] = ["id": .string(field.id), "name": .string(field.name), "type": .string(field.type.rawValue)]
        if let options = field.options { object["options"] = ToolValue(options) }
        if let max = field.max { object["max"] = .number(Double(max)) }
        if field.isHidden { object["hidden"] = true }
        return .object(object)
    }

    static func layout(_ layout: ViewLayout) -> String {
        switch layout {
        case .list: "list"
        case .checklist: "checklist"
        case .table: "table"
        case .cards: "cards"
        case .board: "board"
        }
    }

    /// A view: its id, name and layout, and with `detailed` what it does
    /// with the notes.
    static func view(_ view: ViewConfig, config: BaseConfig, detailed: Bool) -> ToolValue {
        var object: [String: ToolValue] = [
            "id": .string(view.id), "name": .string(view.name), "layout": .string(layout(view.layout)),
        ]
        guard detailed else { return .object(object) }
        if let filter = view.filter, !filter.isEmpty, let value = try? ToolValue(encoding: filter) { object["filter"] = value }
        if let sort = view.sort, !sort.isEmpty, let value = try? ToolValue(encoding: sort) { object["sort"] = value }
        if let groupBy = view.groupBy { object["groupBy"] = .string(groupBy) }
        if let checkbox = view.checkbox { object["checkbox"] = .string(checkbox) }
        if view.hideChecked == true { object["hideChecked"] = true }
        if let cover = view.cover { object["cover"] = .string(cover) }
        object["shows"] = ToolValue(ShownFields.ids(for: view, config: config))
        return .object(object)
    }
}
