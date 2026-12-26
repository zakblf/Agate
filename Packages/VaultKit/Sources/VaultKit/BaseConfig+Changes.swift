import Foundation

// The changes both apps make to a base's settings from their Options:
// fields, views and templates. Each app keeps only the call, its Undo and
// what it shows.

extension FieldDefinition {
    /// The field with options only if it is a choice field, and a maximum
    /// only if it is a rating.
    public var shaped: FieldDefinition {
        var field = self
        let hasOptions = type == .select || type == .multiSelect
        field.options = hasOptions ? (options ?? []) : nil
        field.max = type == .rating ? (max ?? 5) : nil
        return field
    }

    /// The type of a field made from a template's default value.
    static func type(for value: PropertyValue) -> FieldType {
        switch value {
        case .bool: .checkbox
        case .number: .number
        case .list: .multiSelect
        case .text(let text) where DateParsing.parse(text) != nil: .date
        default: .text
        }
    }

    /// The name of a field made from a property key: "due_date" gives
    /// "Due date".
    public static func name(forKey key: String) -> String {
        let words = key.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

extension BaseConfig {
    // MARK: Fields

    /// A field named `name` with an id no other field has; nil for a blank
    /// name. It is not added yet.
    public func newField(named name: String, type: FieldType, options: [String] = []) -> FieldDefinition? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let id = ViewEngine.makeFieldID(for: trimmed, existing: fields.map(\.id))
        return FieldDefinition(id: id, name: trimmed, type: type, options: options).shaped
    }

    /// Puts a changed field in place of the one with its id.
    public mutating func replaceField(_ field: FieldDefinition) {
        guard let index = fields.firstIndex(where: { $0.id == field.id }) else { return }
        fields[index] = field.shaped
    }

    /// Removes a field, and the views stop showing, sorting, filtering or
    /// grouping by it. The values stay in the notes, so nothing is lost if
    /// the field comes back.
    public mutating func removeField(_ id: String) {
        fields.removeAll { $0.id == id }
        for index in views.indices {
            views[index].show?.removeAll { $0 == id }
            views[index].sort?.removeAll { $0.field == id }
            views[index].filter?.removeAll { $0.field == id }
            if views[index].groupBy == id { views[index].groupBy = nil }
            if views[index].cover == id { views[index].cover = nil }
            if views[index].checkbox == id { views[index].checkbox = nil }
        }
    }

    // MARK: Views

    /// An id for a new view of a layout: the layout's name, then with 2, 3…
    public func freeViewID(for type: ViewType) -> String {
        let existing = Set(views.map(\.id))
        var id = type.rawValue
        var n = 2
        while existing.contains(id) {
            id = "\(type.rawValue)\(n)"
            n += 1
        }
        return id
    }

    /// The view with what its layout needs filled in: the cards' cover.
    public func withLayoutDefaults(_ view: ViewConfig) -> ViewConfig {
        var view = view
        if view.type == .cards, view.cover == nil, view.showsImage != false { view.cover = firstImageField }
        return view
    }

    /// The cover's field until another is picked.
    var firstImageField: String? { fields.first { $0.type == .image }?.id }

    /// A view in today's layouts, from its layout as stored (`storedType`).
    /// A Kanban is a Cards view grouped by a Select field, in columns: it
    /// keeps its column field, and its cards without their text, as the
    /// board showed them. A Checklist is a List with a checkbox. A Cards
    /// view grouped by a field other than a Select one, in sections that
    /// are no more, is no longer grouped. A view still named after its old
    /// layout takes its new one's, numbered when one of `others` has it.
    public static func merged(
        _ view: ViewConfig, storedType: String? = nil, fields: [FieldDefinition], others: [ViewConfig] = []
    ) -> ViewConfig {
        var view = view
        func isSelect(_ id: String?) -> Bool {
            id.flatMap { id in fields.first { $0.id == id } }?.type == .select
        }
        switch storedType {
        case ViewType.oldBoard:
            view.type = .cards
            view.groupBy = isSelect(view.groupBy) ? view.groupBy : fields.first { $0.type == .select }?.id
            view.showsContent = view.showsContent ?? false
            view.name = renamed(view.name, from: ["Kanban", "Board"], to: .cards, others: others)
        case ViewType.oldChecklist:
            // A checklist is a List with a checkbox, as it showed it: its
            // titles alone, without their text.
            view.type = .list
            view.checkbox = view.checkbox ?? fields.first { $0.type == .checkbox }?.id ?? "done"
            view.show = view.show ?? []
            view.showsContent = view.showsContent ?? false
            view.name = renamed(view.name, from: ["Checklist"], to: .list, others: others)
        default:
            if view.type == .cards, !isSelect(view.groupBy) { view.groupBy = nil }
        }
        return view
    }

    /// `name`, or the layout's when it is one of `old`, the old layout's:
    /// "Cards", or "Cards 2", "Cards 3"… when one of `others` has it.
    private static func renamed(_ name: String, from old: [String], to type: ViewType, others: [ViewConfig]) -> String {
        guard old.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return name }
        let taken = Set(others.map(\.name))
        var new = type.defaultName
        var n = 2
        while taken.contains(new) {
            new = "\(type.defaultName) \(n)"
            n += 1
        }
        return new
    }

    /// Shows a view with another layout, keeping its filters and sorts.
    /// The fields picked for the old layout rarely suit the new one, so
    /// the new one starts from its own defaults.
    public mutating func setLayout(_ type: ViewType, ofView id: String) {
        guard let index = views.firstIndex(where: { $0.id == id }), views[index].type != type else { return }
        var view = views[index]
        view.type = type
        view.show = nil
        view.showsContent = nil
        // Its grouping kept, as columns of Cards only by a Select field.
        views[index] = withLayoutDefaults(Self.merged(view, fields: fields))
    }

    /// Renames a view; a name of spaces only is ignored.
    public mutating func renameView(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = views.firstIndex(where: { $0.id == id }) else { return }
        views[index].name = name
    }

    /// Puts a copy of a view right after it, named "… Copy", and returns it.
    @discardableResult
    public mutating func insertCopy(of view: ViewConfig) -> ViewConfig {
        let existing = Set(views.map(\.id))
        var copy = view
        var n = 2
        repeat {
            copy.id = "\(view.id)-\(n)"
            n += 1
        } while existing.contains(copy.id)
        copy.name = "\(view.name) Copy"
        let index = views.firstIndex { $0.id == view.id } ?? views.count - 1
        views.insert(copy, at: index + 1)
        return copy
    }

    // MARK: Templates

    /// Sets the text of one of the templates, the default one when `id` is
    /// nil. Default values it gives properties the base does not define yet
    /// become new fields, so they show on every note and in the views.
    public mutating func setTemplateText(_ text: String, id: String? = nil) {
        let clean = NoteTemplate.normalize(text)
        if let id, let index = templates.firstIndex(where: { $0.id == id }) {
            templates[index].text = clean
        } else {
            template = clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clean
        }
        for property in NoteTemplate.defaults(of: clean).properties
        where !ViewEngine.isBuiltIn(property.key) && field(property.key) == nil {
            let type = FieldDefinition.type(for: property.value)
            fields.append(FieldDefinition(id: property.key, name: FieldDefinition.name(forKey: property.key), type: type).shaped)
        }
    }

    /// "Template", or "Template 2", 3… when it is taken.
    public var freeTemplateName: String {
        let names = Set(templates.map { $0.name.lowercased() })
        guard names.contains("template") else { return "Template" }
        var counter = 2
        while names.contains("template \(counter)") { counter += 1 }
        return "Template \(counter)"
    }

    /// Adds a template after the others. A default left empty and unnamed
    /// gives way to it.
    public mutating func appendTemplate(_ template: NamedTemplate) {
        if templates.count == 1, templates[0].id == NamedTemplate.defaultID,
           templates[0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            templates = []
        }
        templates.append(template)
    }

    public mutating func renameTemplate(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].name = name
    }

    /// What new notes made from a template are named; empty for "Untitled".
    public mutating func setTemplateTitle(_ id: String, to pattern: String) {
        let pattern = pattern.trimmingCharacters(in: .whitespaces)
        guard let index = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[index].title = pattern.isEmpty ? nil : pattern
    }

    /// Puts a template first, which makes it the one new notes use.
    public mutating func makeDefaultTemplate(_ id: String) {
        guard let index = templates.firstIndex(where: { $0.id == id }), index > 0 else { return }
        templates.insert(templates.remove(at: index), at: 0)
    }
}
