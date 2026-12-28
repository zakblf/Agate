import Foundation
import Yams

/// A Markdown note: an optional YAML frontmatter block followed by the body.
public struct Note: Sendable, Hashable {
    public var frontmatter: Frontmatter
    public var body: String

    /// The frontmatter exactly as read from disk, with what it parsed to.
    /// When `frontmatter` is unchanged on save, this text is written back
    /// verbatim so formatting and comments in the YAML survive.
    fileprivate var original: Original?

    fileprivate struct Original: Sendable, Hashable {
        var yaml: String
        var parsed: Frontmatter
        /// Numbers as the note writes them, by property, when Agate would
        /// write them otherwise: `12.50`, `+33612345678`.
        var numbers: [String: String]
    }

    public init(frontmatter: Frontmatter = Frontmatter(), body: String = "") {
        self.frontmatter = frontmatter
        self.body = body
    }

    public var tags: [String] {
        get { frontmatter.tags }
        set { frontmatter.tags = newValue }
    }

    /// The `created` property, when it holds an ISO 8601 date or date-time.
    public var created: Date? {
        guard let text = frontmatter["created"]?.textValue else { return nil }
        return DateParsing.parse(text)
    }
}

/// Reads and writes notes as text.
public enum NoteCodec {
    /// Parses note text. Text whose frontmatter is not valid YAML is kept
    /// whole in `body` so that nothing is lost when the note is saved again.
    ///
    /// Windows line endings are read as plain ones, and written so once the
    /// note is saved: Swift takes `\r\n` for a single character, so no line
    /// of such a note was found.
    public static func decode(_ text: String) -> Note {
        let text = text.utf8.contains(13) ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
        guard let (yaml, body) = splitFrontmatter(text) else {
            return Note(body: text)
        }
        guard let (frontmatter, numbers) = parseYAML(yaml) else {
            return Note(body: text)
        }
        var note = Note(frontmatter: frontmatter, body: body)
        note.original = Note.Original(yaml: yaml, parsed: frontmatter, numbers: numbers)
        return note
    }

    public static func encode(_ note: Note) throws -> String {
        if note.frontmatter.isEmpty {
            return note.body
        }
        let yaml: String
        if let original = note.original, original.parsed == note.frontmatter {
            yaml = original.yaml
        } else {
            yaml = try serializeYAML(note.frontmatter, original: note.original)
        }
        var result = "---\n" + yaml
        if !yaml.isEmpty, !yaml.hasSuffix("\n") { result += "\n" }
        result += "---\n" + note.body
        return result
    }

    // MARK: Frontmatter split

    /// Returns the YAML between the opening and closing `---` lines, and the
    /// text after the closing line.
    static func splitFrontmatter(_ text: String) -> (yaml: String, body: String)? {
        let normalized = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard normalized.hasPrefix("---\n") else { return nil }
        let afterOpen = normalized.index(normalized.startIndex, offsetBy: 4)
        var lineStart = afterOpen
        while lineStart < normalized.endIndex {
            let lineEnd = normalized[lineStart...].firstIndex(of: "\n") ?? normalized.endIndex
            let line = normalized[lineStart..<lineEnd]
            if line == "---" || line == "..." {
                let yaml = String(normalized[afterOpen..<lineStart])
                let bodyStart = lineEnd < normalized.endIndex ? normalized.index(after: lineEnd) : lineEnd
                return (yaml, String(normalized[bodyStart...]))
            }
            if lineEnd == normalized.endIndex { break }
            lineStart = normalized.index(after: lineEnd)
        }
        return nil
    }

    // MARK: YAML → properties

    /// The properties, and the numbers Agate would write otherwise than the
    /// note does (`Note.Original.numbers`).
    private static func parseYAML(_ yaml: String) -> (Frontmatter, numbers: [String: String])? {
        if yaml.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (Frontmatter(), [:])
        }
        guard let node = YAMLLimits.compose(yaml), case .mapping(let mapping) = node else {
            return nil
        }
        var properties: [Property] = []
        var numbers: [String: String] = [:]
        for (keyNode, valueNode) in mapping {
            guard let key = keyNode.string else { continue }
            let value = value(of: valueNode, key: key)
            properties.append(Property(key: key, value: value))
            if case .scalar(let scalar) = valueNode, !isQuoted(scalar), looksNumeric(scalar.string) {
                if case .number(let number) = value, PropertyValue.format(number) == scalar.string { continue }
                numbers[key] = scalar.string
            }
        }
        return (Frontmatter(properties), numbers)
    }

    private static func value(of node: Node, key: String) -> PropertyValue {
        switch node {
        case .scalar(let scalar):
            return scalarValue(scalar)
        case .sequence(let sequence):
            var items: [String] = []
            var allTyped = !sequence.isEmpty
            for item in sequence {
                guard case .scalar(let scalar) = item else {
                    return .raw((try? Yams.serialize(node: node, width: -1, allowUnicode: true)) ?? "")
                }
                items.append(scalar.string)
                if case .text = scalarValue(scalar) { allTyped = false }
            }
            // A list of numbers or booleans, `[1, 2]`, is kept as written:
            // as a list of texts it would come back as `["1", "2"]` once
            // another property changes. Tags are always a list.
            if allTyped, key != "tags" {
                return .raw((try? Yams.serialize(node: node, width: -1, allowUnicode: true)) ?? "")
            }
            return .list(items)
        default:
            return .raw((try? Yams.serialize(node: node, width: -1, allowUnicode: true)) ?? "")
        }
    }

    private static func scalarValue(_ scalar: Node.Scalar) -> PropertyValue {
        let text = scalar.string
        if isQuoted(scalar) { return .text(text) }
        if isNullWord(text) { return .null }
        switch text {
        case "true", "True", "TRUE": return .bool(true)
        case "false", "False", "FALSE": return .bool(false)
        default: break
        }
        if let number = Self.number(text) { return .number(number) }
        return .text(text)
    }

    private static func isQuoted(_ scalar: Node.Scalar) -> Bool {
        [.singleQuoted, .doubleQuoted, .literal, .folded].contains(scalar.style)
    }

    /// Whether a number holds all that `text` says. A phone number's "+"
    /// would be lost, and digits past the fifteenth rounded: those stay
    /// text, which a Number field still sorts and adds up as a number.
    private static func isExactNumber(_ text: String) -> Bool {
        !text.hasPrefix("+") && text.utf8.count { (48...57).contains($0) } <= 15
    }

    /// The number `text` is, when written as one it loses nothing: `0612`
    /// is a text, as is `+33 6`.
    static func number(_ text: String) -> Double? {
        looksNumeric(text) && isExactNumber(text) ? Double(text) : nil
    }

    private static func isNullWord(_ text: String) -> Bool {
        ["", "~", "null", "Null", "NULL"].contains(text)
    }

    private static func looksNumeric(_ text: String) -> Bool {
        // Plain decimal numbers only: keeps version strings, phone numbers or
        // dates such as 2026-10-04 as text.
        var sawDigit = false
        var sawDot = false
        for (offset, ch) in text.enumerated() {
            if ch.isASCII, ch.isNumber {
                sawDigit = true
            } else if ch == "." && !sawDot {
                sawDot = true
            } else if (ch == "-" || ch == "+") && offset == 0 {
                continue
            } else {
                return false
            }
        }
        if text.count > 1, text.hasPrefix("0"), !text.hasPrefix("0.") { return false }
        return sawDigit
    }

    // MARK: properties → YAML

    /// A number that did not change since `original` was read is written as
    /// it was: another property changing must not turn `12.50` into `12.5`.
    private static func serializeYAML(_ frontmatter: Frontmatter, original: Note.Original?) throws -> String {
        var pairs: [(Node, Node)] = []
        for property in frontmatter.properties {
            let value: Node
            if let written = original?.numbers[property.key], original?.parsed[property.key] == property.value {
                value = Node(written, Tag(.implicit), .plain)
            } else {
                value = try node(for: property.value)
            }
            pairs.append((Node(property.key, Tag(.implicit), keyStyle(property.key)), value))
        }
        let mapping = Node.mapping(Node.Mapping(pairs))
        return try Yams.serialize(node: mapping, width: -1, allowUnicode: true)
    }

    private static func keyStyle(_ key: String) -> Node.Scalar.Style {
        needsQuoting(key) ? .doubleQuoted : .plain
    }

    private static func node(for value: PropertyValue) throws -> Node {
        switch value {
        case .text(let s):
            return Node(s, Tag(.implicit), needsQuoting(s) ? .doubleQuoted : .plain)
        case .number(let n):
            return Node(PropertyValue.format(n), Tag(.implicit), .plain)
        case .bool(let b):
            return Node(b ? "true" : "false", Tag(.implicit), .plain)
        case .null:
            return Node("null", Tag(.implicit), .plain)
        case .list(let items):
            let nodes = items.map { Node($0, Tag(.implicit), needsQuoting($0) ? .doubleQuoted : .plain) }
            return Node.sequence(Node.Sequence(nodes, Tag(.implicit), .flow))
        case .raw(let yaml):
            // Read from frontmatter that was within `YAMLLimits`.
            return try Yams.compose(yaml: yaml) ?? Node("null")
        }
    }

    /// A raw value with `mark` replaced in its texts, so that what goes in
    /// can't be read as YAML.
    static func replacing(_ mark: String, with text: String, inYAML yaml: String) -> String {
        func replaced(_ node: Node) -> Node {
            switch node {
            case .scalar(let scalar):
                guard scalar.string.contains(mark) else { return node }
                let string = scalar.string.replacingOccurrences(of: mark, with: text)
                return Node(string, Tag(.implicit), needsQuoting(string) ? .doubleQuoted : .plain)
            case .sequence(var sequence):
                for index in sequence.indices { sequence[index] = replaced(sequence[index]) }
                return .sequence(sequence)
            case .mapping(let mapping):
                return .mapping(Node.Mapping(mapping.map { (replaced($0.key), replaced($0.value)) }, mapping.tag, mapping.style))
            default:
                return node
            }
        }
        guard yaml.contains(mark), let node = YAMLLimits.compose(yaml) else { return yaml }
        return (try? Yams.serialize(node: replaced(node), width: -1, allowUnicode: true)) ?? yaml
    }

    /// True when a plain scalar would be read back as something other than
    /// the same string (a bool, a number, null, a link…), or is not valid as
    /// a plain scalar inside a flow sequence.
    static func needsQuoting(_ s: String) -> Bool {
        if s.isEmpty || isNullWord(s) { return true }
        if ["true", "false", "True", "False", "TRUE", "FALSE", "yes", "no", "on", "off", "Yes", "No"].contains(s) {
            return true
        }
        if looksNumeric(s) || Double(s) != nil { return true }
        if s.first == " " || s.last == " " { return true }
        if let first = s.first, "[]{}&*!|>'\"%@`#,?:-".contains(first) { return true }
        let risky = [": ", " #", "\n", "\t", ",", "[", "]", "{", "}"]
        return risky.contains { s.contains($0) } || s.hasSuffix(":")
    }
}

public enum DateParsing {
    /// A day without time, as typed in frontmatter: `2026-10-04`.
    public static func dayString(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    // Making a formatter costs far more than using one, and views parse a
    // date per note on every sort, so each kind is made once. Formatters
    // are safe to share across threads.
    nonisolated(unsafe) private static let internet: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let localDay: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = .current
        return formatter
    }()
    nonisolated(unsafe) private static let localTime: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter
    }()

    public static func parse(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let date = fastParse(trimmed) { return date }
        // A day or time in those shapes that it refused is no date: the
        // formatters would carry 31 February over into March.
        if hasFastShape(trimmed) || !startsWithYear(trimmed) { return nil }
        return internet.date(from: trimmed) ?? fractional.date(from: trimmed) ?? localDay.date(from: trimmed)
    }

    /// Reads the two shapes Agate writes, `2026-10-07` (a local day) and
    /// `2026-10-07T14:30:00+02:00` (or `Z`), with plain arithmetic: a
    /// formatter takes about a hundred times longer, and a sort reads one
    /// date per note. Anything else is left to the formatters.
    static func fastParse(_ text: String, in zone: TimeZone = .current) -> Date? {
        let b = Array(text.utf8)
        func number(_ from: Int, _ count: Int) -> Int? {
            var value = 0
            for i in from..<(from + count) {
                let digit = Int(b[i]) - 48
                guard (0...9).contains(digit) else { return nil }
                value = value * 10 + digit
            }
            return value
        }
        guard b.count >= 10, b[4] == 45, b[7] == 45,
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              (1...12).contains(month), (1...daysIn(month: month, year: year)).contains(day)
        else { return nil }
        let days = daysFromCivil(year: year, month: month, day: day)
        if b.count == 10 {
            let utc = Date(timeIntervalSince1970: TimeInterval(days * 86_400))
            // The zone's offset at that midnight, not at UTC's: the day the
            // clocks change, the two differ.
            let near = utc.addingTimeInterval(-TimeInterval(zone.secondsFromGMT(for: utc)))
            return utc.addingTimeInterval(-TimeInterval(zone.secondsFromGMT(for: near)))
        }
        guard b.count == 20 || b.count == 25, b[10] == 84 || b[10] == 32, b[13] == 58, b[16] == 58,
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              hour < 24, minute < 60, second < 61
        else { return nil }
        var offset = 0
        if b.count == 20 {
            guard b[19] == 90 else { return nil }
        } else {
            guard b[19] == 43 || b[19] == 45, b[22] == 58, let oh = number(20, 2), let om = number(23, 2),
                  oh <= 14, om < 60 else { return nil }
            offset = (oh * 3600 + om * 60) * (b[19] == 45 ? -1 : 1)
        }
        let seconds = days * 86_400 + hour * 3600 + minute * 60 + second - offset
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    /// `2026-10-07`, or the same followed by a time and a zone, written
    /// with Agate's separators, whatever the digits.
    static func hasFastShape(_ text: String) -> Bool {
        let b = Array(text.utf8)
        guard [10, 20, 25].contains(b.count), b[4] == 45, b[7] == 45 else { return false }
        return b.count == 10 || b[10] == 84 || b[10] == 32
    }

    /// `2026-…`, as every date the formatters read. A text that is no date
    /// is told here: they take a hundred times longer to say so, and a view
    /// asks for each of its notes.
    private static func startsWithYear(_ text: String) -> Bool {
        let start = Array(text.utf8.prefix(5))
        return start.count == 5 && start[4] == 45 && start[..<4].allSatisfy { (48...57).contains($0) }
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Days from 1970-01-01 to a day of the proleptic Gregorian calendar
    /// (Howard Hinnant's algorithm).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public static func format(_ date: Date) -> String {
        localTime.string(from: date)
    }
}

/// What YAML from a note or a file is read at all. A note may come from
/// anyone, and a few aliases can stand for billions of values ("billion
/// laughs"): written out in full, they would hang the app on every launch.
enum YAMLLimits {
    /// Far more than any frontmatter or Obsidian base holds.
    static let maxBytes = 256 << 10
    static let maxNodes = 20_000

    /// The YAML's node, or nil when it is not valid, too long, or holds
    /// more than `maxNodes` values once its aliases are followed.
    static func compose(_ yaml: String) -> Node? {
        guard yaml.utf8.count <= maxBytes, let node = try? Yams.compose(yaml: yaml) else { return nil }
        var budget = maxNodes
        func fits(_ node: Node) -> Bool {
            budget -= 1
            guard budget >= 0 else { return false }
            switch node {
            case .sequence(let sequence): return sequence.allSatisfy(fits)
            case .mapping(let mapping): return mapping.allSatisfy { fits($0.key) && fits($0.value) }
            default: return true
            }
        }
        return fits(node) ? node : nil
    }
}
