import Foundation

/// Any JSON value: what a settings file holds that this build of Agate
/// doesn't know, kept as it was read so it can be written back.
enum JSONValue: Sendable, Hashable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let bool = try? c.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? c.decode(Double.self) {
            self = .number(number)
        } else if let string = try? c.decode(String.self) {
            self = .string(string)
        } else if let array = try? c.decode([JSONValue].self) {
            self = .array(array)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let bool): try c.encode(bool)
        case .number(let number): try c.encode(number)
        case .string(let string): try c.encode(string)
        case .array(let array): try c.encode(array)
        case .object(let object): try c.encode(object)
        }
    }

    var string: String? {
        if case .string(let string) = self { return string }
        return nil
    }

    var array: [JSONValue]? {
        if case .array(let array) = self { return array }
        return nil
    }

    var object: [String: JSONValue]? {
        if case .object(let object) = self { return object }
        return nil
    }

    /// `value` as JSON.
    init<T: Encodable>(encoding value: T) throws {
        self = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
    }

    /// This JSON read as a `T`.
    func decoded<T: Decodable>(as type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(self))
    }
}

/// A key of any name, to read the keys Agate doesn't know.
struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

/// What a `base.json` or `vault.json` holds that this build doesn't know:
/// keys a later build, another device or another tool wrote, and sort or
/// filter rules of a kind this build can't apply. A build that dropped
/// them when it saved the settings would take them from every device, so
/// they are kept as read and written back where they were. A rule this
/// build can't apply is left out of its view, rather than making the whole
/// file unreadable, and stays in the file.
struct UnknownKeys: Sendable, Hashable {
    /// Keys at the top of the file.
    var top: [String: JSONValue] = [:]
    /// Keys of a field, a view or a template, by its id.
    var fields: [String: [String: JSONValue]] = [:]
    var views: [String: [String: JSONValue]] = [:]
    var templates: [String: [String: JSONValue]] = [:]
    /// Sort and filter rules this build can't apply, by the view's id.
    var sorts: [String: [JSONValue]] = [:]
    var filters: [String: [JSONValue]] = [:]

    var isEmpty: Bool {
        top.isEmpty && fields.isEmpty && views.isEmpty && templates.isEmpty && sorts.isEmpty && filters.isEmpty
    }

    /// Adds what `other` keeps and this doesn't, as a merge of two
    /// versions of the file does.
    mutating func add(_ other: UnknownKeys) {
        top.merge(other.top) { mine, _ in mine }
        fields.merge(other.fields) { mine, _ in mine }
        views.merge(other.views) { mine, _ in mine }
        templates.merge(other.templates) { mine, _ in mine }
        sorts.merge(other.sorts) { mine, _ in mine }
        filters.merge(other.filters) { mine, _ in mine }
    }

    /// The keys of `object` that are not in `known`.
    static func unknown(in object: [String: JSONValue], known: Set<String>) -> [String: JSONValue] {
        object.filter { !known.contains($0.key) }
    }

    /// The unknown keys of each object of `list`, by its `id`; the objects
    /// with none are left out.
    static func byID(_ list: [JSONValue], known: Set<String>) -> [String: [String: JSONValue]] {
        var result: [String: [String: JSONValue]] = [:]
        for item in list {
            guard let object = item.object, let id = object["id"]?.string else { continue }
            let extra = unknown(in: object, known: known)
            if !extra.isEmpty { result[id] = extra }
        }
        return result
    }

    /// The keys at the top of what `decoder` reads that are not in `known`.
    static func top(of decoder: Decoder, known: Set<String>) throws -> [String: JSONValue] {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        var result: [String: JSONValue] = [:]
        for key in c.allKeys where !known.contains(key.stringValue) {
            result[key.stringValue] = try c.decode(JSONValue.self, forKey: key)
        }
        return result
    }

    /// Writes the keys of `top` that `known` doesn't name.
    func encodeTop(to encoder: Encoder, known: Set<String>) throws {
        guard !top.isEmpty else { return }
        var c = encoder.container(keyedBy: AnyCodingKey.self)
        for (key, value) in top where !known.contains(key) {
            try c.encode(value, forKey: AnyCodingKey(key))
        }
    }

    /// `value` as JSON with `extra`'s keys it doesn't have, and `rules`
    /// added at the end of its lists of those names.
    static func merged<T: Encodable>(
        _ value: T, adding extra: [String: JSONValue], rules: [String: [JSONValue]] = [:]
    ) throws -> JSONValue {
        let encoded = try JSONValue(encoding: value)
        guard var object = encoded.object else { return encoded }
        for (key, more) in extra where object[key] == nil {
            object[key] = more
        }
        for (key, more) in rules where !more.isEmpty {
            object[key] = .array((object[key]?.array ?? []) + more)
        }
        return .object(object)
    }

    // MARK: Views

    /// A view of `base.json` as this build can show it: the sort and
    /// filter rules it can't apply are taken out, into `sorts` and
    /// `filters`. Anything else it can't read still throws.
    mutating func readableView(_ raw: JSONValue) throws -> ViewConfig {
        guard var object = raw.object else { return try raw.decoded(as: ViewConfig.self) }
        let id = object["id"]?.string ?? ""
        func split(_ key: String, isKnown: (JSONValue) -> Bool) -> [JSONValue] {
            guard let rules = object[key]?.array else { return [] }
            let unknown = rules.filter { !isKnown($0) }
            if !unknown.isEmpty { object[key] = .array(rules.filter(isKnown)) }
            return unknown
        }
        let sorts = split("sort") { SortRule.Direction(rawValue: $0.object?["dir"]?.string ?? "") != nil }
        let filters = split("filter") { FilterRule.Operator(rawValue: $0.object?["op"]?.string ?? "") != nil }
        if !sorts.isEmpty { self.sorts[id] = sorts }
        if !filters.isEmpty { self.filters[id] = filters }
        return try JSONValue.object(object).decoded(as: ViewConfig.self)
    }

    /// A view as JSON, with what this build kept of it and didn't know.
    func encodable(_ view: ViewConfig) throws -> JSONValue? {
        let extra = views[view.id] ?? [:]
        let sorts = self.sorts[view.id] ?? []
        let filters = self.filters[view.id] ?? []
        guard !extra.isEmpty || !sorts.isEmpty || !filters.isEmpty else { return nil }
        return try Self.merged(view, adding: extra, rules: ["sort": sorts, "filter": filters])
    }
}

// The keys each part of the settings has in this build: the others are
// kept as unknown. `UnknownKeysTests` checks each list against what the
// part writes.

extension FieldDefinition {
    static let knownKeys: Set<String> = ["id", "name", "type", "options", "max", "visibility"]
}

extension NamedTemplate {
    static let knownKeys: Set<String> = ["id", "name", "text", "title"]
}

extension ViewConfig {
    static let knownKeys: Set<String> = [
        "id", "name", "type", "icon", "sort", "filter", "show", "groupBy", "cover", "checkbox",
        "hideChecked", "open", "widths", "showsTotals", "coverSize", "coverRatio", "coverFormat",
        "cardWidth", "cardsPerRow", "showsContent", "fieldStyle", "rowSize", "showsImage",
    ]
}
