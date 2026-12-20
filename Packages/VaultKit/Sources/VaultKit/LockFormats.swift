import Foundation

// How notes, files and bases are locked one by one. Each has a key of its
// own, kept next to it sealed with the vault key: unlocking one asks for
// the vault key (Touch ID), opens that key, and keeps only it in memory,
// so the other notes and bases stay locked. What a locked item shows in
// the sidebar and the views stays in clear: a note's title, properties
// and cover, a file's name, a base's name, icon and color. Its text, its
// other images, its bytes or its notes are sealed.

/// The key of one locked note, file or base, sealed with the vault key.
public struct WrappedKey: Sendable, Hashable, Codable {
    /// Names the key, so the app knows what one unlock opens.
    public var id: String
    /// The key, sealed with the vault key, in Base64.
    public var sealed: String

    /// A new random key for an item, and its sealed form.
    static func make(with vaultKey: VaultKey) throws -> (wrapped: WrappedKey, key: VaultKey) {
        let key = VaultKey()
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        return (WrappedKey(id: id, sealed: try vaultKey.seal(key.data).base64EncodedString()), key)
    }

    /// The key itself, opened with the vault key.
    public func open(with vaultKey: VaultKey) throws -> VaultKey {
        guard let data = Data(base64Encoded: sealed) else { throw LockError.damaged(id) }
        return try VaultKey(data: vaultKey.unseal(data, name: id))
    }
}

/// The keys of the notes, files and bases unlocked now, by the id of their
/// wrapped key. Empty while everything is locked.
public struct Keyring: Sendable, Equatable {
    private var keys: [String: VaultKey] = [:]

    public init() {}

    public var isEmpty: Bool { keys.isEmpty }
    public var ids: Set<String> { Set(keys.keys) }
    var all: [VaultKey] { Array(keys.values) }

    public func key(for id: String?) -> VaultKey? {
        id.flatMap { keys[$0] }
    }

    public func contains(_ id: String?) -> Bool {
        key(for: id) != nil
    }

    public mutating func insert(_ key: VaultKey, for id: String) {
        keys[id] = key
    }

    public mutating func remove(_ id: String) {
        keys[id] = nil
    }
}

// MARK: Notes

/// A locked note's text, sealed with the note's own key, in place of its
/// text in its Markdown file. The file keeps the note's title as its name,
/// and its properties and cover in clear, so views list, sort and filter
/// it while it is locked.
///
///     ```agate-locked
///     id: 6f1c…
///     key: <the note's key, sealed with the vault key>
///     <the text, sealed with the note's key, over several lines>
///     ```
public struct LockedBody: Sendable, Hashable {
    public var key: WrappedKey
    /// The sealed text, in Base64.
    var sealed: String

    static let fence = "```agate-locked"
    static let lineLength = 76

    /// What is sealed: the text, and the images only it shows, each sealed
    /// in a file of its own in `.assets/` with the same key (keys are the
    /// paths the text uses, values the sealed files' paths).
    struct Content: Codable, Sendable {
        var body: String
        var attachments: [String: String]?
    }

    /// The sealed text in a note's body; nil when the body is in clear.
    public init?(body: String) {
        let start = body.drop { $0.isWhitespace }
        guard start.hasPrefix(Self.fence) else { return nil }
        let lines = start.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 5, lines[0] == Self.fence, lines[lines.count - 1] == "```",
              lines[1].hasPrefix("id: "), lines[2].hasPrefix("key: ")
        else { return nil }
        key = WrappedKey(id: String(lines[1].dropFirst(4)), sealed: String(lines[2].dropFirst(5)))
        sealed = lines[3..<(lines.count - 1)].joined()
    }

    init(key: WrappedKey, sealed: String) {
        self.key = key
        self.sealed = sealed
    }

    /// The note's body as written in its file.
    public var text: String {
        var lines = [Self.fence, "id: \(key.id)", "key: \(key.sealed)"]
        var rest = sealed[...]
        while !rest.isEmpty {
            lines.append(String(rest.prefix(Self.lineLength)))
            rest = rest.dropFirst(Self.lineLength)
        }
        lines.append("```")
        return lines.joined(separator: "\n") + "\n"
    }

    static func seal(_ content: Content, key: VaultKey, wrapped: WrappedKey) throws -> LockedBody {
        let data = try key.seal(JSONEncoder().encode(content))
        return LockedBody(key: wrapped, sealed: data.base64EncodedString())
    }

    func open(with key: VaultKey) throws -> Content {
        guard let data = Data(base64Encoded: sealed) else { throw LockError.damaged(self.key.id) }
        let opened = try key.unseal(data, name: self.key.id)
        guard let content = try? JSONDecoder().decode(Content.self, from: opened) else {
            throw LockError.damaged(self.key.id)
        }
        return content
    }
}

extension Note {
    /// The sealed text of a locked note; nil when its text is in clear.
    public var lockedBody: LockedBody? { LockedBody(body: body) }

    /// The note with its text in clear, from the keys unlocked; nil when
    /// its key is not among them. A note in clear comes back as it is.
    public func opened(with keyring: Keyring) throws -> Note? {
        guard let locked = lockedBody else { return self }
        guard let key = keyring.key(for: locked.key.id) else { return nil }
        var note = self
        note.body = try locked.open(with: key).body
        return note
    }

    /// The note with its text sealed again with the key of `locked`, the
    /// images it kept sealed staying as they are.
    func sealed(as locked: LockedBody, key: VaultKey) throws -> Note {
        let attachments = try locked.open(with: key).attachments
        var note = self
        note.body = try LockedBody.seal(.init(body: body, attachments: attachments), key: key, wrapped: locked.key).text
        return note
    }
}

// MARK: Files

/// A PDF or image locked on its own: `Name.pdf.locked`, holding its key
/// (sealed with the vault key), then its name and bytes sealed with that
/// key. Its name stays in clear, as a note's title does.
enum LockedFile {
    static let magic = Data("GYRLOCK2".utf8)

    /// The wrapped key at the start of a locked file; nil for a file
    /// sealed with the vault key, as the first builds did.
    static func key(of url: URL) throws -> WrappedKey? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let start = try handle.read(upToCount: magic.count + 4), start.count == magic.count + 4,
              start.prefix(magic.count) == magic
        else { return nil }
        let length = start.suffix(4).reduce(0) { $0 << 8 | Int($1) }
        guard length > 0, length < 64 * 1024, let header = try handle.read(upToCount: length), header.count == length else {
            throw LockError.damaged(url.lastPathComponent)
        }
        return try JSONDecoder().decode(WrappedKey.self, from: header)
    }

    /// The sealed part of a locked file, after its key.
    static func sealedPart(of data: Data, name: String) throws -> Data {
        guard data.count > magic.count + 4, data.prefix(magic.count) == magic else { throw LockError.damaged(name) }
        let length = data.dropFirst(magic.count).prefix(4).reduce(0) { $0 << 8 | Int($1) }
        let start = magic.count + 4 + length
        guard data.count > start else { throw LockError.damaged(name) }
        return Data(data.dropFirst(start))
    }

    static func make(key: WrappedKey, sealed: Data) throws -> Data {
        let header = try JSONEncoder().encode(key)
        let count = UInt32(header.count)
        let length = Data([UInt8(count >> 24 & 0xff), UInt8(count >> 16 & 0xff), UInt8(count >> 8 & 0xff), UInt8(count & 0xff)])
        return magic + length + header + sealed
    }

    /// Whether a locked file's name tells what it is, `Name.pdf.locked`,
    /// rather than being random, as the first builds made it.
    static func hasClearName(_ url: URL) -> Bool {
        ItemKind(fileExtension: url.deletingPathExtension().pathExtension).map { $0 != .note && $0 != .locked } ?? false
    }
}

// MARK: Bases

/// What a locked base shows while it is locked, in clear in its folder's
/// `lock.json`: its icon and color (its name is its folder's), and its key,
/// sealed with the vault key. Its settings, notes and files are sealed with
/// that key.
public struct BaseLock: Sendable, Hashable, Codable {
    public var version = 2
    public var key: WrappedKey
    public var icon: String?
    public var color: String?

    static let fileName = "lock.json"

    /// The lock of a locked base's folder; nil for one locked by the first
    /// builds, which keep all of it sealed with the vault key.
    public static func read(at folder: URL) -> BaseLock? {
        guard let data = try? FileIO.read(folder.appendingPathComponent(fileName)) else { return nil }
        return try? JSONDecoder().decode(BaseLock.self, from: data)
    }

    func write(to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileIO.write(encoder.encode(self), to: folder.appendingPathComponent(Self.fileName))
    }

    /// A locked base's name: its folder's, without `.lockedbase`.
    public static func name(of folder: URL) -> String {
        folder.deletingPathExtension().lastPathComponent
    }
}
