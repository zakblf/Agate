import Foundation

/// A JSON value, as a tool of `AgateTools` takes its arguments and gives
/// its result: what an AI sends and reads, through MCP or the app's chat.
public enum ToolValue: Sendable, Hashable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([ToolValue])
    case object([String: ToolValue])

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
        } else if let array = try? c.decode([ToolValue].self) {
            self = .array(array)
        } else {
            self = .object(try c.decode([String: ToolValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let bool): try c.encode(bool)
        case .number(let number):
            // Whole numbers as integers: `3`, not `3.0`.
            if number.rounded() == number, abs(number) < 9e15 {
                try c.encode(Int64(number))
            } else {
                try c.encode(number)
            }
        case .string(let string): try c.encode(string)
        case .array(let array): try c.encode(array)
        case .object(let object): try c.encode(object)
        }
    }

    // MARK: Reading

    public var string: String? {
        if case .string(let string) = self { return string }
        return nil
    }

    public var number: Double? {
        if case .number(let number) = self { return number }
        return nil
    }

    public var bool: Bool? {
        if case .bool(let bool) = self { return bool }
        return nil
    }

    public var array: [ToolValue]? {
        if case .array(let array) = self { return array }
        return nil
    }

    public var object: [String: ToolValue]? {
        if case .object(let object) = self { return object }
        return nil
    }

    public subscript(key: String) -> ToolValue? {
        object?[key]
    }

    // MARK: JSON text

    /// The value read from JSON text.
    public static func parse(_ data: Data) throws -> ToolValue {
        try JSONDecoder().decode(ToolValue.self, from: data)
    }

    /// The value as JSON text, keys sorted so the same value always reads
    /// the same.
    public func json(pretty: Bool = false) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? encoder.encode(self)) ?? Data("null".utf8), as: UTF8.self)
    }

    /// `value` as JSON.
    init<T: Encodable>(encoding value: T) throws {
        self = try JSONDecoder().decode(ToolValue.self, from: JSONEncoder().encode(value))
    }

    /// This JSON read as a `T`.
    func decoded<T: Decodable>(as type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(self))
    }
}

extension ToolValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
    ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: ToolValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, ToolValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

extension ToolValue {
    /// A note's value as JSON: lists as arrays, numbers as numbers, and
    /// YAML Agate doesn't model as its text.
    init(_ value: PropertyValue) {
        switch value {
        case .text(let text), .raw(let text): self = .string(text)
        case .number(let number): self = .number(number)
        case .bool(let bool): self = .bool(bool)
        case .list(let list): self = .array(list.map(ToolValue.string))
        case .null: self = .null
        }
    }

    /// A frontmatter as a JSON object, by key.
    init(_ frontmatter: Frontmatter) {
        var object: [String: ToolValue] = [:]
        for property in frontmatter.properties {
            object[property.key] = ToolValue(property.value)
        }
        self = .object(object)
    }

    /// A date as ISO 8601, in UTC.
    init(_ date: Date) {
        self = .string(date.formatted(.iso8601))
    }

    init(_ strings: [String]) {
        self = .array(strings.map(ToolValue.string))
    }
}
