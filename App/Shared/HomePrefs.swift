import SwiftUI
import VaultKit

// Home's and Recent's settings, shared by the Mac and the iPhone: the
// kinds of recent notes, which bases Home shows, and what both pages'
// options are set to.

/// The kinds of recent notes, as the page's bar names them.
enum RecentKind: String, CaseIterable {
    case all, pictures, notes, files

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .pictures: String(localized: "Pictures")
        case .notes: String(localized: "Notes")
        case .files: String(localized: "Files")
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .pictures: "photo"
        case .notes: "doc.text"
        case .files: "doc"
        }
    }

    /// What Recent says when none of its notes are of this kind.
    var emptyMessage: String {
        switch self {
        case .all: String(localized: "No notes yet.")
        case .pictures: String(localized: "No pictures among the recent notes.")
        case .notes: String(localized: "No notes of text among the recent ones.")
        case .files: String(localized: "No PDFs among the recent notes.")
        }
    }

    /// Whether a note is of this kind: a note with a cover is a note,
    /// pictures are pictures.
    func holds(_ item: BaseItem) -> Bool {
        switch self {
        case .all: true
        case .files: item.kind == .pdf
        case .pictures: item.kind == .image
        case .notes: item.kind != .pdf && item.kind != .image
        }
    }
}

/// The bases Home shows: all of them, the favorites, or a collection's.
enum HomeFilter: Hashable {
    case all, favorites
    case collection(String)

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .favorites: String(localized: "Favorites")
        case .collection(let name): name
        }
    }

    /// Its tab's, in the Mac's toolbar.
    var id: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .collection(let name): "collection:" + name
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .favorites: "star"
        case .collection: "rectangle.stack"
        }
    }
}

extension ViewTabsStyle {
    var title: String {
        switch self {
        case .names: String(localized: "Names")
        case .icons: String(localized: "Icons")
        case .menu: String(localized: "Menu")
        }
    }
}

/// What Home's settings are set to.
struct HomePrefs: Codable, Equatable {
    /// How large the bases' folders are: two columns of them on an iPhone,
    /// or three.
    var folderColumns = 2
    /// How the favorites and the collections are picked: by name, in tabs,
    /// or in a menu, for a vault with many. They have no icons.
    var collectionTabs = ViewTabsStyle.names
    static let collectionTabsStyles: [ViewTabsStyle] = [.names, .menu]
    /// Whether Home shows the recent notes.
    var showsRecent = true
    /// How Recent shows the notes, as a base's view does: the layout, the
    /// size of a List's lines, the columns of an iPhone's Cards.
    var recentLayout = ViewType.list
    var recentRowSize = RowSize.large
    var recentColumns = 2
    var sort = Sort.modified
    var showsBase = true
    var showsDate = true
    var showsExcerpt = true

    init() {}

    /// Settings kept before a setting was added keep their values, the new
    /// one its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let start = HomePrefs()
        folderColumns = try values.decodeIfPresent(Int.self, forKey: .folderColumns) ?? start.folderColumns
        collectionTabs = try values.decodeIfPresent(ViewTabsStyle.self, forKey: .collectionTabs) ?? start.collectionTabs
        showsRecent = try values.decodeIfPresent(Bool.self, forKey: .showsRecent) ?? start.showsRecent
        recentLayout = try values.decodeIfPresent(ViewType.self, forKey: .recentLayout) ?? start.recentLayout
        recentRowSize = try values.decodeIfPresent(RowSize.self, forKey: .recentRowSize) ?? start.recentRowSize
        recentColumns = try values.decodeIfPresent(Int.self, forKey: .recentColumns) ?? start.recentColumns
        sort = try values.decodeIfPresent(Sort.self, forKey: .sort) ?? start.sort
        showsBase = try values.decodeIfPresent(Bool.self, forKey: .showsBase) ?? start.showsBase
        showsDate = try values.decodeIfPresent(Bool.self, forKey: .showsDate) ?? start.showsDate
        showsExcerpt = try values.decodeIfPresent(Bool.self, forKey: .showsExcerpt) ?? start.showsExcerpt
    }

    enum Sort: String, Codable, CaseIterable {
        case modified, created

        var title: String {
            switch self {
            case .modified: String(localized: "Modified")
            case .created: String(localized: "Created")
            }
        }
    }
}

/// Every vault's Home settings, read once from the defaults, kept there.
@MainActor @Observable
final class HomePrefsStore {
    static let shared = HomePrefsStore()
    private var prefs: [String: HomePrefs] = [:]
    /// What the disk holds, read once: every card asks for it.
    @ObservationIgnored private var kept: [String: HomePrefs] = [:]

    private static func key(_ vault: String) -> String { "home." + vault }
    /// Where the settings were kept before Home had its own name.
    private static func earlierKey(_ vault: String) -> String { "prototype.home." + vault }

    func prefs(for vault: String) -> HomePrefs {
        if let known = prefs[vault] ?? kept[vault] { return known }
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: Self.key(vault)) ?? defaults.data(forKey: Self.earlierKey(vault))
        let read = data.flatMap { try? JSONDecoder().decode(HomePrefs.self, from: $0) } ?? HomePrefs()
        kept[vault] = read
        return read
    }

    func set(_ new: HomePrefs, for vault: String) {
        prefs[vault] = new
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: Self.key(vault)) }
    }
}

extension BaseItem {
    /// The start of the text without its Markdown and its links, for a
    /// glance: "[a](https://…)" reads "a".
    var plainExcerpt: String {
        var text = excerpt
        for (pattern, template) in [
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"\(?https?://\S+\)?"#, ""),
            (#"[#*_`>\[\]]+"#, ""),
            (#"\s+"#, " "),
        ] {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}
