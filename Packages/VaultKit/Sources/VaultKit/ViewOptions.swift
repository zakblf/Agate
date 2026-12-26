import Foundation

// What the Options of a view say and offer, the same on the Mac and the
// iPhone: the names of layouts, field types and filter conditions, the
// conditions a field can take, the settings of a view that are one of
// its base's fields, and the one-line summaries of its sort and filters.
// Each app draws them its own way.

extension FieldType {
    public var label: String {
        switch self {
        case .text: L10n.string("Text")
        case .number: L10n.string("Number")
        case .rating: L10n.string("Rating")
        case .date: L10n.string("Date")
        case .select: L10n.string("Select")
        case .multiSelect: L10n.string("Multi-select")
        case .checkbox: L10n.string("Checkbox")
        case .url: L10n.string("URL")
        case .image: L10n.string("Image")
        case .link: L10n.string("Note link")
        }
    }

    /// The types a user can give a field.
    public static let choosable: [FieldType] = allCases.filter { $0 != .link }

    public var hasOptions: Bool { self == .select || self == .multiSelect }
}

extension ViewType {
    /// The layout's name, and a new view's.
    public var defaultName: String {
        switch self {
        case .list: L10n.string("List")
        case .table: L10n.string("Table")
        case .cards: L10n.string("Cards")
        }
    }
}

extension CoverFormat {
    /// The cover's proportions, width to height.
    public var ratioLabel: String {
        switch self {
        case .landscape: "16:9"
        case .square: "1:1"
        case .portrait: "2:3"
        case .original: L10n.string("Original")
        }
    }

    public var title: String {
        switch self {
        case .landscape: L10n.string("Landscape")
        case .square: L10n.string("Square")
        case .portrait: L10n.string("Portrait")
        case .original: L10n.string("Original")
        }
    }
}

extension FieldStyle {
    public var title: String {
        switch self {
        case .detailed: L10n.string("Labels")
        case .inline: L10n.string("Icons")
        case .compact: L10n.string("Compact")
        }
    }
}

extension FilterRule.Operator {
    public var label: String {
        switch self {
        case .is: L10n.string("is")
        case .isNot: L10n.string("is not")
        case .contains: L10n.string("contains")
        case .before: L10n.string("is before")
        case .after: L10n.string("is after")
        case .isEmpty: L10n.string("is empty")
        case .isNotEmpty: L10n.string("is not empty")
        }
    }

    public var needsValue: Bool { self != .isEmpty && self != .isNotEmpty }

    /// The conditions a field of `type` can be filtered by, the one a new
    /// filter takes first.
    public static func available(for type: FieldType) -> [FilterRule.Operator] {
        switch type {
        case .number, .rating, .date: [.is, .isNot, .before, .after, .isEmpty, .isNotEmpty]
        case .checkbox: [.is, .isNot]
        default: [.is, .isNot, .contains, .isEmpty, .isNotEmpty]
        }
    }
}

extension FilterRule {
    /// A rule on a field, with the value a new filter most likely wants.
    public static func new(for field: FieldDefinition, now: Date = Date()) -> FilterRule {
        let value: String? = switch field.type {
        case .checkbox: "true"
        case .select, .multiSelect: field.options?.first
        case .date: DateParsing.dayString(now)
        default: nil
        }
        return FilterRule(field: field.id, op: Operator.available(for: field.type)[0], value: value)
    }
}

extension ViewConfig {
    /// True when the view sorts in a way the user chose.
    public var hasCustomSort: Bool {
        guard let sort, !sort.isEmpty else { return false }
        return sort != ViewConfig.defaultList.sort
    }

    /// The first field sorted by, and how many more; nil for the default
    /// order.
    public func sortSummary(in config: BaseConfig?) -> String? {
        guard hasCustomSort, let rules = sort, let first = rules.first else { return nil }
        let name = ViewEngine.field(first.field, in: config).name
        return rules.count == 1 ? name : L10n.string("\(name) +\(rules.count - 1)")
    }

    /// The one filter, or how many; nil for none.
    public func filterSummary(in config: BaseConfig?) -> String? {
        let rules = filter ?? []
        guard let rule = rules.first else { return nil }
        guard rules.count == 1 else { return L10n.string("\(rules.count) filters") }
        let name = ViewEngine.field(rule.field, in: config).name
        let value = (rule.value ?? "").trimmingCharacters(in: .whitespaces)
        guard rule.op.needsValue, !value.isEmpty else { return L10n.string("\(name) \(rule.op.label)") }
        return rule.op == .is ? L10n.string("\(name): \(value)") : L10n.string("\(name) \(rule.op.label) \(value)")
    }
}

/// The settings of a view that are one of its base's fields.
public enum ViewChoice: Hashable, Sendable {
    case group, columns, cover, checkbox

    public var title: String {
        switch self {
        case .group, .columns: L10n.string("Group")
        case .cover: L10n.string("Cover")
        case .checkbox: L10n.string("Checkbox")
        }
    }

    /// An SF Symbol's name.
    public var symbol: String {
        switch self {
        case .group: "rectangle.3.group"
        case .columns: "rectangle.split.3x1"
        case .cover: "photo"
        case .checkbox: "checkmark.square"
        }
    }

    /// The types of field it can be; nil for any.
    public var types: Set<FieldType>? {
        switch self {
        case .group: nil
        case .columns: [.select]
        case .cover: [.image, .url, .text]
        case .checkbox: [.checkbox]
        }
    }

    /// The fields it can be.
    public func fields(in config: BaseConfig?) -> [FieldDefinition] {
        ViewEngine.allFields(config).filter { field in
            field.id != "title" && (types.map { $0.contains(field.type) } ?? true)
        }
    }

    private var keyPath: WritableKeyPath<ViewConfig, String?> {
        switch self {
        case .group, .columns: \.groupBy
        case .cover: \.cover
        case .checkbox: \.checkbox
        }
    }

    /// The field the view uses for it; nil for none.
    public func field(of view: ViewConfig, in config: BaseConfig?) -> String? {
        self == .cover ? view.coverField(in: config) : view[keyPath: keyPath]
    }

    public func set(_ field: String?, of view: inout ViewConfig) {
        if self == .cover { view.setCover(field) } else { view[keyPath: keyPath] = field }
    }

    /// The name of the field the view uses for it, or what none is called.
    public func value(of view: ViewConfig, in config: BaseConfig?) -> String {
        field(of: view, in: config).map { ViewEngine.field($0, in: config).name } ?? L10n.string("None")
    }
}
