import Foundation

/// The icons a base, a view or a vault can have, offered by the icon
/// pickers of the Mac and the iPhone: Apple's symbols, with words to find
/// them by, and every emoji of one character, both in categories.
public enum IconCatalog {
    /// Emoji shown first, before all the others.
    public static let suggestions: [String] = [
        "📁", "📚", "📖", "📝", "✏️", "📌", "📎", "🗂️",
        "💡", "🎯", "✅", "⭐️", "🔥", "❤️", "🌱", "🌍",
        "🏠", "💼", "💰", "🛒", "✈️", "🍽️", "🎬", "🎵",
        "🎮", "⚽️", "🏃", "🧠", "🧪", "💻", "📷", "🎨",
        "👥", "🗓️", "⏰", "🔒", "🚀", "🐶", "☕️", "🌙",
        "📦", "🧾", "🏦", "🎓", "🩺", "🌿", "🎁", "🧩",
    ]

    /// Every emoji in Apple's categories, the suggestions first, each
    /// with its name to be found by.
    public static let emojiSections: [(title: String, emoji: [(emoji: String, words: String)])] = {
        let all = sections(of: emojiTable).map { (title: $0.title, emoji: $0.rows.map { (emoji: $0.icon, words: $0.words) }) }
        let names = Dictionary(all.flatMap(\.emoji).map { ($0.emoji, $0.words) }, uniquingKeysWith: { _, last in last })
        let suggested = suggestions.map { emoji in
            (emoji: emoji, words: names[emoji] ?? names.first { isSame($0.key, emoji) }?.value ?? "")
        }
        return [(title: L10n.string("Suggested"), emoji: suggested)] + all
    }()

    // Their words cut once: each key typed in the search asks for them all.
    private static let allEmoji = emojiSections.dropFirst().flatMap(\.emoji).map { (emoji: $0.emoji, words: split($0.words)) }

    /// The emoji a search finds: by the words of their names, or the emoji
    /// itself, typed.
    public static func emoji(matching query: String) -> [String] {
        let typed = split(query)
        return allEmoji.filter { holds($0.words, typed) || isSame($0.emoji, query) }.map(\.emoji)
    }

    /// Apple's symbols in categories, each with the words that find it
    /// besides its name.
    public static let symbolSections: [(title: String, symbols: [(name: String, words: String)])] =
        sections(of: symbolTable).map { (title: $0.title, symbols: $0.rows.map { (name: $0.icon, words: $0.words) }) }

    static let allSymbols = symbolSections.flatMap(\.symbols)
    private static let symbolWords = allSymbols.map { (name: $0.name, words: split($0.name + " " + $0.words)) }

    /// The names of the symbols a search finds, by their words or their name.
    public static func symbols(matching query: String) -> [String] {
        let typed = split(query)
        return symbolWords.filter { holds($0.words, typed) }.map(\.name)
    }

    /// Whether every word typed starts one of `words`: "sport" is not in
    /// "transport".
    private static func holds(_ words: [Substring], _ typed: [Substring]) -> Bool {
        !typed.isEmpty && typed.allSatisfy { word in words.contains { $0.hasPrefix(word) } }
    }

    private static func split(_ text: String) -> [Substring] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }
    }

    /// A table's categories: a line "# " and its name starts each, then
    /// come its icons, a tab after each, and their words.
    private static func sections(of table: String) -> [(title: String, rows: [(icon: String, words: String)])] {
        var result: [(title: String, rows: [(icon: String, words: String)])] = []
        for line in table.split(separator: "\n") {
            if line.hasPrefix("# ") {
                result.append((L10n.string(String.LocalizationValue(String(line.dropFirst(2)))), []))
            } else if let tab = line.firstIndex(of: "\t"), !result.isEmpty {
                result[result.count - 1].rows.append((String(line[..<tab]), String(line[line.index(after: tab)...])))
            }
        }
        return result
    }

    /// Whether two emoji are the same, whether or not either asks to be
    /// drawn as a picture.
    public static func isSame(_ emoji: String, _ other: String?) -> Bool {
        guard let other else { return false }
        let picture: Unicode.Scalar = "\u{FE0F}"
        return emoji.unicodeScalars.filter { $0 != picture }.elementsEqual(other.unicodeScalars.filter { $0 != picture })
    }
}
