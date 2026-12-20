import Foundation
import VaultKit

/// What VoiceOver hears of a note, the same on the Mac and the iPhone: the
/// text as it is shown, without the syntax hidden off the line being
/// edited, a box as "To-do", a table as its size; and the rotors that go
/// from heading to heading, to-do to to-do, link to link and table to
/// table. Everything here is worked out when VoiceOver asks, never as the
/// note is typed.
@MainActor
enum MarkdownSpeech {
    /// The words of `range` as VoiceOver reads them (`markdownHidden` and
    /// `markdownSpoken`, set by `MarkdownStyler`).
    static func text(of storage: NSAttributedString, in range: NSRange) -> String {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        guard range.length > 0 else { return "" }
        let text = storage.string as NSString
        var spoken = ""
        storage.enumerateAttributes(in: range) { attributes, run, _ in
            if attributes[.markdownFoldedAway] != nil {
                return
            } else if let words = attributes[.markdownSpoken] as? String {
                spoken += words + ", "
            } else if attributes[.markdownHidden] == nil {
                spoken += text.substring(with: run)
            }
        }
        return spoken
    }

    // MARK: Rotors

    enum Rotor: CaseIterable {
        case headings, tasks, links, tables
    }

    /// A place a rotor stops at: the words to read there, and its label in
    /// the rotor's list.
    struct Stop {
        let range: NSRange
        let label: String
    }

    private static let heading = try! NSRegularExpression(pattern: "^(#{1,6})[ \\t]+(.+?)[ \\t#]*$", options: [.anchorsMatchLines])
    private static let task = try! NSRegularExpression(pattern: "^[ \\t]*[-*+] \\[([ xX])\\] (.*)$", options: [.anchorsMatchLines])
    private static let link = try! NSRegularExpression(pattern: "(?<!!)\\[\\[([^\\]\\n|]+)(?:\\|([^\\]\\n]+))?\\]\\]|(?<![!\\\\])\\[([^\\]\\n]+)\\]\\(")
    private static let fence = try! NSRegularExpression(
        pattern: "^[ \\t]*(```+|~~~+)[^\\n]*$[\\s\\S]*?^[ \\t]*\\1[ \\t]*$", options: [.anchorsMatchLines])

    /// Every stop of `rotor` in the text, in order; nothing in code.
    static func stops(_ rotor: Rotor, in text: NSString) -> [Stop] {
        let string = text as String
        let full = NSRange(location: 0, length: text.length)
        if rotor == .tables {
            return MarkdownStyler.tableBlocks(in: text).map { block in
                let lines = text.substring(with: block).split(separator: "\n", omittingEmptySubsequences: false)
                let header = String(lines.first ?? "")
                let columns = MarkdownTableText.cells(of: String(header.dropFirst(MarkdownTable.quote(of: header).count))).count
                return Stop(range: block, label: Spoken.table(rows: max(0, lines.count - 2), columns: columns))
            }
        }
        let code = text.range(of: "```").location != NSNotFound || text.range(of: "~~~").location != NSNotFound
            ? fence.matches(in: string, range: full).map(\.range) : []
        func inCode(_ range: NSRange) -> Bool { code.contains { NSIntersectionRange($0, range).length > 0 } }
        switch rotor {
        case .headings:
            return heading.matches(in: string, range: full).compactMap { match in
                guard !inCode(match.range) else { return nil }
                let title = match.range(at: 2)
                return Stop(range: title, label: "\(Spoken.heading(level: match.range(at: 1).length)): \(text.substring(with: title))")
            }
        case .tasks:
            return task.matches(in: string, range: full).compactMap { match in
                guard !inCode(match.range) else { return nil }
                let done = text.substring(with: match.range(at: 1)) != " "
                return Stop(range: match.range(at: 2), label: "\(done ? Spoken.done : Spoken.todo): \(text.substring(with: match.range(at: 2)))")
            }
        case .links:
            return link.matches(in: string, range: full).compactMap { match in
                guard !inCode(match.range) else { return nil }
                // `[[Dune|the book]]` reads "the book", as it shows.
                let label = [2, 1, 3].map { match.range(at: $0) }.first { $0.location != NSNotFound } ?? match.range
                return Stop(range: label, label: text.substring(with: label))
            }
        case .tables:
            return []
        }
    }

    /// The stop after (or before) `location`; from the caret, a stop
    /// starting there counts.
    static func stop(in stops: [Stop], from location: Int, forward: Bool, including: Bool, matching filter: String = "") -> Stop? {
        let found = stops.filter { filter.isEmpty || $0.label.localizedCaseInsensitiveContains(filter) }
        if forward {
            return found.first { including ? $0.range.location >= location : $0.range.location > location }
        }
        return found.last { $0.range.location < location }
    }

    // MARK: To-dos

    private static let box = try! NSRegularExpression(pattern: "^[ \\t]*[-*+] \\[([ xX])\\] ")

    /// The character between the brackets of the to-do on the line at
    /// `location`, " " or "x", or nil when the line is not a to-do.
    static func taskState(onLineAt location: Int, in text: NSString) -> NSRange? {
        guard location <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        return box.firstMatch(in: text as String, options: .anchored, range: line)?.range(at: 1)
    }
}

/// The words VoiceOver says for what the editor draws.
@MainActor
enum Spoken {
    static let todo = String(localized: "To-do")
    static let todos = String(localized: "To-dos")
    static let done = String(localized: "To-do, checked")
    static let rule = String(localized: "Separator")
    static let image = String(localized: "Image")
    static let diagram = String(localized: "Diagram")
    static let toggleTask = String(localized: "Check or Uncheck To-do")

    static func heading(level: Int) -> String {
        String(localized: "Heading \(level)")
    }

    static func table(rows: Int, columns: Int) -> String {
        String(localized: "Table, \(rows) rows, \(columns) columns")
    }
}
