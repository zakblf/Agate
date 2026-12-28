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
        case .auto: String(localized: "Auto")
        case .scroll: String(localized: "Scroll")
        case .icons: String(localized: "Icons")
        case .menu: String(localized: "Menu")
        }
    }
}

/// What a recent note shows with its title.
struct NoteParts: Codable, Equatable {
    /// Its picture, or on a card its place, empty.
    var cover = true
    /// The start of its text, under its title.
    var content = true
    var base = true
    /// When it changed or was made, as they are sorted; in a table, when it
    /// changed, `created` being a column of its own.
    var date = true
    var created = true
}

/// How wide the cards of Recent on Home are.
enum HomeCardSize: String, Codable, CaseIterable {
    case small, medium, large

    var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .medium: String(localized: "Medium")
        case .large: String(localized: "Large")
        }
    }

    /// A card's width in points.
    var width: CGFloat {
        #if os(macOS)
        switch self {
        case .small: 150
        case .medium: 196
        case .large: 270
        }
        #else
        switch self {
        case .small: 112
        case .medium: 148
        case .large: 220
        }
        #endif
    }
}

/// What Home's settings are set to.
struct HomePrefs: Codable, Equatable {
    #if os(macOS)
    /// How wide the bases' folders are.
    var folderWidth = 150.0
    static let folderWidths = 92.0...262
    #else
    /// How large the bases' folders are: two columns of them, or three.
    var folderColumns = 2
    #endif
    /// Whether the folders take their base's own color, set in its options;
    /// those without one keep the accent's.
    var showsBaseColors = false
    /// How the favorites and the collections are picked: tabs while they fit,
    /// always scrolling tabs, or a menu, for a vault with many.
    /// They have no icons.
    var collectionTabs = ViewTabsStyle.auto
    static let collectionTabsStyles: [ViewTabsStyle] = [.auto, .scroll, .menu]
    /// Whether Home shows the recent notes.
    var showsRecent = true
    /// What Home's cards of them show, and how they are shaped.
    var homeParts = NoteParts(content: false, date: false)
    var homeCoverFormat = CoverFormat.landscape
    var homeCardSize = HomeCardSize.medium
    static let homeCoverFormats: [CoverFormat] = [.landscape, .square, .portrait]
    /// How Recent shows the notes, as a base's view does: the layout, the
    /// size of a List's lines, the shape of the Cards' pictures and how many
    /// fill the width.
    var recentLayout = ViewType.list
    var recentRowSize = RowSize.large
    var coverFormat = CoverFormat.landscape
    #if os(macOS)
    var cardColumns = ViewConfig.defaultColumnCount
    #else
    var cardColumns = 2
    #endif
    /// Each layout shows what it was set to.
    var listParts = NoteParts()
    var cardParts = NoteParts()
    var tableParts = NoteParts()
    var sort = Sort.modified
    var groupsByDate = false

    /// What the layout open shows.
    var recentParts: NoteParts {
        get {
            switch recentLayout {
            case .list: listParts
            case .cards: cardParts
            case .table: tableParts
            }
        }
        set {
            switch recentLayout {
            case .list: listParts = newValue
            case .cards: cardParts = newValue
            case .table: tableParts = newValue
            }
        }
    }

    /// The notes by day, or all in one section without a name.
    func days(of items: [BaseItem]) -> [DaySection<BaseItem>] {
        groupsByDate ? DaySection.sections(of: items, by: sort.date(of:)) : [DaySection(title: "", items: items)]
    }

    init() {}

    /// A setting kept by another build in a form of its own, or not at all,
    /// takes its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ start: Value) -> Value {
            (try? values.decodeIfPresent(Value.self, forKey: key)) ?? start
        }
        let start = HomePrefs()
        #if os(macOS)
        folderWidth = read(.folderWidth, start.folderWidth)
        #else
        folderColumns = read(.folderColumns, start.folderColumns)
        #endif
        showsBaseColors = read(.showsBaseColors, start.showsBaseColors)
        collectionTabs = read(.collectionTabs, start.collectionTabs)
        showsRecent = read(.showsRecent, start.showsRecent)
        recentLayout = read(.recentLayout, start.recentLayout)
        recentRowSize = read(.recentRowSize, start.recentRowSize)
        coverFormat = read(.coverFormat, start.coverFormat)
        cardColumns = read(.cardColumns, start.cardColumns)
        homeParts = read(.homeParts, start.homeParts)
        let homeFormat = read(.homeCoverFormat, start.homeCoverFormat)
        homeCoverFormat = homeFormat == .original ? .landscape : homeFormat
        homeCardSize = read(.homeCardSize, start.homeCardSize)
        listParts = read(.listParts, start.listParts)
        cardParts = read(.cardParts, start.cardParts)
        tableParts = read(.tableParts, start.tableParts)
        sort = read(.sort, start.sort)
        groupsByDate = read(.groupsByDate, start.groupsByDate)
    }

    enum Sort: String, Codable, CaseIterable {
        case modified, created

        var title: String {
            switch self {
            case .modified: String(localized: "Modified")
            case .created: String(localized: "Created")
            }
        }

        /// A note's date, of the two.
        func date(of item: BaseItem) -> Date {
            switch self {
            case .modified: item.modified
            case .created: item.created
            }
        }
    }
}

/// The switches of what a recent note shows, in Home's and Recent's options.
struct NotePartsSection: View {
    @Binding var parts: NoteParts
    var isTable = false
    /// Whether there is room for the notes' text: on cards and large lines,
    /// not on compact ones nor in a table.
    var hasContent = true

    var body: some View {
        OptionsSection(title: String(localized: "Show")) {
            Toggle("Cover", systemImage: "photo", isOn: $parts.cover)
            if hasContent { Toggle("Content", systemImage: "text.alignleft", isOn: $parts.content) }
            Toggle("Base", systemImage: "square.stack", isOn: $parts.base)
            if isTable {
                Toggle("Modified", systemImage: "calendar", isOn: $parts.date)
                Toggle("Created", systemImage: "calendar", isOn: $parts.created)
            } else {
                Toggle("Date", systemImage: "calendar", isOn: $parts.date)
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
    /// The start of the text without the addresses in it, for a glance.
    var plainExcerpt: String {
        guard excerpt.contains("://") else { return excerpt }
        return excerpt.replacingOccurrences(of: #"\s*\(?https?://\S+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
