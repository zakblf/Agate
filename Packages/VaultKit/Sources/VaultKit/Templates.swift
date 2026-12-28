import Foundation

/// A base's template for new notes, kept in `base.json` as note text: an
/// optional frontmatter block (default values) and a body.
///
/// `{{title}}`, `{{date}}` and `{{time}}` are replaced when a note is
/// created, in the frontmatter and in the body.
public enum NoteTemplate {
    /// The day a note is made on, as a template writes it.
    public static let dateToken = "{{date}}"
    /// The time a note is made at.
    public static let timeToken = "{{time}}"
    /// The new note's title.
    public static let titleToken = "{{title}}"

    public static func render(_ template: String?, title: String, now: Date = Date()) -> Note {
        guard let template, !template.isEmpty else { return Note() }
        // The title goes in once the values are read: "Dune: Part Two"
        // written in the YAML would break it, and lose every value.
        let mark = "\u{E000}title\u{E001}"
        func titled(_ text: String) -> String { text.replacingOccurrences(of: mark, with: title) }
        let parsed = NoteCodec.decode(fill(normalize(template), now: now).replacingOccurrences(of: titleToken, with: mark))
        // A new note gets its own YAML, written from the values, not the
        // template's text with its placeholders.
        let properties = parsed.frontmatter.properties.map { property in
            let value: PropertyValue = switch property.value {
            case .text(let text): .text(titled(text))
            case .raw(let yaml): .raw(NoteCodec.replacing(mark, with: title, inYAML: yaml))
            case .list(let items): .list(items.map(titled))
            default: property.value
            }
            return Property(key: titled(property.key), value: value)
        }
        return Note(frontmatter: Frontmatter(properties), body: titled(parsed.body))
    }
}

extension NoteTemplate {
    /// `{{date}}` and `{{time}}` filled in.
    static func fill(_ text: String, now: Date) -> String {
        text.replacingOccurrences(of: dateToken, with: DateParsing.dayString(now))
            .replacingOccurrences(of: timeToken, with: now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
    }

    /// A template's title for a new note, filled in; nil when it has none.
    /// A time's colon becomes a dot, which a file name can hold.
    public static func title(_ pattern: String?, now: Date = Date()) -> String? {
        guard let pattern = pattern?.trimmingCharacters(in: .whitespaces), !pattern.isEmpty else { return nil }
        let title = fill(pattern, now: now)
            .replacingOccurrences(of: titleToken, with: "")
            .replacingOccurrences(of: ":", with: ".")
            .trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    /// Fixes what text editors do to a frontmatter fence: a "---" line that
    /// became an em or en dash is turned back into three hyphens.
    public static func normalize(_ template: String) -> String {
        let dashes: Set<Character> = ["-", "\u{2013}", "\u{2014}"]
        var lines = template.components(separatedBy: "\n")
        func isFence(_ line: String) -> Bool {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && trimmed.allSatisfy { dashes.contains($0) } && trimmed != "-" && trimmed != "--"
        }
        guard let first = lines.first, isFence(first) else { return template }
        lines[0] = "---"
        if let close = lines.dropFirst().firstIndex(where: isFence) {
            lines[close] = "---"
        }
        return lines.joined(separator: "\n")
    }

    /// The default values a template sets, for adding them to the base's
    /// fields.
    public static func defaults(of template: String?) -> Frontmatter {
        guard let template else { return Frontmatter() }
        return NoteCodec.decode(normalize(template)).frontmatter
    }
}

/// `[[links]]` between notes.
public enum WikiLinks {
    private static let pattern = try! NSRegularExpression(pattern: "\\[\\[([^\\]\\n]+)\\]\\]")

    /// The note titles a text links to, without `|alias` or `#heading`,
    /// each once, in order.
    public static func targets(in text: String) -> [String] {
        guard text.contains("[[") else { return [] }
        var seen = Set<String>()
        var result: [String] = []
        let range = NSRange(location: 0, length: (text as NSString).length)
        for match in pattern.matches(in: text, range: range) {
            let inner = (text as NSString).substring(with: match.range(at: 1))
            let title = target(of: inner)
            if !title.isEmpty, seen.insert(title.lowercased()).inserted {
                result.append(title)
            }
        }
        return result
    }

    /// `Dune|le livre` and `Dune#Résumé` both point to `Dune`.
    public static func target(of inner: String) -> String {
        var title = inner
        if let bar = title.firstIndex(of: "|") { title = String(title[..<bar]) }
        if let hash = title.firstIndex(of: "#") { title = String(title[..<hash]) }
        return title.trimmingCharacters(in: .whitespaces)
    }
}
