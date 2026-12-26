import SwiftUI
import VaultKit

// Home's recent notes and settings, shared by the Mac and the iPhone: the
// kinds of notes, the settings, and how a page of text is drawn, on the
// Mac's wall and in the iPhone's tabs. The wall itself is the Mac's
// (App/Agate/Views/Home/WallParts.swift).

/// The kinds of notes the wall shows, as the toolbar names them.
enum WallKind: String, CaseIterable {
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

    /// What the wall says when none of its notes are of this kind.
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

/// What Home's settings are set to.
struct HomePrefs: Codable, Equatable {
    /// The wall's columns on the Mac.
    var columns = 5
    /// The columns of an iPhone's folders: two or three.
    var folderColumns = 2
    var spacing: Double = 20
    var showsFavorites = true
    /// Whether an iPhone's Home shows the recent notes.
    var showsRecent = true
    /// How an iPhone's Recent shows the notes, as a base's view does: the
    /// layout, the size of a List's lines, the columns of Cards.
    var recentLayout = ViewType.list
    var recentRowSize = RowSize.large
    var recentColumns = 2
    var sort = Sort.modified
    var showsTitle = true
    var showsBase = true
    var showsDate = true
    var showsExcerpt = true

    init() {}

    /// Settings kept before a setting was added keep their values, the new
    /// one its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let start = HomePrefs()
        columns = try values.decodeIfPresent(Int.self, forKey: .columns) ?? start.columns
        folderColumns = try values.decodeIfPresent(Int.self, forKey: .folderColumns) ?? start.folderColumns
        spacing = try values.decodeIfPresent(Double.self, forKey: .spacing) ?? start.spacing
        showsFavorites = try values.decodeIfPresent(Bool.self, forKey: .showsFavorites) ?? start.showsFavorites
        showsRecent = try values.decodeIfPresent(Bool.self, forKey: .showsRecent) ?? start.showsRecent
        recentLayout = try values.decodeIfPresent(ViewType.self, forKey: .recentLayout) ?? start.recentLayout
        recentRowSize = try values.decodeIfPresent(RowSize.self, forKey: .recentRowSize) ?? start.recentRowSize
        recentColumns = try values.decodeIfPresent(Int.self, forKey: .recentColumns) ?? start.recentColumns
        sort = try values.decodeIfPresent(Sort.self, forKey: .sort) ?? start.sort
        showsTitle = try values.decodeIfPresent(Bool.self, forKey: .showsTitle) ?? start.showsTitle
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

/// A note's checklist, as the wall shows it.
enum WallChecklist {
    /// The text's checklist, when it holds two items or more.
    static func rows(_ text: String) -> [(text: String, done: Bool)]? {
        var rows: [(text: String, done: Bool)] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
                rows.append((String(trimmed.dropFirst(6)), false))
            } else if lower.hasPrefix("- [x] ") || lower.hasPrefix("* [x] ") {
                rows.append((String(trimmed.dropFirst(6)), true))
            }
        }
        return rows.count >= 2 ? rows : nil
    }
}

// MARK: Cards

/// A note without a picture, as a page: its title, the start of its text
/// or its checklist, then its base and date at the foot. As tall as what
/// it holds, or as the wall makes it, unless it is cut to a card's height.
/// Smaller type on iPhone.
struct WallPageArt<Meta: View>: View {
    let item: BaseItem
    let prefs: HomePrefs
    let isCompact: Bool
    /// Whether its text stops where the card does.
    var isCut = false
    @ViewBuilder let meta: Meta

    var body: some View {
        let rows = prefs.showsExcerpt ? WallChecklist.rows(item.excerpt) : nil
        let isEmpty = rows == nil && (!prefs.showsExcerpt || item.plainExcerpt.isEmpty)
        let textSize: CGFloat = isCompact ? 13 : 14
        VStack(alignment: .leading, spacing: isCompact ? 6 : 8) {
            // The title stays when nothing else would show.
            if prefs.showsTitle || isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(item.title)
                        .font(.system(size: isCompact ? 15 : 16, weight: .semibold))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    // A note locked on its own, open for now, says so.
                    KindMark(item: item)
                }
            }
            if let rows {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(rows.prefix(isCut ? 4 : 10).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Theme.tertiaryText)
                            Text(row.text)
                                .strikethrough(row.done)
                                .lineLimit(1)
                        }
                    }
                }
                .font(.system(size: textSize))
                .foregroundStyle(Theme.secondaryText)
            } else if !isEmpty {
                Text(item.plainExcerpt)
                    .font(.system(size: textSize))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(isCompact ? 6 : 8)
                    .fixedSize(horizontal: false, vertical: !isCut)
            }
            Spacer(minLength: 0)
            meta
                .padding(.top, isEmpty ? 2 : 6)
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(isCompact ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card)
    }
}
