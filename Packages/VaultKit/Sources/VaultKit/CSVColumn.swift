import Foundation

/// A column of a CSV file, and what it becomes in the notes.
public struct CSVColumn: Sendable, Hashable, Identifiable {
    /// What a column becomes.
    public enum Target: Sendable, Hashable {
        case title
        /// The text of the note.
        case content
        /// The day the note was made, its `created` property.
        case created
        /// A field of the base, one it has or a new one.
        case field(FieldDefinition)
        /// Not imported.
        case skipped
    }

    /// Its place in the file.
    public let id: Int
    public let name: String
    /// Its first value, on one line.
    public let example: String
    public var target: Target
    /// How its values are written.
    public var writing: CSVWriting

    /// The columns of a file, each with what it most likely becomes: a
    /// field of `config` with its name, for a file added to a base, or a
    /// new field of the type its values look like.
    public static func columns(of file: CSVFile, for config: BaseConfig? = nil) -> [CSVColumn] {
        let all = file.columns.indices.map { file.values(of: $0) }
        let title = titleColumn(of: file, values: all)
        let content = contentColumn(of: file, values: all, title: title)
        var fields = config ?? BaseConfig(fields: [], views: [])
        var used: Set<String> = []
        return file.columns.indices.map { index in
            let name = file.columns[index]
            let writing = CSVWriting(of: all[index], separator: file.separator)
            let target: Target
            if index == title {
                target = .title
            } else if index == content {
                target = .content
            } else if createdNames.contains(plain(name)), all[index].contains(where: { writing.value(of: $0, as: .date) != nil }) {
                target = .created
            } else if let field = config?.fields.first(where: { [$0.id, $0.name].map(plain).contains(plain(name)) }),
                      used.insert(field.id).inserted {
                target = .field(field)
            } else if all[index].allSatisfy(CSVFile.isBlank) {
                target = .skipped
            } else if let field = newField(named: name, values: all[index], writing: writing, in: fields) {
                fields.fields.append(field)
                target = .field(field)
            } else {
                target = .skipped
            }
            let example = all[index].first { !CSVFile.isBlank($0) } ?? ""
            return CSVColumn(
                id: index, name: name,
                example: String(example.prefix(200)).split(whereSeparator: \.isWhitespace).joined(separator: " "),
                target: target, writing: writing)
        }
    }

    /// A field for the values of a column, with a name and an id `config`
    /// has not; of the type they look like, or of `type`.
    public static func newField(
        named name: String, values: [String], writing: CSVWriting, type: FieldType? = nil, in config: BaseConfig
    ) -> FieldDefinition? {
        let texts = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let type = type ?? likelyType(of: texts, named: name, writing: writing)
        var options: [String] = []
        if type == .select || type == .multiSelect {
            var seen: Set<String> = []
            let all = type == .select ? texts : texts.flatMap { writing.list($0) }
            options = Array(all.filter { seen.insert($0).inserted }.prefix(100))
        }
        var field = config.newField(named: name, type: type, options: options)
        if type == .rating {
            let isOverFive = texts.contains { (writing.value(of: $0, as: .rating)?.numberValue ?? 0) > 5 }
            field?.max = writing.stars ?? (isOverFive ? 10 : 5)
        }
        return field
    }

    // MARK: Guesses

    /// A name to compare: no accent, no capital, letters and digits alone.
    private static func plain(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    private static let titleNames = ["title", "titre", "name", "nom", "subject", "sujet"]
    private static let createdNames = ["created", "createdtime", "createdat", "datedecreation", "creele"]
    private static let contentNames = ["content", "contenu", "body", "text", "texte"]

    /// The column named as a title; else the first where every line has a
    /// short value and hardly two the same; else the first.
    private static func titleColumn(of file: CSVFile, values: [[String]]) -> Int {
        let names = file.columns.map(plain)
        func canBeTitle(_ index: Int) -> Bool {
            let texts = values[index]
            return Set(texts).count * 10 >= texts.count * 9 && texts.allSatisfy {
                !CSVFile.isBlank($0) && $0.count <= 200 && !$0.hasPrefix("http")
                    && !($0.first?.isNumber ?? false && $0.allSatisfy { !$0.isLetter })
            }
        }
        for name in titleNames {
            if let index = names.firstIndex(of: name) { return index }
        }
        return names.indices.first(where: canBeTitle) ?? 0
    }

    /// The column named as a text, or else the longest of those that hold
    /// paragraphs; nil when none does.
    private static func contentColumn(of file: CSVFile, values: [[String]], title: Int) -> Int? {
        let others = file.columns.indices.filter { $0 != title }
        if let named = others.first(where: { contentNames.contains(plain(file.columns[$0])) }) { return named }
        return others
            .filter { values[$0].contains { $0.count > 200 || $0.contains(where: \.isNewline) } }
            .max { lhs, rhs in
                values[lhs].reduce(0) { $0 + $1.utf8.count } < values[rhs].reduce(0) { $0 + $1.utf8.count }
            }
    }

    /// The type `texts`, none of them blank, look like.
    private static func likelyType(of texts: [String], named name: String, writing: CSVWriting) -> FieldType {
        guard !texts.isEmpty else { return .text }
        func all(_ type: FieldType) -> Bool { texts.allSatisfy { writing.value(of: $0, as: type) != nil } }
        let name = plain(name)
        if all(.checkbox) { return .checkbox }
        if writing.stars != nil { return .rating }
        if all(.number) {
            let isMark = ["rating", "stars", "etoiles", "note"].contains(name)
            // Half a star can't be drawn.
            let isWhole = texts.allSatisfy { writing.value(of: $0, as: .number)?.numberValue.map { $0 == $0.rounded() } ?? false }
            return isMark && isWhole && all(.rating) ? .rating : .number
        }
        if all(.date) { return .date }
        if name == "tags" || writing.listMark != nil { return .multiSelect }
        // The rest as in the notes of an imported folder.
        return VaultImporter.field(for: name, values: texts.map { .text($0) }).type
    }
}

/// How a column writes its values, found from all of them.
public struct CSVWriting: Sendable, Hashable {
    /// Whether 03/04 is 3 April, not March 4.
    public var isDayFirst: Bool
    /// Whether no date of the column says so: it is then up to the reader.
    public let isDayFirstUnsure: Bool
    /// Whether 1,234 is a little more than one, not over a thousand.
    let isDecimalComma: Bool
    /// What stands between the values of a list; nil for no list.
    let listMark: Character?
    /// The most stars of a rating written 4/5 or ★★★★; nil for no rating.
    let stars: Int?

    /// `isDayFirst` is the reader's own habit, when the dates don't tell.
    init(of values: [String], separator: Character, isDayFirst: Bool = CSVWriting.readerWritesDayFirst) {
        let texts = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        let days = texts.compactMap(Self.dayAndMonth)
        let saysDayFirst = days.contains { $0.0 > 12 }, saysMonthFirst = days.contains { $0.1 > 12 }
        self.isDayFirst = saysDayFirst || (isDayFirst && !saysMonthFirst)
        isDayFirstUnsure = !saysDayFirst && !saysMonthFirst && days.contains { $0.0 != $0.1 }

        // The last mark of a number, when not before three digits, is its
        // decimals'.
        func decimals(_ text: String) -> Character? {
            guard text.contains(where: \.isNumber), let last = text.lastIndex(where: { $0 == "," || $0 == "." }) else { return nil }
            let mark = text[last]
            let hasBoth = text.contains(",") && text.contains(".")
            return hasBoth || text.distance(from: last, to: text.endIndex) != 4 ? mark : nil
        }
        let marks = texts.compactMap(decimals)
        isDecimalComma = marks.isEmpty ? separator == ";" : marks.contains(",") && !marks.contains(".")

        listMark = Self.listMarks.first { Self.isList(texts, mark: $0) }

        let ratings = texts.map(Self.rating)
        if !texts.isEmpty, ratings.allSatisfy({ $0 != nil }) {
            let most = ratings.compactMap { $0.map { $0.most ?? $0.given } }.max() ?? 5
            let isSame = Set(ratings.compactMap { $0?.most }).count <= 1
            stars = isSame && FieldDefinition.starCounts.contains(most) ? (most <= 5 ? 5 : 10) : nil
        } else {
            stars = nil
        }
    }

    /// Whether the reader's region puts the day before the month.
    public static var readerWritesDayFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current) ?? "dM"
        guard let day = format.firstIndex(of: "d"), let month = format.firstIndex(of: "M") else { return true }
        return day < month
    }

    // MARK: Values

    /// A value as a note keeps it for a field of this type; nil when it
    /// can't be read as one, or is blank.
    public func value(of text: String, as type: FieldType) -> PropertyValue? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        switch type {
        case .text, .select, .url, .image, .link: return .text(text)
        case .number: return number(text).map { .number($0) }
        case .rating:
            let stars = Self.rating(text).map { Double($0.given) } ?? number(text)
            return stars.flatMap { (0...Double(FieldDefinition.starCounts.upperBound)).contains($0) ? .number($0) : nil }
        case .date: return date(text).map { .text($0) }
        case .multiSelect: return .list(list(text))
        case .checkbox:
            let word = Self.withoutStyle(text).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            if Self.yes.contains(word) { return .bool(true) }
            return Self.no.contains(word) ? .bool(false) : nil
        }
    }

    private static let yes: Set<String> = ["true", "yes", "oui", "vrai", "x", "✓", "✔", "✅", "☑"]
    private static let no: Set<String> = ["false", "no", "non", "faux", "✗", "✘", "❌", "☐"]

    // MARK: Lists

    private static let listMarks: [Character] = [";", "|", ","]

    func list(_ text: String) -> [String] {
        // One made a list by the reader has a mark too, most likely.
        let mark = listMark ?? Self.listMarks.first { text.contains($0) } ?? ","
        var seen: Set<String> = []
        return text.split(separator: mark)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Whether the texts are lists of a few short words that come back. As
    /// many words in each would rather be “Paris, France”, longer ones a
    /// sentence, and words found nowhere else a name as “O’Brien, Flann”.
    private static func isList(_ texts: [String], mark: Character) -> Bool {
        guard texts.contains(where: { $0.contains(mark) }) else { return false }
        let lists = texts.map { $0.split(separator: mark).map { $0.trimmingCharacters(in: .whitespaces) } }
        let words = lists.flatMap(\.self)
        return words.allSatisfy { !$0.isEmpty && $0.count <= 30 }
            && (mark != "," || Set(lists.map(\.count)).count > 1 && comeBack(lists)
                && words.reduce(0) { $0 + $1.split(separator: " ").count } <= words.count * 2)
    }

    /// Whether at least half of the different lists of several words share
    /// one with another list.
    private static func comeBack(_ lists: [[String]]) -> Bool {
        let different = Set(lists)
        var uses: [String: Int] = [:]
        for word in different.lazy.flatMap({ Set($0) }) { uses[word, default: 0] += 1 }
        let several = different.filter { $0.count > 1 }
        return several.count { $0.contains { uses[$0, default: 0] > 1 } } * 2 >= several.count
    }

    // MARK: Numbers

    /// `12,50`, `1 234.5`, `1.234,50`. A number a note would not keep whole,
    /// such as 0612, or a code of over ten digits is a text.
    private func number(_ text: String) -> Double? {
        let digits = text.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" }
        let decimal: Character = isDecimalComma ? "," : ".", thousands: Character = isDecimalComma ? "." : ","
        let parts = digits.split(separator: decimal, omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        let groups = parts[0].split(separator: thousands, omittingEmptySubsequences: false)
        guard groups.count == 1 || groups.dropFirst().allSatisfy({ $0.count == 3 }), !parts.dropFirst().contains(where: { $0.contains(thousands) })
        else { return nil }
        let whole = groups.joined()
        guard whole.count { $0.isNumber } <= 10 else { return nil }
        return NoteCodec.number(parts.count == 2 ? whole + "." + String(parts[1]) : whole)
    }

    // MARK: Ratings

    /// A symbol without the mark that asks for its emoji: ⭐ and ⭐️ are one.
    private static func withoutStyle(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\u{FE0F}" }))
    }

    /// The stars given, and out of how many when it says so: `4/5`, `★★★☆☆`.
    private static func rating(_ text: String) -> (given: Int, most: Int?)? {
        let text = withoutStyle(text).filter { !$0.isWhitespace }
        let parts = text.split(separator: "/")
        if parts.count == 2, let given = Int(parts[0]), let most = Int(parts[1]) {
            return [5, 10].contains(most) && (0...most).contains(given) ? (given, most) : nil
        }
        let full = text.count { "★⭐🌟".contains($0) }, empty = text.count { $0 == "☆" }
        guard !text.isEmpty, full + empty == text.count else { return nil }
        return (full, empty > 0 ? full + empty : nil)
    }

    // MARK: Dates

    /// The two first numbers of `03/04/2026`, whose order is the region's.
    private static func dayAndMonth(_ text: String) -> (Int, Int)? {
        let parts = text.prefix { !$0.isWhitespace }.split(omittingEmptySubsequences: false) { "/.-".contains($0) }
        guard parts.count == 3, parts[0].count <= 2, let first = Int(parts[0]), let second = Int(parts[1]), Int(parts[2]) != nil
        else { return nil }
        return (first, second)
    }

    /// A date as a note writes it: a day, or a time with its zone, here the
    /// reader's. As it is when a note could hold it so.
    private func date(_ text: String) -> String? {
        if Self.isWritten(text) { return text }
        var words = Self.withoutTimeMark(text).split { $0.isWhitespace || $0 == "," }.map(String.init)
            .filter { !["at", "à"].contains($0) }
        guard let first = words.first else { return nil }

        var day: Int?, month: Int?, year: Int?
        let parts = first.split(omittingEmptySubsequences: false) { "/.-".contains($0) }.map { Int($0) }
        if parts.count == 3, let a = parts[0], let b = parts[1], let c = parts[2] {
            words.removeFirst()
            if a > 31 {
                year = a
                month = b
                day = c
            } else {
                day = isDayFirst ? a : b
                month = isDayFirst ? b : a
                year = c
            }
        } else if words.count >= 3 {
            // 14 March 2026, March 14 2026, 1er mars 2026.
            let three = words.prefix(3)
            words.removeFirst(3)
            guard let named = three.firstIndex(where: { Self.month($0) != nil }), named < 2 else { return nil }
            month = Self.month(three[named])
            day = Int(three[1 - named].prefix { $0.isNumber })
            year = Int(three[2])
        }
        guard var year, let month, let day else { return nil }
        if year < 100 { year += year < 70 ? 2000 : 1900 }
        guard (1000...9999).contains(year) else { return nil }
        let written = String(format: "%04d-%02d-%02d", year, month, day)
        guard let start = DateParsing.parse(written) else { return nil }
        if words.isEmpty { return written }

        guard let time = Self.time(words) else { return nil }
        if time == (0, 0, 0) { return written }
        guard let moment = Calendar(identifier: .gregorian).date(
            bySettingHour: time.0, minute: time.1, second: time.2, of: start) else { return nil }
        return moment.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: .current))
    }

    /// Whether a date is in one of the shapes notes use, with its zone when
    /// it has a time: `DateParsing.parse` reads `2026-03-14 18:30` too, but
    /// as the day alone.
    private static func isWritten(_ text: String) -> Bool {
        DateParsing.fastParse(text) != nil
            || (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) != nil
    }

    /// `2026-03-14T18:30` with a space for its T.
    private static func withoutTimeMark(_ text: String) -> String {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        guard halves.count == 2, halves[0].last?.isNumber == true, halves[1].first?.isNumber == true else { return text }
        return halves.joined(separator: " ")
    }

    /// `18:30`, `18:30:05`, `6:30 PM`.
    private static func time(_ words: [String]) -> (Int, Int, Int)? {
        let parts = words[0].split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard words.count <= 2, (2...3).contains(parts.count), var hour = parts[0], let minute = parts[1],
              let second = parts.count == 3 ? parts[2] : 0 else { return nil }
        if words.count == 2 {
            guard (1...12).contains(hour) else { return nil }
            switch words[1].uppercased() {
            case "AM": hour %= 12
            case "PM": hour = hour % 12 + 12
            default: return nil
            }
        }
        return (0..<24).contains(hour) && (0..<60).contains(minute) && (0..<60).contains(second) ? (hour, minute, second) : nil
    }

    /// A month by its name or its short name, in English or French.
    private static func month(_ word: String) -> Int? {
        months[word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter(\.isLetter)]
    }

    private static let months: [String: Int] = {
        let names = [
            "january jan janvier janv", "february feb fevrier fevr fev", "march mar mars", "april apr avril avr",
            "may mai", "june jun juin", "july jul juillet juil", "august aug aout", "september sep sept septembre",
            "october oct octobre", "november nov novembre", "december dec decembre",
        ]
        var months: [String: Int] = [:]
        for (index, line) in names.enumerated() {
            for name in line.split(separator: " ") { months[String(name)] = index + 1 }
        }
        return months
    }()
}
