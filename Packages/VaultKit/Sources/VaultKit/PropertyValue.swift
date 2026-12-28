import Foundation

/// A value stored in a note's YAML frontmatter.
///
/// Values are kept close to their YAML shape so that a note read and written
/// back without changes stays byte-for-byte identical. Typed meaning (date,
/// select, rating…) comes from the base's field definitions, not from here.
public enum PropertyValue: Sendable, Hashable, Codable {
    case text(String)
    case number(Double)
    case bool(Bool)
    case list([String])
    case null
    /// A nested YAML structure we do not model, kept as YAML text so it can be
    /// written back unchanged.
    case raw(String)

    public var textValue: String? {
        switch self {
        case .text(let s): s
        case .number(let n): PropertyValue.format(n)
        case .bool(let b): b ? "true" : "false"
        case .list(let l): l.joined(separator: ", ")
        case .null: nil
        case .raw(let r): r
        }
    }

    public var listValue: [String] {
        switch self {
        case .list(let l): l
        case .text(let s) where !s.isEmpty: [s]
        default: []
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    /// Its number, if it is one to count with: `nan` and `inf` are words.
    public var numberValue: Double? {
        let number: Double? = switch self {
        case .number(let n): n
        case .text(let s): Double(s)
        default: nil
        }
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    /// The stars a rating fills, from none to the most a field has. A note
    /// can hold any number, even one past what an `Int` takes.
    public static func stars(_ number: Double?) -> Int {
        guard let number, number.isFinite else { return 0 }
        return Int(min(max(number, 0), Double(FieldDefinition.starCounts.upperBound)))
    }

    public var stars: Int { Self.stars(numberValue) }

    /// A structure Agate shows and never edits.
    public var isNested: Bool {
        if case .raw = self { true } else { false }
    }

    /// A nested value on one line, as a table, a card or a list shows it,
    /// whatever the type of its field; nil for any other value.
    public var nestedLine: String? {
        guard case .raw(let yaml) = self else { return nil }
        return yaml.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
    }

    /// No value, or one with nothing in it: its field shows as empty.
    public static func isBlank(_ value: PropertyValue?) -> Bool {
        switch value {
        case nil, .null?: true
        case .text(let text)?: text.trimmingCharacters(in: .whitespaces).isEmpty
        case .list(let list)?: list.isEmpty
        default: false
        }
    }

    static func format(_ n: Double) -> String {
        if n.rounded() == n, abs(n) < 9e15 { return String(Int64(n)) }
        return String(n)
    }

    // MARK: Codable (used by the index to store properties as JSON)

    private enum CodingKeys: String, CodingKey { case t, v }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .t) {
        case "text": self = .text(try c.decode(String.self, forKey: .v))
        case "number": self = .number(try c.decode(Double.self, forKey: .v))
        case "bool": self = .bool(try c.decode(Bool.self, forKey: .v))
        case "list": self = .list(try c.decode([String].self, forKey: .v))
        case "raw": self = .raw(try c.decode(String.self, forKey: .v))
        default: self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let s): try c.encode("text", forKey: .t); try c.encode(s, forKey: .v)
        case .number(let n): try c.encode("number", forKey: .t); try c.encode(n, forKey: .v)
        case .bool(let b): try c.encode("bool", forKey: .t); try c.encode(b, forKey: .v)
        case .list(let l): try c.encode("list", forKey: .t); try c.encode(l, forKey: .v)
        case .raw(let r): try c.encode("raw", forKey: .t); try c.encode(r, forKey: .v)
        case .null: try c.encode("null", forKey: .t)
        }
    }
}

/// One `key: value` line of a frontmatter block.
public struct Property: Sendable, Hashable, Codable {
    public var key: String
    public var value: PropertyValue

    public init(key: String, value: PropertyValue) {
        self.key = key
        self.value = value
    }

    /// The field it is shown and edited as when its base defines none: the
    /// one that keeps the shape of its value.
    public var impliedField: FieldDefinition {
        let type: FieldType = switch value {
        case .list: .multiSelect
        case .bool: .checkbox
        case .number: .number
        case .text, .null, .raw: .text
        }
        return FieldDefinition(id: key, name: key, type: type)
    }
}

/// The ordered list of properties at the top of a note.
public struct Frontmatter: Sendable, Hashable, Codable {
    public private(set) var properties: [Property]

    public init(_ properties: [Property] = []) {
        self.properties = properties
    }

    public var isEmpty: Bool { properties.isEmpty }
    public var keys: [String] { properties.map(\.key) }

    /// Reading returns the value for `key`. Writing replaces it in place (so
    /// the key keeps its position), appends a new key, or removes it with nil.
    public subscript(key: String) -> PropertyValue? {
        get { properties.first(where: { $0.key == key })?.value }
        set {
            if let index = properties.firstIndex(where: { $0.key == key }) {
                if let newValue {
                    properties[index].value = newValue
                } else {
                    properties.remove(at: index)
                }
            } else if let newValue {
                properties.append(Property(key: key, value: newValue))
            }
        }
    }

    public var tags: [String] {
        get { self["tags"]?.listValue ?? [] }
        set { self["tags"] = newValue.isEmpty ? nil : .list(newValue) }
    }

    /// The part of its banner a note shows; nil until one is picked.
    public var bannerPosition: BannerPosition? {
        self[BannerPosition.key]?.textValue.flatMap(BannerPosition.init)
    }
}

/// The part of a picture a banner keeps when its frame cuts it.
public enum BannerPosition: String, Sendable, CaseIterable {
    case top, middle, bottom

    /// Where a note keeps it: no field, so it shows among no properties.
    public static let key = "bannerPosition"
}
