import Foundation

/// A CSV file read whole: the names of its columns, from its first line,
/// and its other lines, every value as the text it is.
public struct CSVFile: Sendable, Hashable {
    /// Never blank, and no two the same.
    public let columns: [String]
    /// The lines with something in them, each with a value for every column.
    public let rows: [[String]]
    /// What stands between two values, found from the file: a comma, a
    /// semicolon (Excel, where the comma is for decimals) or a tab.
    public let separator: Character

    public init(_ data: Data) throws {
        var text = Self.text(of: data)
        var separator: UInt8?
        // Excel's own first line, which only names the separator.
        if text.prefix(4).lowercased() == "sep=", let mark = text.utf8.dropFirst(4).first, Self.separators.contains(mark) {
            separator = mark
            text = String(text.drop { !$0.isNewline }.dropFirst())
        }
        let bytes = Array(text.utf8)
        let mark = try separator ?? Self.separator(of: bytes)
        let records = try Self.records(of: bytes, separator: mark)
        guard let first = records.first else { throw VaultError.emptyCSV }

        // Lines often end with separators and nothing after them: a column
        // is there when it has a name, or a value somewhere.
        func width(_ record: [String]) -> Int {
            (record.lastIndex { !Self.isBlank($0) } ?? -1) + 1
        }
        let count = records.reduce(0) { max($0, width($1)) }
        var taken: Set<String> = []
        columns = (0..<count).map { index in
            let name = index < first.count ? first[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let free = VaultStore.freeName(name.isEmpty ? L10n.string("Column \(index + 1)") : name) {
                taken.contains($0.lowercased())
            }
            taken.insert(free.lowercased())
            return free
        }
        rows = records.dropFirst().map { record in
            (0..<count).map { $0 < record.count ? record[$0] : "" }
        }
        self.separator = Character(Unicode.Scalar(mark))
    }

    /// The values of a column, in the order of the lines.
    public func values(of column: Int) -> [String] {
        rows.map { $0[column] }
    }

    static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    // MARK: Text

    /// UTF-8 or UTF-16, as the file says or as it reads; else the text of
    /// an older Excel on Windows, where é is a single byte.
    private static func text(of data: Data) -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]), let text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) { return text }
        if data.starts(with: [0xFE, 0xFF]), let text = String(data: data.dropFirst(2), encoding: .utf16BigEndian) { return text }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? String(decoding: data, as: UTF8.self)
    }

    // MARK: Lines and values

    private static let comma: UInt8 = 44, semicolon: UInt8 = 59, tab: UInt8 = 9
    private static let separators = [comma, semicolon, tab]
    private static let quote: UInt8 = 34, newline: UInt8 = 10, carriageReturn: UInt8 = 13

    /// The one that cuts the first lines into as many values as the first
    /// of them; of two that do, the one that makes the most columns.
    private static func separator(of bytes: [UInt8]) throws -> UInt8 {
        var best = (mark: comma, alike: 0, width: 1)
        for mark in separators {
            let records = try records(of: bytes, separator: mark, limit: 20)
            guard let width = records.first?.count, width > 1 else { continue }
            let alike = records.count { $0.count == width }
            if (alike, width) > (best.alike, best.width) { best = (mark, alike, width) }
        }
        return best.mark
    }

    /// The file's lines cut into values, those with nothing in them left
    /// out. A value in quotes can hold separators, new lines, and quotes
    /// written twice (RFC 4180).
    private static func records(of bytes: [UInt8], separator: UInt8, limit: Int = .max) throws -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var value: [UInt8] = []
        var isQuoted = false
        var index = 0

        func endValue() {
            record.append(String(decoding: value, as: UTF8.self))
            value.removeAll(keepingCapacity: true)
        }
        func endRecord() {
            endValue()
            if !record.allSatisfy(isBlank) { records.append(record) }
            record.removeAll(keepingCapacity: true)
        }

        while index < bytes.count, records.count < limit {
            let byte = bytes[index]
            index += 1
            if isQuoted {
                if byte != quote {
                    value.append(byte)
                } else if index < bytes.count, bytes[index] == quote {
                    value.append(quote)
                    index += 1
                } else {
                    isQuoted = false
                }
                continue
            }
            switch byte {
            case quote where value.isEmpty:
                isQuoted = true
            case separator:
                endValue()
            case newline, carriageReturn:
                if byte == carriageReturn, index < bytes.count, bytes[index] == newline { index += 1 }
                endRecord()
                if records.count.isMultiple(of: 1000) { try Task.checkCancellation() }
            default:
                value.append(byte)
            }
        }
        if records.count < limit, !record.isEmpty || !value.isEmpty { endRecord() }
        return records
    }
}
