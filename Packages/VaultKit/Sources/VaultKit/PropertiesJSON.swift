import Foundation

/// Reads the index's `properties` column, as `SearchIndex.json(_:)` writes
/// it, from its UTF-8 bytes: the same frontmatter as `Codable` would give,
/// or nil for anything else, which then goes the `Codable` way.
enum PropertiesJSON {
    static func read(_ bytes: UnsafeBufferPointer<UInt8>) -> Frontmatter? {
        var reader = Reader(bytes: bytes)
        guard let value = reader.value(), reader.atEnd,
              case .object(let root) = value, root.count == 1, root[0].key == "properties",
              case .array(let entries) = root[0].value else { return nil }
        var properties: [Property] = []
        properties.reserveCapacity(entries.count)
        for entry in entries {
            guard case .object(let fields) = entry, fields.count == 2,
                  fields[0].key == "key", case .string(let key) = fields[0].value,
                  fields[1].key == "value", case .object(let value) = fields[1].value,
                  let property = propertyValue(value) else { return nil }
            properties.append(Property(key: key, value: property))
        }
        return Frontmatter(properties)
    }

    /// `{"t": type, "v": value}`, as `PropertyValue` encodes itself.
    private static func propertyValue(_ fields: [(key: String, value: Value)]) -> PropertyValue? {
        guard let first = fields.first, first.key == "t", case .string(let type) = first.value else { return nil }
        if fields.count == 1 {
            switch type {
            case "text", "number", "bool", "list", "raw": return nil
            default: return .null
            }
        }
        guard fields.count == 2, fields[1].key == "v" else { return nil }
        switch (type, fields[1].value) {
        case ("text", .string(let text)): return .text(text)
        case ("raw", .string(let text)): return .raw(text)
        case ("number", .number(let number)): return .number(number)
        case ("bool", .bool(let bool)): return .bool(bool)
        case ("list", .array(let items)):
            var strings: [String] = []
            strings.reserveCapacity(items.count)
            for item in items {
                guard case .string(let string) = item else { return nil }
                strings.append(string)
            }
            return .list(strings)
        case ("text", _), ("raw", _), ("number", _), ("bool", _), ("list", _): return nil
        default: return .null
        }
    }

    indirect enum Value {
        case string(String)
        case number(Double)
        case bool(Bool)
        case null
        case array([Value])
        case object([(key: String, value: Value)])
    }

    /// A strict JSON reader: nil at the first byte it does not expect.
    struct Reader {
        let bytes: UnsafeBufferPointer<UInt8>
        var index = 0

        var atEnd: Bool {
            mutating get { skipSpace(); return index == bytes.count }
        }

        mutating func value() -> Value? {
            skipSpace()
            guard index < bytes.count else { return nil }
            switch bytes[index] {
            case UInt8(ascii: "{"): return object()
            case UInt8(ascii: "["): return array()
            case UInt8(ascii: "\""): return string().map(Value.string)
            case UInt8(ascii: "t"): return word("true") ? .bool(true) : nil
            case UInt8(ascii: "f"): return word("false") ? .bool(false) : nil
            case UInt8(ascii: "n"): return word("null") ? .null : nil
            default: return number()
            }
        }

        private mutating func object() -> Value? {
            index += 1
            var fields: [(key: String, value: Value)] = []
            skipSpace()
            if take(UInt8(ascii: "}")) { return .object(fields) }
            repeat {
                skipSpace()
                guard let key = string() else { return nil }
                skipSpace()
                guard take(UInt8(ascii: ":")), let value = value() else { return nil }
                // A key twice: whichever `Codable` keeps, not guessed here.
                guard !fields.contains(where: { $0.key == key }) else { return nil }
                fields.append((key, value))
                skipSpace()
            } while take(UInt8(ascii: ","))
            return take(UInt8(ascii: "}")) ? .object(fields) : nil
        }

        private mutating func array() -> Value? {
            index += 1
            var items: [Value] = []
            skipSpace()
            if take(UInt8(ascii: "]")) { return .array(items) }
            repeat {
                guard let item = value() else { return nil }
                items.append(item)
                skipSpace()
            } while take(UInt8(ascii: ","))
            return take(UInt8(ascii: "]")) ? .array(items) : nil
        }

        private mutating func string() -> String? {
            guard take(UInt8(ascii: "\"")) else { return nil }
            let start = index
            // Most strings have no escape: read in one piece.
            while index < bytes.count {
                let byte = bytes[index]
                if byte == UInt8(ascii: "\"") {
                    let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<index]), as: UTF8.self)
                    index += 1
                    return text
                }
                if byte == UInt8(ascii: "\\") { break }
                if byte < 0x20 { return nil }
                index += 1
            }
            var utf8 = Array(bytes[start..<index])
            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                switch byte {
                case UInt8(ascii: "\""):
                    return String(decoding: utf8, as: UTF8.self)
                case UInt8(ascii: "\\"):
                    guard index < bytes.count else { return nil }
                    let escaped = bytes[index]
                    index += 1
                    switch escaped {
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): utf8.append(escaped)
                    case UInt8(ascii: "n"): utf8.append(0x0A)
                    case UInt8(ascii: "r"): utf8.append(0x0D)
                    case UInt8(ascii: "t"): utf8.append(0x09)
                    case UInt8(ascii: "b"): utf8.append(0x08)
                    case UInt8(ascii: "f"): utf8.append(0x0C)
                    case UInt8(ascii: "u"):
                        guard var scalar = hex4() else { return nil }
                        if (0xD800..<0xDC00).contains(scalar) {
                            guard take(UInt8(ascii: "\\")), take(UInt8(ascii: "u")),
                                  let low = hex4(), (0xDC00..<0xE000).contains(low) else { return nil }
                            scalar = 0x10000 + ((scalar - 0xD800) << 10) + (low - 0xDC00)
                        }
                        guard let unicode = Unicode.Scalar(scalar) else { return nil }
                        utf8.append(contentsOf: String(Character(unicode)).utf8)
                    default: return nil
                    }
                default:
                    if byte < 0x20 { return nil }
                    utf8.append(byte)
                }
            }
            return nil
        }

        private mutating func hex4() -> UInt32? {
            guard index + 4 <= bytes.count else { return nil }
            var value: UInt32 = 0
            for _ in 0..<4 {
                let byte = bytes[index]
                index += 1
                let digit: UInt8
                switch byte {
                case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = byte - UInt8(ascii: "0")
                case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = byte - UInt8(ascii: "a") + 10
                case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = byte - UInt8(ascii: "A") + 10
                default: return nil
                }
                value = value << 4 | UInt32(digit)
            }
            return value
        }

        private mutating func number() -> Value? {
            let start = index
            while index < bytes.count {
                switch bytes[index] {
                case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "+"),
                     UInt8(ascii: "."), UInt8(ascii: "e"), UInt8(ascii: "E"):
                    index += 1
                default:
                    return finish(start)
                }
            }
            return finish(start)
        }

        private func finish(_ start: Int) -> Value? {
            guard index > start else { return nil }
            let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<index]), as: UTF8.self)
            // Only JSON's own numbers: no "+1", ".5", "1." or "01".
            guard text.first != "+", text.first != ".", text.last != ".",
                  let number = Double(text), number.isFinite else { return nil }
            let digits = text.hasPrefix("-") ? text.dropFirst() : Substring(text)
            if digits.count > 1, digits.hasPrefix("0"), !digits.hasPrefix("0.") { return nil }
            return .number(number)
        }

        private mutating func word(_ word: StaticString) -> Bool {
            let count = word.utf8CodeUnitCount
            guard index + count <= bytes.count else { return false }
            for offset in 0..<count where bytes[index + offset] != word.utf8Start[offset] { return false }
            index += count
            return true
        }

        private mutating func take(_ byte: UInt8) -> Bool {
            guard index < bytes.count, bytes[index] == byte else { return false }
            index += 1
            return true
        }

        private mutating func skipSpace() {
            while index < bytes.count {
                switch bytes[index] {
                case 0x20, 0x0A, 0x0D, 0x09: index += 1
                default: return
                }
            }
        }
    }
}
