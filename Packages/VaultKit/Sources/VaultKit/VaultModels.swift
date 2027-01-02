import Foundation

/// Names and conventions of the on-disk layout.
public enum VaultLayout {
    public static let configDirectory = ".agate"
    public static let vaultConfigFile = "vault.json"
    /// Where an older Agate kept deleted notes.
    public static let oldTrashDirectory = ".trash"
    /// Inside `configDirectory`: what was deleted, while Undo can put it
    /// back.
    public static let setAsideDirectory = "deleted"
    public static let baseConfigFile = "base.json"
    public static let assetsDirectory = ".assets"
    public static let lockedNoteExtension = "locked"
    public static let lockedBaseExtension = "lockedbase"
    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff"]
}

/// A base, or a category and its bases, in the sidebar. A base's `id` is
/// its folder's name, at the top of the vault; a category's is
/// `categoryID(_:)`, and its `url` the vault's.
public struct SidebarNode: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case category
        case base
        case lockedBase
    }

    public var id: String
    public var name: String
    public var url: URL
    public var kind: Kind
    public var children: [SidebarNode]
    /// Number of items in a base; 0 for categories.
    public var itemCount: Int
    public var config: BaseConfig?
    /// A locked base's icon and key, in clear; nil for a base the
    /// first builds locked, which shows none of it.
    public var lock: BaseLock? = nil

    public var isBase: Bool { kind == .base }

    /// A base the app can show: a normal base, or a locked one decrypted
    /// in memory (its settings are only known then).
    public var isOpen: Bool {
        kind == .base || (kind == .lockedBase && config != nil)
    }

    /// All bases in this subtree, depth first.
    public var allBases: [SidebarNode] {
        (kind == .category ? [] : [self]) + children.flatMap(\.allBases)
    }
}

public enum ItemKind: String, Sendable, Hashable, Codable {
    case note
    case pdf
    case image
    case locked

    public static func isImage(_ url: URL) -> Bool {
        VaultLayout.imageExtensions.contains(url.pathExtension.lowercased())
    }

    public init?(fileExtension ext: String) {
        switch ext.lowercased() {
        case "md", "markdown": self = .note
        case "pdf": self = .pdf
        case VaultLayout.lockedNoteExtension: self = .locked
        case let e where VaultLayout.imageExtensions.contains(e): self = .image
        default: return nil
        }
    }
}

/// One element of a base, as shown in the views.
public struct BaseItem: Sendable, Hashable, Identifiable {
    /// Path relative to the vault root.
    public var id: String
    public var url: URL
    public var title: String
    public var kind: ItemKind
    public var modified: Date
    public var created: Date
    public var tags: [String]
    public var excerpt: String
    /// Its first lines, for `NotePreview.lines(of:)`: empty for a locked
    /// note and one without text, nil until they are read.
    public var preview: String?
    public var properties: Frontmatter
    /// The id of the key a locked note or file is sealed with, its own or
    /// its locked base's; nil when it is in clear, or locked by the first
    /// builds.
    public var lockID: String?
    /// Whether that key is unlocked now, so its text or bytes can be shown.
    public var isUnlocked = false

    /// Whether the item is sealed on disk, whole or its text only.
    public var isLocked: Bool { lockID != nil || url.pathExtension == VaultLayout.lockedNoteExtension }
    /// Whether it was locked by the first builds, with the vault key, under
    /// a random name: nothing of it shows until it is unlocked, which
    /// converts it.
    public var isLegacyLocked: Bool { kind == .locked }
    /// Whether it is locked and closed now.
    public var isClosed: Bool { isLocked && !isUnlocked }
    /// Whether its file is sealed whole, title and values with the rest: an
    /// item of a locked base, a PDF or image locked on its own, or a note
    /// of the first builds. A locked note keeps its file, its text sealed.
    public var isSealedWhole: Bool { url.pathExtension == VaultLayout.lockedNoteExtension }
    /// Whether it is an item of a locked base, which opens with the base.
    public var isInLockedBase: Bool {
        url.deletingLastPathComponent().pathExtension == VaultLayout.lockedBaseExtension
    }

    /// Whether its fields can be given values. A PDF or an image of a locked
    /// base has none to keep them in, and nothing shows of a note locked by
    /// the first builds.
    public var takesValues: Bool { kind == .note || (kind != .locked && !isInLockedBase) }

    /// The small tag after a file's title: "PDF" on a PDF, its extension
    /// on an image ("PNG", "JPG", "HEIC"); nil for a note.
    public var fileBadge: String? {
        switch kind {
        case .pdf:
            return "PDF"
        case .image:
            // Sealed whole, it keeps its clear name before `.locked`.
            let name = isSealedWhole ? url.deletingPathExtension() : url
            let ext = name.pathExtension.uppercased()
            guard VaultLayout.imageExtensions.contains(ext.lowercased()) else { return nil }
            return ext == "JPEG" ? "JPG" : ext
        case .note, .locked:
            return nil
        }
    }

    public init(
        id: String, url: URL, title: String, kind: ItemKind, modified: Date, created: Date,
        tags: [String], excerpt: String, preview: String? = nil, properties: Frontmatter, lockID: String? = nil, isUnlocked: Bool = false
    ) {
        self.id = id
        self.url = url
        self.title = title
        self.kind = kind
        self.modified = modified
        self.created = created
        self.tags = tags
        self.excerpt = excerpt
        self.preview = preview
        self.properties = properties
        self.lockID = lockID
        self.isUnlocked = isUnlocked
    }
}

public enum VaultError: LocalizedError, Equatable {
    case notADirectory(String)
    case notABase(String)
    case alreadyExists(String)
    case invalidName(String)
    case brokenProperties(String)
    case unreadableSettings(String)
    case imagesNotCarried([String])
    case emptyCSV

    public var errorDescription: String? {
        switch self {
        case .notADirectory(let path): L10n.string("“\(path)” is not a folder.")
        case .notABase(let path): L10n.string("“\(path)” is not a base.")
        case .alreadyExists(let name): L10n.string("“\(name)” already exists.")
        case .invalidName(let name): L10n.string("“\(name)” is not a valid name.")
        case .brokenProperties(let name): L10n.string("The properties of “\(name)” can’t be read. Correct them in the note’s text first.")
        case .unreadableSettings(let name): L10n.string("The settings of “\(name)” can’t be read, so nothing was changed. If iCloud is still downloading them, try again in a moment.")
        case .imagesNotCarried(let paths):
            L10n.string("The note moved, but these images could not come with it, and it no longer shows them: \(paths.joined(separator: ", ")). Copy them into its new base’s .assets folder.")
        case .emptyCSV: L10n.string("This file holds no lines to import.")
        }
    }
}

extension ItemKind {
    /// Whether the file at `url` is a note in Markdown, `.md` or
    /// `.markdown`: the one test for it, so no step treats a `.markdown`
    /// note as a file.
    static func isNote(_ url: URL) -> Bool {
        ItemKind(fileExtension: url.pathExtension) == .note
    }
}
