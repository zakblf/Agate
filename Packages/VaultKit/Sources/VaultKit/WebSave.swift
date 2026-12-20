import CryptoKit
import Foundation

// Save to Agate, the browser extension: the configuration Agate gives it,
// and the pages it sends back in `agate://save` links. Both follow the
// contract in the save-to-agate repository: a change here is a change
// there.

public enum WebSave {
    /// The version of both messages. It changes only when an older Agate
    /// or extension could no longer read them.
    public static let format = 1
    public static let scheme = "agate"
    public static let saveHost = "save"
}

// MARK: Values

/// A value as JSON carries it, in a link or in the configuration.
public enum WebValue: Sendable, Hashable, Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case list([String])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? c.decode(Double.self) {
            self = .number(n)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let l = try? c.decode([WebValue].self) {
            self = .list(l.compactMap(\.text))
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .list(let l): try c.encode(l)
        case .null: try c.encodeNil()
        }
    }

    /// The value as one text: a number as Agate writes it.
    var text: String? {
        switch self {
        case .string(let s): s
        case .number(let n): PropertyValue.format(n)
        case .bool(let b): b ? "true" : "false"
        case .list, .null: nil
        }
    }

    /// A note's value as the extension reads it; nil for one it has no
    /// use for.
    init?(_ value: PropertyValue) {
        switch value {
        case .text(let s): self = .string(s)
        case .number(let n): self = .number(n)
        case .bool(let b): self = .bool(b)
        case .list(let l): self = .list(l)
        case .null, .raw: return nil
        }
    }
}

// MARK: The link

/// A page sent by the extension, as its link carries it.
public struct WebSaveRequest: Sendable, Hashable, Decodable {
    public struct Page: Sendable, Hashable, Codable {
        public var url: String?
        public var title: String?

        public init(url: String? = nil, title: String? = nil) {
            self.url = url
            self.title = title
        }
    }

    public var format: Int
    public var key: String
    /// The vault's id in Agate's list of vaults.
    public var vault: String
    /// Where the base is in the vault, its category included.
    public var base: String
    /// The base's print when the configuration was made.
    public var rev: String?
    /// The template to start from; nil for the base's default.
    public var template: String?
    public var title: String?
    /// Values by field id: only the fields that have one.
    public var fields: [String: WebValue]
    /// The page's text in Markdown; nil when it is not kept.
    public var content: String?
    public var page: Page?
    /// Whether Agate shows the new note.
    public var open: Bool
    /// The number the link gives when the message waits in the clipboard.
    public var ticket: Int?

    public init(
        key: String, vault: String, base: String, rev: String? = nil, template: String? = nil, title: String? = nil,
        fields: [String: WebValue] = [:], content: String? = nil, page: Page? = nil, open: Bool = true, ticket: Int? = nil
    ) {
        self.format = WebSave.format
        self.key = key
        self.vault = vault
        self.base = base
        self.rev = rev
        self.template = template
        self.title = title
        self.fields = fields
        self.content = content
        self.page = page
        self.open = open
        self.ticket = ticket
    }

    private enum CodingKeys: String, CodingKey {
        case format = "agate", key, vault, base, rev, template, title, fields, content, page, open, ticket
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(Int.self, forKey: .format)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        vault = try c.decodeIfPresent(String.self, forKey: .vault) ?? ""
        base = try c.decode(String.self, forKey: .base)
        rev = try c.decodeIfPresent(String.self, forKey: .rev)
        template = try c.decodeIfPresent(String.self, forKey: .template)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        fields = try c.decodeIfPresent([String: WebValue].self, forKey: .fields) ?? [:]
        content = try c.decodeIfPresent(String.self, forKey: .content)
        page = try c.decodeIfPresent(Page.self, forKey: .page)
        open = try c.decodeIfPresent(Bool.self, forKey: .open) ?? true
        ticket = try c.decodeIfPresent(Int.self, forKey: .ticket)
    }
}

public enum WebSaveError: LocalizedError, Equatable {
    /// Not a link Agate can read.
    case unreadable
    /// From an extension newer than this Agate.
    case newerFormat
    /// Without the key Agate gave the extension: from a web page, or an
    /// old configuration.
    case wrongKey
    /// The clipboard no longer holds the page the link points to.
    case clipboardChanged
    case vaultNotFound
    case baseNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable:
            L10n.string("This link can’t be read. Nothing was saved.")
        case .newerFormat:
            L10n.string("This page comes from a newer version of the extension. Update Agate.")
        case .wrongKey:
            L10n.string("A request to save a page was refused: its key doesn’t match. Copy the configuration into the extension again.")
        case .clipboardChanged:
            L10n.string("The page waiting in the clipboard was replaced before Agate could read it. Save it again.")
        case .vaultNotFound:
            L10n.string("Agate can’t find the vault this page was sent to. Copy the configuration into the extension again.")
        case .baseNotFound(let path):
            L10n.string("Agate can’t find the base “\(path)”.")
        }
    }
}

/// Reads the links the extension opens: `agate://save?d=…`, the message
/// in base64url, or `agate://save?clipboard=…` when it was too long for a
/// link and waits in the clipboard.
public enum WebSaveLink {
    public enum Payload: Sendable, Hashable {
        case inline(Data)
        case clipboard(ticket: Int)
    }

    public static func isSaveLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == WebSave.scheme && url.host()?.lowercased() == WebSave.saveHost
    }

    public static func payload(of url: URL) throws -> Payload {
        guard isSaveLink(url), let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            throw WebSaveError.unreadable
        }
        if let text = items.first(where: { $0.name == "d" })?.value {
            guard let data = decodeBase64URL(text) else { throw WebSaveError.unreadable }
            return .inline(data)
        }
        if let text = items.first(where: { $0.name == "clipboard" })?.value, let ticket = Int(text) {
            return .clipboard(ticket: ticket)
        }
        throw WebSaveError.unreadable
    }

    /// The page a link carries; `clipboard` reads the clipboard, only
    /// when the link sends there.
    public static func request(from url: URL, clipboard: () -> String?) throws -> WebSaveRequest {
        switch try payload(of: url) {
        case .inline(let data):
            return try decode(data)
        case .clipboard(let ticket):
            guard let text = clipboard(), let data = text.data(using: .utf8),
                  let request = try? decode(data), request.ticket == ticket
            else { throw WebSaveError.clipboardChanged }
            return request
        }
    }

    public static func decode(_ data: Data) throws -> WebSaveRequest {
        struct Probe: Decodable { var agate: Int? }
        guard let probe = try? JSONDecoder().decode(Probe.self, from: data), let format = probe.agate, format >= 1 else {
            throw WebSaveError.unreadable
        }
        guard format <= WebSave.format else { throw WebSaveError.newerFormat }
        do {
            return try JSONDecoder().decode(WebSaveRequest.self, from: data)
        } catch {
            throw WebSaveError.unreadable
        }
    }

    static func decodeBase64URL(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }

    public static func encodeBase64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: The key

/// The secret the extension sends back with each page, so that a web page
/// cannot make notes: Agate makes it, and gives it in the configuration.
public enum WebExtensionKey {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")

    public static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        return String((0..<32).map { _ in alphabet.randomElement(using: &generator)! })
    }

    /// Compared in the same time whatever the key sent, which tells a
    /// page trying keys nothing.
    public static func matches(_ sent: String, _ key: String) -> Bool {
        let a = Array(sent.utf8), b = Array(key.utf8)
        guard !b.isEmpty, a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in a.indices { difference |= a[index] ^ b[index] }
        return difference == 0
    }
}

// MARK: Saving a page

public struct WebSaveResult: Sendable, Hashable {
    public var url: URL
    /// The note's title: its file's name, or in a locked base the name
    /// sealed with it.
    public var title: String
    /// The extension's configuration predates a change to the base.
    public var isStale: Bool
    /// Fields sent that the base no longer has, left out.
    public var unknownFields: [String]
}

public enum WebSaveImporter {
    /// The base a request names, if the vault has it in clear: not locked,
    /// and inside the vault.
    public static func base(at path: String, in store: VaultStore) -> URL? {
        guard let url = folder(at: path, in: store) else { return nil }
        return store.isBase(url) ? url : nil
    }

    /// The locked base a request names: `Name.lockedbase` where it asks
    /// for `Name`, a base locked since the configuration was made or
    /// picked while it was unlocked. Nil for one the first builds locked,
    /// which has no key of its own.
    public static func lockedBase(at path: String, in store: VaultStore) -> URL? {
        guard let url = folder(at: path, in: store) else { return nil }
        let locked = url.deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + "." + VaultLayout.lockedBaseExtension, isDirectory: true)
        return BaseLock.read(at: locked) != nil ? locked : nil
    }

    /// A base's path as the extension keeps it: its folder's in the vault,
    /// without `.lockedbase`, so that locking a base or removing its lock
    /// changes nothing for the extension.
    public static func path(ofBase url: URL, in store: VaultStore) -> String {
        let path = store.relativePath(of: url)
        let suffix = "." + VaultLayout.lockedBaseExtension
        return path.hasSuffix(suffix) ? String(path.dropLast(suffix.count)) : path
    }

    /// Where a path sent leads in the vault; nil when it would lead out
    /// of it, or to a hidden folder.
    private static func folder(at path: String, in store: VaultStore) -> URL? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0 == "." || $0 == ".." || $0.hasPrefix(".") }) else { return nil }
        return parts.reduce(store.root) { $0.appendingPathComponent($1, isDirectory: true) }
    }

    /// Makes the note: `created`, the template's values, then the values
    /// sent, which win; the template's text, then the page's.
    public static func save(_ request: WebSaveRequest, inBase base: URL, store: VaultStore, now: Date = Date()) throws -> WebSaveResult {
        guard store.isBase(base) else { throw WebSaveError.baseNotFound(request.base) }
        let config = try store.baseConfig(at: base)
        let clean = (try? VaultStore.sanitize(title(of: request))) ?? L10n.untitled
        let url = store.uniqueFileURL(in: base, title: clean, extension: "md")
        let noteTitle = store.title(of: url)
        let (note, unknown) = newNote(for: request, title: noteTitle, config: config, now: now)
        try store.writeNote(note, at: url)
        return WebSaveResult(url: url, title: noteTitle, isStale: isStale(request, config: config, unknown: unknown), unknownFields: unknown)
    }

    /// Makes the note in a locked base, sealed with the base's key from
    /// the start: nothing of it is written in clear. The base's settings
    /// are read with the same key, so another key writes nothing.
    public static func save(
        _ request: WebSaveRequest, inLockedBase base: URL, key: VaultKey, store: VaultStore, now: Date = Date()
    ) throws -> WebSaveResult {
        let locker = Locker(store: store, key: key)
        let config = try locker.header(ofLockedBase: base).config
        let clean = (try? VaultStore.sanitize(title(of: request))) ?? L10n.untitled
        let (note, unknown) = newNote(for: request, title: clean, config: config, now: now)
        let url = locker.newLockedURL(in: base)
        try locker.writeNote(note, title: clean, at: url)
        return WebSaveResult(url: url, title: clean, isStale: isStale(request, config: config, unknown: unknown), unknownFields: unknown)
    }

    /// The note a page makes in a base with these settings, and the
    /// fields sent that the base no longer has.
    private static func newNote(
        for request: WebSaveRequest, title: String, config: BaseConfig, now: Date
    ) -> (note: Note, unknown: [String]) {
        let (properties, unknown) = values(request.fields, for: config.fields)
        var note = VaultStore.newNote(title: title, template: config.template(id: request.template)?.text, properties: properties, now: now)
        note.body = body(template: note.body, content: request.content)
        return (note, unknown)
    }

    /// Whether the extension's configuration predates a change to the base.
    private static func isStale(_ request: WebSaveRequest, config: BaseConfig, unknown: [String]) -> Bool {
        !unknown.isEmpty || request.rev.map { $0 != config.webExtensionRev(templateID: request.template) } == true
    }

    /// The note's title: as sent, else the page's, else its site's.
    static func title(of request: WebSaveRequest) -> String {
        let site = request.page?.url.flatMap { URL(string: $0)?.host() }.map {
            $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0
        }
        for candidate in [request.title, request.page?.title, site] {
            let title = oneLine(candidate ?? "")
            if (try? VaultStore.sanitize(title)) != nil { return title }
        }
        return L10n.untitled
    }

    /// The template's text, then a blank line and the page's.
    static func body(template: String, content: String?) -> String {
        let content = content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { return template }
        var top = template
        while top.last?.isWhitespace == true { top.removeLast() }
        return top.isEmpty ? content + "\n" : top + "\n\n" + content + "\n"
    }

    /// The values sent, in the base's order, each as its field keeps it;
    /// and the ids of those the base no longer has.
    static func values(_ sent: [String: WebValue], for fields: [FieldDefinition]) -> (properties: [Property], unknown: [String]) {
        let known = Set(fields.map(\.id))
        var properties: [Property] = []
        for field in fields {
            guard let sent = sent[field.id], let value = value(sent, for: field) else { continue }
            properties.append(Property(key: field.id, value: value))
        }
        return (properties, sent.keys.filter { !known.contains($0) }.sorted())
    }

    /// A value as a field of its type keeps it; nil when it is empty or
    /// does not fit.
    static func value(_ value: WebValue, for field: FieldDefinition) -> PropertyValue? {
        switch field.type {
        case .text, .select, .url, .image:
            guard let text = value.text.map(oneLine), !text.isEmpty else { return nil }
            return .text(text)
        case .multiSelect:
            let items: [String]
            switch value {
            case .list(let list): items = list
            case .string(let text): items = [text]
            default: items = []
            }
            let clean = items.map(oneLine).filter { !$0.isEmpty }
            return clean.isEmpty ? nil : .list(clean)
        case .number:
            switch value {
            case .number(let n) where n.isFinite: return .number(n)
            case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? .number($0) : nil }
            default: return nil
            }
        case .rating:
            let number: Double?
            switch value {
            case .number(let n): number = n
            case .string(let s): number = Double(s.trimmingCharacters(in: .whitespaces))
            default: number = nil
            }
            guard let number, number.isFinite else { return nil }
            let range = FieldDefinition.starCounts
            let top = Swift.min(Swift.max(field.max ?? 5, range.lowerBound), range.upperBound)
            let stars = Swift.min(Int(number.rounded()), top)
            return stars >= 1 ? .number(Double(stars)) : nil
        case .date:
            guard let text = value.text?.trimmingCharacters(in: .whitespaces), let date = DateParsing.parse(text) else { return nil }
            return .text(DateParsing.dayString(date))
        case .checkbox:
            switch value {
            case .bool(let b): return .bool(b)
            case .string(let s) where s.lowercased() == "true": return .bool(true)
            case .string(let s) where s.lowercased() == "false": return .bool(false)
            default: return nil
            }
        case .link:
            // Points to a note of the vault, which the extension cannot
            // know: never offered to it.
            return nil
        }
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: The configuration

/// What the extension is given: the bases and fields picked in Agate, as
/// JSON copied from Agate and pasted into it.
public struct WebExtensionConfig: Sendable, Hashable, Codable {
    public struct Vault: Sendable, Hashable, Codable {
        public var id: String
        public var name: String
    }

    public struct Field: Sendable, Hashable, Codable {
        public var id: String
        public var name: String
        public var type: FieldType
        public var options: [String]?
        /// The color of each option, by its text: one of the names
        /// `vault.json` keeps (`orange`, `blue`…).
        public var colors: [String: String]?
        public var max: Int?
        /// The template's value for it, shown until another is picked.
        public var `default`: WebValue?
    }

    /// Agate's look when the configuration was made: the extension takes it.
    public struct Look: Sendable, Hashable, Codable {
        /// `auto`, `light` or `dark`.
        public var theme: String
        /// One of Agate's nine accents, by its name in lowercase (`ink`, `apricot`).
        public var accent: String
        /// Boring Mode: the page without the accent's tint.
        public var boring: Bool

        public init(theme: String, accent: String, boring: Bool) {
            self.theme = theme
            self.accent = accent
            self.boring = boring
        }
    }

    public struct Base: Sendable, Hashable, Codable {
        public var path: String
        public var name: String
        /// An emoji; nil for one of Apple's symbols, which a browser
        /// cannot draw.
        public var icon: String?
        public var color: String?
        public var rev: String
        public var content: Bool
        public var template: String?
        public var fields: [Field]
    }

    /// What is picked for a base in Agate's window.
    public struct Choice: Sendable, Hashable {
        public var path: String
        public var name: String
        public var config: BaseConfig
        /// The fields to give, in any order: they keep the base's.
        public var fieldIDs: Set<String>
        public var content: Bool
        public var templateID: String?

        public init(path: String, name: String, config: BaseConfig, fieldIDs: Set<String>, content: Bool = true, templateID: String? = nil) {
            self.path = path
            self.name = name
            self.config = config
            self.fieldIDs = fieldIDs
            self.content = content
            self.templateID = templateID
        }
    }

    public var agate: Int
    public var key: String
    public var vault: Vault
    public var made: String
    public var look: Look?
    public var bases: [Base]

    /// `colorOf` gives the color a Select or Tags value shows in, by the
    /// name `vault.json` keeps; nil for none.
    public init(
        key: String, vaultID: String, vaultName: String, choices: [Choice], look: Look? = nil,
        colorOf: (String) -> String? = { _ in nil }, now: Date = Date()
    ) {
        agate = WebSave.format
        self.key = key
        vault = Vault(id: vaultID, name: vaultName)
        made = DateParsing.format(now)
        self.look = look
        bases = choices.map { choice in
            let template = choice.config.template(id: choice.templateID)
            let defaults = NoteTemplate.defaults(of: template?.text)
            let fields = choice.config.fields.filter { choice.fieldIDs.contains($0.id) && $0.type != .link }.map { field in
                let options = field.type == .select || field.type == .multiSelect ? (field.options ?? []) : nil
                let colors = options?.reduce(into: [String: String]()) { colors, option in colors[option] = colorOf(option) }
                return Field(
                    id: field.id, name: field.name, type: field.type, options: options,
                    colors: colors?.isEmpty == false ? colors : nil,
                    max: field.type == .rating ? (field.max ?? 5) : nil,
                    default: defaults[field.id].flatMap { WebValue($0) })
            }
            return Base(
                path: choice.path, name: choice.name, icon: choice.config.icon.flatMap(Self.emoji), color: choice.config.color,
                rev: choice.config.webExtensionRev(templateID: choice.templateID), content: choice.content,
                template: template?.id, fields: fields)
        }
    }

    /// The text to copy: indented, accents and slashes as they are.
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// An icon the extension can show: an emoji, not a symbol's name.
    static func emoji(_ icon: String) -> String? {
        let icon = icon.trimmingCharacters(in: .whitespaces)
        guard !icon.isEmpty, !icon.unicodeScalars.contains(where: \.isASCII) else { return nil }
        return icon
    }
}

extension BaseConfig {
    /// A short print of what the extension knows of this base: its fields
    /// and the template it saves with. It changes when they do, which
    /// tells Agate a configuration is out of date. Whether a field shows
    /// in notes is not part of it.
    public func webExtensionRev(templateID: String?) -> String {
        var text = ""
        for field in fields {
            let parts = [field.id, field.name, field.type.rawValue, (field.options ?? []).joined(separator: "\u{1F}"), field.max.map(String.init) ?? ""]
            text += parts.joined(separator: "\u{1E}") + "\n"
        }
        text += "\u{1D}" + (template(id: templateID)?.text ?? "")
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.prefix(3).map { String(format: "%02x", $0) }.joined()
    }
}
