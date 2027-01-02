import Foundation

/// The first lines of a note, each with what it is, for the page a card
/// draws in place of a cover. The index keeps them as one text, a line for
/// each, after a letter for its kind; `Excerpt` keeps the words alone.
public enum NotePreview {
    public enum Kind: Character, Sendable, Hashable {
        case heading = "#"
        case text = " "
        case bullet = "-"
        case todo = "o"
        case done = "x"
        case code = "`"
    }

    public struct Line: Sendable, Hashable {
        public let kind: Kind
        public let text: String

        public init(_ kind: Kind, _ text: String) {
            self.kind = kind
            self.text = text
        }
    }

    /// A card's page shows no more than this, however large.
    private static let lineLimit = 12
    private static let characterLimit = 300
    private static let lineLength = 160
    /// Nothing is looked for further in a note.
    private static let reach = 6_000

    /// The text the index keeps of a note's body; empty for a note without
    /// a word.
    static func make(from body: String) -> String {
        var lines: [String] = []
        var length = 0
        func add(_ kind: Kind, _ text: String) {
            lines.append(String(kind.rawValue) + text.prefix(lineLength))
            length += text.count
        }
        // The fence of the code or math block being read, and whether its
        // lines are shown.
        var fence: (mark: String, isShown: Bool)?
        for rawLine in body.prefix(reach).split(whereSeparator: \.isNewline) {
            guard lines.count < lineLimit, length < characterLimit else { break }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if trimmed.hasPrefix(open.mark) {
                    fence = nil
                } else if open.isShown, !trimmed.isEmpty {
                    add(.code, rawLine.replacingOccurrences(of: "\t", with: "  "))
                }
                continue
            }
            if let mark = ["```", "~~~", "$$"].first(where: { trimmed.hasPrefix($0) }) {
                if mark == "$$" {
                    if trimmed == mark { fence = (mark, false) }
                } else {
                    // A diagram's source and a sealed text are not for reading.
                    let info = trimmed.drop { $0 == "`" || $0 == "~" }.lowercased()
                    fence = (mark, !info.hasPrefix("mermaid") && !info.hasPrefix("agate-"))
                }
                continue
            }
            let text = withoutSchemes(Excerpt.plain(trimmed))
            if !text.isEmpty { add(kind(of: trimmed), text) }
        }
        return lines.joined(separator: "\n")
    }

    /// The lines of a text made by `make(from:)`.
    public static func lines(of preview: String) -> [Line] {
        preview.split(separator: "\n").map { line in
            Line(line.first.flatMap(Kind.init(rawValue:)) ?? .text, String(line.dropFirst()))
        }
    }

    private static func kind(of line: String) -> Kind {
        if line.hasPrefix("#"), line.drop(while: { $0 == "#" }).first == " " { return .heading }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        let marker = digits.isEmpty ? line.first.map { "-*+".contains($0) } == true : ".)".contains(line.dropFirst(digits.count).first ?? " ")
        let rest = line.dropFirst(digits.count + 1)
        guard marker, rest.first == " " else { return .text }
        let words = rest.drop { $0 == " " }
        if words.hasPrefix("[ ] ") { return .todo }
        if words.hasPrefix("[x] ") || words.hasPrefix("[X] ") { return .done }
        return .bullet
    }

    /// An address by its site's name, which is what a small page can show.
    private static func withoutSchemes(_ text: String) -> String {
        guard text.contains("://") else { return text }
        return text.replacingOccurrences(of: #"https?://(www\.)?"#, with: "", options: .regularExpression)
    }
}
