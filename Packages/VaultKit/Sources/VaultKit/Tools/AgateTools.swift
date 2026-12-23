import CryptoKit
import Foundation

/// What an AI can do in a vault, as tools: the same ones whether it comes
/// through `agate-mcp` or the app's chat. Each takes its arguments and
/// gives its result as JSON, and goes through the same code as the app,
/// so the AI sees the vault as Agate does: the bases' views, their
/// filters and sorts, the values by field.
///
/// What is locked stays locked: a locked note shows its values but not
/// its text, a locked base nothing but its name.
///
/// The format the tools read is described in `docs/format`.
public struct AgateTools: Sendable {
    public let store: VaultStore
    public let index: SearchIndex
    /// Whether each call brings the index in line with the files first.
    /// The app keeps its index current itself; `agate-mcp` has nobody
    /// else to, while the app or another device changes the files.
    public var refreshesIndex: Bool
    /// Where the note on disk is kept before a tool changes it, so the
    /// person can put it back from the note's history. The app's; nil for
    /// `agate-mcp`, which can't reach it.
    public var history: NoteHistory?

    public init(store: VaultStore, index: SearchIndex, refreshesIndex: Bool = true, history: NoteHistory? = nil) {
        self.store = store
        self.index = index
        self.refreshesIndex = refreshesIndex
        self.history = history
    }

    /// Where the format of a vault is described, for an AI that wants more
    /// than the tools say.
    public static let formatDocs = "https://github.com/zakblf/Agate/tree/main/docs/format"

    /// Every tool, in the order an AI should meet them.
    public static let definitions: [ToolDefinition] = readDefinitions + writeDefinitions + baseDefinitions

    public static func definition(named name: String) -> ToolDefinition? {
        definitions.first { $0.name == name }
    }

    /// Runs the tool `name` with `arguments`, a JSON object. Throws
    /// `ToolError` for what the caller asked wrong, in words an AI can act
    /// on; other errors are the disk's.
    public func call(_ name: String, arguments: ToolValue = .object([:])) throws -> ToolValue {
        guard let definition = Self.definition(named: name) else {
            throw ToolError.unknownTool(name, known: Self.definitions.map(\.name))
        }
        let arguments = try ToolArguments(arguments, for: definition)
        switch name {
        case "vault_overview": return try vaultOverview()
        case "get_base": return try getBase(arguments)
        case "search_notes": return try searchNotes(arguments)
        case "read_note": return try readNote(arguments)
        case "query_view": return try queryView(arguments)
        case "backlinks": return try backlinks(arguments)
        case "list_tags": return try listTags(arguments)
        case "create_note": return try createNote(arguments)
        case "update_note": return try updateNote(arguments)
        case "rename_note": return try renameNote(arguments)
        case "move_note": return try moveNote(arguments)
        case "trash_note": return try trashNote(arguments)
        case "update_base": return try updateBase(arguments)
        case "create_base": return try createBase(arguments)
        default: throw ToolError.unknownTool(name, known: Self.definitions.map(\.name))
        }
    }

    // MARK: Paths

    /// The folder of the base named `name`: a folder at the top of the
    /// vault with a `base.json`. Case is ignored when no folder has the
    /// name exactly.
    func baseURL(_ name: String) throws -> URL {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
            throw ToolError.invalidArgument("base", "“\(name)” is not a base’s name. Bases are the folders at the top of the vault; vault_overview lists them.")
        }
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: store.root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        if let match = Self.entry(named: name, in: entries, where: store.isBase) { return match }
        if entries.contains(where: {
            $0.pathExtension == VaultLayout.lockedBaseExtension
                && BaseLock.name(of: $0).compare(name, options: .caseInsensitive) == .orderedSame
        }) {
            throw ToolError.locked("The base “\(name)” is locked. Only Agate can open it, once the user unlocks it there.")
        }
        throw ToolError.notFound("There is no base named “\(name)”. vault_overview lists the bases.")
    }

    /// The file of the item at `path`, relative to the vault: `Base/Title.md`.
    /// A note's path may leave out `.md`; a note in no base has only a name.
    func itemURL(_ path: String) throws -> URL {
        let path = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard (1...2).contains(parts.count), !parts.contains(where: { $0.hasPrefix(".") }) else {
            throw ToolError.invalidArgument("path", "“\(path)” is not the path of a note. A path is relative to the vault, a base’s folder then the file: “Books/Dune.md”, or the file alone for a note in no base. search_notes and query_view give them.")
        }
        let folder = parts.count == 1 ? store.root : try baseURL(parts[0])
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let isItem = { (url: URL) in self.store.itemKind(of: url) != nil && !url.lastPathComponent.hasPrefix(".") }
        let found = Self.entry(named: parts[parts.count - 1], in: entries, where: isItem)
            ?? Self.entry(named: parts[parts.count - 1] + ".md", in: entries, where: isItem)
        guard let url = found, store.itemFile(at: url) != nil else {
            throw ToolError.notFound("There is no note or file at “\(path)”. search_notes finds notes by their words or title.")
        }
        return url
    }

    /// The entry of `entries` named `name`, or else the one whose name
    /// differs only by case: as the app shows them, whatever the case the
    /// AI wrote, on a disk that ignores case or not.
    static func entry(named name: String, in entries: [URL], where isWanted: (URL) -> Bool) -> URL? {
        entries.first { $0.lastPathComponent == name && isWanted($0) }
            ?? entries.first { $0.lastPathComponent.compare(name, options: .caseInsensitive) == .orderedSame && isWanted($0) }
    }

    /// Brings the index in line with the whole vault, when the tools keep
    /// it themselves.
    func refreshIndex() throws {
        if refreshesIndex { try index.refreshAll(in: store) }
    }

    /// The items of one base, newest first, from an index in line with its
    /// files.
    func items(inBase base: URL) throws -> [BaseItem] {
        refreshesIndex ? try index.refresh(base: base, in: store) : try index.items(inBase: base, store: store)
    }

    /// What tells one version of a file from another: what a change made
    /// by a tool gives back, to be sure it changes the version it read.
    static func version(of data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// A tool, as an AI is told of it: what it does and what it takes.
public struct ToolDefinition: Sendable, Hashable {
    public let name: String
    public let title: String
    public let description: String
    /// A JSON Schema of the arguments: an object and its properties.
    public let inputSchema: ToolValue
    /// Whether it only reads, so an AI may call it without asking.
    public let isReadOnly: Bool
    /// Whether what it changes can't be put back by the tools themselves:
    /// sending a note to the Trash.
    public var isDestructive = false

    /// The names of the arguments the tool takes.
    var argumentNames: Set<String> {
        Set(inputSchema["properties"]?.object?.keys.map { $0 } ?? [])
    }

    var requiredArguments: [String] {
        inputSchema["required"]?.array?.compactMap(\.string) ?? []
    }
}

/// What a caller asked wrong, said so that an AI can correct its call.
public enum ToolError: LocalizedError, Equatable {
    case unknownTool(String, known: [String])
    case missingArgument(String)
    case unknownArgument(String, known: [String])
    case invalidArgument(String, String)
    case notFound(String)
    case locked(String)
    /// The file changed since the caller read it.
    case conflict(String)

    public var errorDescription: String? {
        switch self {
        case .unknownTool(let name, let known):
            "There is no tool named “\(name)”. The tools are: \(known.joined(separator: ", "))."
        case .missingArgument(let name):
            "The argument “\(name)” is required."
        case .unknownArgument(let name, let known):
            known.isEmpty
                ? "This tool takes no arguments, and “\(name)” was given."
                : "This tool takes no argument named “\(name)”. It takes: \(known.joined(separator: ", "))."
        case .invalidArgument(let name, let reason):
            "The argument “\(name)” is wrong. \(reason)"
        case .notFound(let message), .locked(let message), .conflict(let message):
            message
        }
    }
}

/// A tool's arguments, checked against its schema's names.
struct ToolArguments {
    let values: [String: ToolValue]

    init(_ value: ToolValue, for definition: ToolDefinition) throws {
        switch value {
        case .null: values = [:]
        case .object(let object): values = object.filter { $0.value != .null }
        default: throw ToolError.invalidArgument("arguments", "They must be a JSON object.")
        }
        let known = definition.argumentNames
        if let unknown = values.keys.sorted().first(where: { !known.contains($0) }) {
            throw ToolError.unknownArgument(unknown, known: known.sorted())
        }
        if let missing = definition.requiredArguments.first(where: { values[$0] == nil }) {
            throw ToolError.missingArgument(missing)
        }
    }

    subscript(name: String) -> ToolValue? { values[name] }

    func string(_ name: String) throws -> String? {
        guard let value = values[name] else { return nil }
        guard let string = value.string else { throw ToolError.invalidArgument(name, "It must be a string.") }
        return string
    }

    func requiredString(_ name: String) throws -> String {
        guard let string = try string(name) else { throw ToolError.missingArgument(name) }
        guard !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.invalidArgument(name, "It is empty.")
        }
        return string
    }

    func bool(_ name: String, default fallback: Bool) throws -> Bool {
        guard let value = values[name] else { return fallback }
        guard let bool = value.bool else { throw ToolError.invalidArgument(name, "It must be true or false.") }
        return bool
    }

    func integer(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws -> Int {
        guard let value = values[name] else { return fallback }
        guard let number = value.number, number.rounded() == number, abs(number) < 1e9, range.contains(Int(number)) else {
            throw ToolError.invalidArgument(name, "It must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        return Int(number)
    }
}
