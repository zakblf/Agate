import Foundation

/// The icons a base can have, offered by the icon pickers of the Mac and
/// the iPhone: Apple symbols with words to find them by, and every emoji
/// of one character in sections.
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
        var names: [String: String] = [:]
        var result: [(title: String, emoji: [(emoji: String, words: String)])] = []
        for line in emojiTable.split(separator: "\n") {
            if line.hasPrefix("# ") {
                result.append((L10n.string(String.LocalizationValue(String(line.dropFirst(2)))), []))
            } else if let tab = line.firstIndex(of: "\t"), !result.isEmpty {
                let emoji = String(line[..<tab])
                let words = String(line[line.index(after: tab)...])
                names[emoji] = words
                result[result.count - 1].emoji.append((emoji, words))
            }
        }
        let suggested = suggestions.map { emoji in
            (emoji: emoji, words: names[emoji] ?? names.first { isSame($0.key, emoji) }?.value ?? "")
        }
        return [(L10n.string("Suggested"), suggested)] + result
    }()

    /// Every emoji, for a search.
    public static let emoji: [(emoji: String, words: String)] = emojiSections.dropFirst().flatMap(\.emoji)

    /// Symbols offered, with the words that find them besides their name.
    public static let symbols: [(name: String, words: String)] = [
        ("cylinder.split.1x2", "database data storage"),
        ("tray.full", "inbox"),
        ("archivebox", "archive storage"),
        ("folder", "files"),
        ("doc.text", "document page file"),
        ("note.text", "notes"),
        ("book", "reading"),
        ("books.vertical", "library reading"),
        ("bookmark", "saved reading"),
        ("text.book.closed", "journal diary"),
        ("character.book.closed", "dictionary language words"),
        ("newspaper", "news articles press"),
        ("magazine", "press"),
        ("scroll", "history"),
        ("list.bullet", "list"),
        ("checklist", "todo tasks"),
        ("checkmark.circle", "done tasks todo"),
        ("list.clipboard", "tasks"),
        ("calendar", "dates agenda events"),
        ("clock", "time"),
        ("hourglass", "time"),
        ("bell", "reminders notifications"),
        ("tag", "labels"),
        ("paperclip", "attachments"),
        ("link", "web url"),
        ("pencil", "writing edit"),
        ("highlighter", "study"),
        ("signature", "contracts"),
        ("lightbulb", "ideas"),
        ("brain", "mind knowledge"),
        ("sparkles", "magic new"),
        ("star", "favorites"),
        ("heart", "love"),
        ("flag", "goals milestones"),
        ("target", "goals focus"),
        ("bolt", "energy"),
        ("flame", "fire hot"),
        ("trophy", "win awards"),
        ("graduationcap", "school study education university"),
        ("backpack", "school"),
        ("briefcase", "work job business"),
        ("building.2", "company office work"),
        ("building.columns", "bank institutions"),
        ("house", "home"),
        ("person", "contacts people"),
        ("person.2", "people team friends"),
        ("person.3", "group team"),
        ("envelope", "mail email"),
        ("phone", "calls"),
        ("bubble.left.and.bubble.right", "chat conversations messages"),
        ("quote.bubble", "quotes citations"),
        ("chart.bar", "stats statistics data"),
        ("chart.pie", "budget stats"),
        ("chart.line.uptrend.xyaxis", "growth finance stocks"),
        ("dollarsign.circle", "money finance"),
        ("eurosign.circle", "money finance"),
        ("banknote", "money cash"),
        ("creditcard", "payments money"),
        ("cart", "shopping groceries"),
        ("bag", "shopping"),
        ("gift", "presents"),
        ("airplane", "travel trips flights"),
        ("car", "driving"),
        ("bicycle", "bike sport"),
        ("tram", "transport train"),
        ("map", "places travel"),
        ("globe", "world web languages"),
        ("mappin.and.ellipse", "places location"),
        ("suitcase", "travel trips"),
        ("tent", "camping outdoors"),
        ("mountain.2", "hiking outdoors nature"),
        ("leaf", "nature plants garden"),
        ("tree", "nature garden"),
        ("sun.max", "weather summer"),
        ("moon", "night sleep"),
        ("cloud", "weather"),
        ("drop", "water"),
        ("pawprint", "pets animals"),
        ("fork.knife", "food recipes restaurants cooking"),
        ("cup.and.saucer", "coffee tea"),
        ("wineglass", "wine drinks"),
        ("carrot", "food vegetables recipes"),
        ("birthday.cake", "birthdays party"),
        ("dumbbell", "workout gym fitness sport"),
        ("figure.run", "running sport fitness"),
        ("heart.text.square", "health medical"),
        ("cross.case", "medical health"),
        ("pills", "medicine health"),
        ("bed.double", "sleep hotels"),
        ("music.note", "music songs"),
        ("headphones", "music podcasts audio"),
        ("mic", "podcasts voice audio"),
        ("guitars", "music instruments"),
        ("film", "movies cinema"),
        ("tv", "series shows"),
        ("popcorn", "movies cinema"),
        ("gamecontroller", "games gaming"),
        ("puzzlepiece", "games"),
        ("theatermasks", "theater"),
        ("camera", "photography photos"),
        ("photo", "images pictures"),
        ("paintbrush", "art painting design"),
        ("paintpalette", "art colors design"),
        ("pencil.and.ruler", "design drawing"),
        ("hammer", "building tools diy"),
        ("wrench.and.screwdriver", "tools repairs"),
        ("gearshape", "settings"),
        ("terminal", "code commands"),
        ("chevron.left.forwardslash.chevron.right", "code programming development"),
        ("laptopcomputer", "computer mac"),
        ("iphone", "phone apps"),
        ("server.rack", "servers hosting"),
        ("externaldrive", "disk backup"),
        ("cube", "3d products"),
        ("shippingbox", "packages delivery orders"),
        ("lock", "secret private"),
        ("key", "passwords"),
        ("atom", "science physics"),
        ("flask", "science chemistry lab"),
        ("function", "math"),
        ("number", "numbers math"),
        ("infinity", "forever"),
        ("crown", "best"),
        ("party.popper", "party celebration events"),
        ("ticket", "events"),
    ]

    /// Whether two emoji are the same, whether or not either asks to be
    /// drawn as a picture.
    public static func isSame(_ emoji: String, _ other: String?) -> Bool {
        guard let other else { return false }
        let picture: Unicode.Scalar = "\u{FE0F}"
        return emoji.unicodeScalars.filter { $0 != picture }.elementsEqual(other.unicodeScalars.filter { $0 != picture })
    }
}
