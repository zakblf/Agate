import Foundation

// The tools that change a base's settings, its base.json: read through
// the same code as the app, and checked as the JSON Schema and the views
// would, before anything is written.
extension AgateTools {
    static let baseDefinitions: [ToolDefinition] = [
        ToolDefinition(
            name: "update_base",
            title: "Update a base's settings",
            description: """
                Replaces a base's base.json with "settings": take the "settings" get_base gave, change \
                what you need, and send the whole of it back with get_base's "version". Fields, views \
                and templates are checked before anything is written: ids unique, every field a view \
                uses defined, types and ops Agate knows, no key it doesn't (a typo). To rename a \
                field change its "name", never its "id": notes hold their values under the id. \
                "files", the values of PDFs and images, is kept when left out. Gives the new version, \
                and warnings about what the notes will show differently.
                """,
            inputSchema: schema([
                "base": baseArgument,
                "version": ["type": "string", "description": "The version get_base gave for the base."],
                "settings": ["type": "object", "description": "The whole of the new base.json."],
                "dry_run": dryRunArgument,
            ], required: ["base", "version", "settings"]),
            isReadOnly: false),
        ToolDefinition(
            name: "create_base",
            title: "Create a base",
            description: """
                Creates a base: a folder at the top of the vault, with its base.json. "settings" is \
                that base.json, checked as update_base checks it; left out, the base gets Agate's \
                default, one list view. "category" puts it in a category of the sidebar, made if \
                there is none of that name.
                """,
            inputSchema: schema([
                "name": ["type": "string", "description": "The base's name, which is its folder's."],
                "settings": ["type": "object", "description": "Its base.json."],
                "category": ["type": "string", "description": "The sidebar category to put it in."],
                "dry_run": dryRunArgument,
            ], required: ["name"]),
            isReadOnly: false),
    ]

    // MARK: update_base

    func updateBase(_ arguments: ToolArguments) throws -> ToolValue {
        let base = try baseURL(arguments.requiredString("base"))
        let file = base.appendingPathComponent(VaultLayout.baseConfigFile)
        let data = try FileIO.read(file)
        guard try arguments.requiredString("version").trimmingCharacters(in: .whitespaces) == Self.version(of: data) else {
            throw ToolError.conflict("The base's settings changed since you read them, so nothing was written. Read them again with get_base, then retry with the new version.")
        }
        let old = try? store.baseConfig(at: base)
        guard var settings = arguments["settings"]?.object else {
            throw ToolError.invalidArgument("settings", "It must be the whole base.json, as an object.")
        }
        if settings["files"] == nil, let old, !old.files.isEmpty {
            settings["files"] = try ToolValue(encoding: old.files)
        }
        let (config, checks) = try Self.checkedSettings(.object(settings))
        var warnings = checks
        if let old { warnings += Self.changeWarnings(from: old, to: config) }

        let text = try JSONCoding.encode(config)
        var result: [String: ToolValue] = ["base": .string(base.lastPathComponent)]
        if !warnings.isEmpty { result["warnings"] = ToolValue(warnings) }
        if try arguments.bool("dry_run", default: false) {
            result["dryRun"] = true
            result["text"] = .string(String(decoding: text, as: UTF8.self))
            return .object(result)
        }
        if text != data { try FileIO.write(text, to: file) }
        result["version"] = .string(Self.version(of: text))
        return .object(result)
    }

    // MARK: create_base

    func createBase(_ arguments: ToolArguments) throws -> ToolValue {
        let name: String
        let given = try arguments.requiredString("name").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !given.hasPrefix(".") else {
            throw ToolError.invalidArgument("name", "A base's name can't start with a dot: Agate hides such folders.")
        }
        do {
            name = try VaultStore.sanitize(given)
        } catch let error as ToolError {
            throw error
        } catch {
            throw ToolError.invalidArgument("name", "It can't be a folder's name.")
        }
        // A name taken at the top, by a folder or a file, locked or not.
        let entries = (try? FileManager.default.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil)) ?? []
        if entries.contains(where: { entry in
            [entry.lastPathComponent, BaseLock.name(of: entry)].contains { $0.compare(name, options: .caseInsensitive) == .orderedSame }
        }) {
            throw ToolError.invalidArgument("name", "“\(name)” is taken at the top of the vault.")
        }
        var config = BaseConfig()
        var warnings: [String] = []
        if let settings = arguments["settings"] {
            (config, warnings) = try Self.checkedSettings(settings)
        }
        let category = try arguments.string("category")?.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [String: ToolValue] = ["base": .string(name), "settingsPath": .string(name + "/" + VaultLayout.baseConfigFile)]
        if let category, !category.isEmpty { result["category"] = .string(category) }
        if !warnings.isEmpty { result["warnings"] = ToolValue(warnings) }
        if try arguments.bool("dry_run", default: false) {
            result["dryRun"] = true
            result["text"] = .string(String(decoding: try JSONCoding.encode(config), as: UTF8.self))
            return .object(result)
        }
        let url = try store.createBase(named: name, config: config)
        if let category, !category.isEmpty {
            var vault = try store.vaultConfig()
            if let index = vault.categories.firstIndex(where: { $0.name.compare(category, options: .caseInsensitive) == .orderedSame }) {
                vault.categories[index].bases.append(url.lastPathComponent)
            } else {
                vault.categories.append(VaultCategory(name: category, bases: [url.lastPathComponent]))
            }
            try store.saveVaultConfig(vault)
        }
        result["version"] = .string(Self.version(of: try FileIO.read(url.appendingPathComponent(VaultLayout.baseConfigFile))))
        return .object(result)
    }

    // MARK: Checks

    static let reservedFieldIDs: Set<String> = ["title", "created", "modified", BannerPosition.key]
    static let colors: Set<String> = ["orange", "red", "pink", "purple", "blue", "teal", "green", "yellow", "gray"]

    /// Settings given as JSON, read as the app reads a `base.json`, with
    /// what is wrong in them thrown and what is odd as warnings.
    static func checkedSettings(_ value: ToolValue) throws -> (BaseConfig, [String]) {
        guard let object = value.object else {
            throw ToolError.invalidArgument("settings", "It must be the whole base.json, as an object.")
        }
        var errors: [String] = []
        var warnings: [String] = []
        // Types first: the app reads an unknown one as text, or as a list.
        for field in object["fields"]?.array ?? [] {
            if let type = field["type"]?.string, FieldType(rawValue: type) == nil {
                errors.append("Field “\(field["id"]?.string ?? "?")” has the type “\(type)”. The types are: \(FieldType.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
        }
        // Read from the JSON too: the app drops a board's grouping by a
        // field that isn't a select as it reads it.
        var rawTypes: [String: String] = [:]
        for field in object["fields"]?.array ?? [] {
            if let id = field["id"]?.string, let type = field["type"]?.string { rawTypes[id] = type }
        }
        for view in object["views"]?.array ?? [] {
            if let type = view["type"]?.string, ViewType(rawValue: type) == nil {
                errors.append("View “\(view["id"]?.string ?? "?")” has the type “\(type)”. The types are: list, table, cards.")
            }
            if view["type"] == "cards", let group = view["groupBy"]?.string, let type = rawTypes[group], type != FieldType.select.rawValue {
                warnings.append("View “\(view["id"]?.string ?? "?")” is cards grouped by “\(group)”, a \(type) field: a board needs a select, so Agate drops the grouping.")
            }
        }
        guard errors.isEmpty else { throw ToolError.invalidArgument("settings", errors.joined(separator: " ")) }

        let config: BaseConfig
        do {
            config = try JSONCoding.decode(BaseConfig.self, from: JSONEncoder().encode(value))
        } catch {
            throw ToolError.invalidArgument("settings", "Agate can't read them: \(Self.describe(error)). The format is at \(formatDocs)/bases.md.")
        }

        // Keys Agate doesn't know: most likely typos.
        let unknown = config.unknownKeys
        var keys = unknown.top.keys.filter { $0 != "$schema" }.map { "“\($0)”" }
        keys += unknown.fields.flatMap { id, extra in extra.keys.map { "“\($0)” in field \(id)" } }
        keys += unknown.views.flatMap { id, extra in extra.keys.map { "“\($0)” in view \(id)" } }
        keys += unknown.templates.flatMap { id, extra in extra.keys.map { "“\($0)” in template \(id)" } }
        keys += unknown.sorts.keys.map { "a sort rule Agate can't read in view \($0)" }
        keys += unknown.filters.keys.map { "a filter rule Agate can't read in view \($0)" }
        if !keys.isEmpty { errors.append("Agate doesn't know \(keys.sorted().joined(separator: ", ")).") }

        // Fields.
        var fieldIDs = Set<String>()
        for field in config.fields {
            if field.id.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("A field has no id.") }
            if reservedFieldIDs.contains(field.id) { errors.append("“\(field.id)” is every item's own: no field can take it as its id.") }
            if !fieldIDs.insert(field.id).inserted { errors.append("Two fields have the id “\(field.id)”.") }
            if field.options != nil, field.type != .select, field.type != .multiSelect {
                warnings.append("Field “\(field.id)” has options, which only a select or a multi-select uses.")
            }
            if let max = field.max, !(1...10).contains(max) { errors.append("Field “\(field.id)” has a max of \(max): a rating has 1 to 10 stars.") }
        }
        // Views.
        let fields = Dictionary(ViewEngine.allFields(config).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var viewIDs = Set<String>()
        for view in config.views {
            let name = "View “\(view.id)”"
            if view.id.trimmingCharacters(in: .whitespaces).isEmpty { errors.append("A view has no id.") }
            if !viewIDs.insert(view.id).inserted { errors.append("Two views have the id “\(view.id)”.") }
            var used = (view.sort ?? []).map(\.field) + (view.filter ?? []).map(\.field) + (view.show ?? [])
            used += [view.groupBy, view.checkbox, view.cover].compactMap { $0 }
            for id in Set(used).sorted() where fields[id] == nil && id != "tags" {
                errors.append("\(name) uses the field “\(id)”, which the base doesn't have.")
            }
            if let checkbox = view.checkbox, let field = fields[checkbox], field.type != .checkbox {
                errors.append("\(name) checks its notes with “\(checkbox)”, a \(field.type.rawValue) field: it must be a checkbox.")
            }
            if let color = view.color, !colors.contains(color) { warnings.append("\(name) has the color “\(color)”, which Agate doesn't have.") }
        }
        if config.views.isEmpty { warnings.append("The base has no views: Agate shows its notes in a default list.") }
        if let color = config.color, !colors.contains(color) { warnings.append("The base has the color “\(color)”, which Agate doesn't have.") }
        if config.encrypted { errors.append("“encrypted” must stay false: a base is locked in Agate, which seals it.") }
        var templateIDs = Set<String>()
        for template in config.templates where !templateIDs.insert(template.id).inserted {
            errors.append("Two templates have the id “\(template.id)”.")
        }
        guard errors.isEmpty else { throw ToolError.invalidArgument("settings", errors.joined(separator: " ")) }
        return (config, warnings)
    }

    /// What the notes will show differently once `new` replaces `old`.
    static func changeWarnings(from old: BaseConfig, to new: BaseConfig) -> [String] {
        var warnings: [String] = []
        let newFields = Dictionary(new.fields.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let oldIDs = Set(old.fields.map(\.id))
        for field in old.fields {
            guard let now = newFields[field.id] else {
                if let renamed = new.fields.first(where: { $0.name == field.name && !oldIDs.contains($0.id) }) {
                    warnings.append("Field “\(field.name)” changed its id from “\(field.id)” to “\(renamed.id)”: the notes keep their values under “\(field.id)”, so the views no longer show them. To rename a field, change only its name.")
                } else {
                    warnings.append("Field “\(field.id)” is removed: the notes keep its values, but the views no longer show them.")
                }
                continue
            }
            if now.type != field.type {
                warnings.append("Field “\(field.id)” goes from \(field.type.rawValue) to \(now.type.rawValue): no note is rewritten, and a value that isn't a \(now.type.rawValue) shows empty.")
            }
        }
        let newViews = Set(new.views.map(\.id))
        for view in old.views where !newViews.contains(view.id) {
            warnings.append("View “\(view.name)” is removed.")
        }
        return warnings
    }

    /// A decoding error, said shortly: where in the file, and what.
    static func describe(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        func path(_ context: DecodingError.Context) -> String {
            let keys = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return keys.isEmpty ? "" : " at \(keys.hasPrefix(".") ? String(keys.dropFirst()) : keys)"
        }
        switch error {
        case .keyNotFound(let key, let context): return "“\(key.stringValue)” is missing\(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return "\(context.debugDescription)\(path(context))"
        @unknown default: return error.localizedDescription
        }
    }
}
