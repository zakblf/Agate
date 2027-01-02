import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, shown as a base's view: a
/// List, Cards or a Table, as Options says, of the kind picked in the
/// toolbar's views bar. Each note says its base and its dates in place of a
/// base's fields.
struct RecentPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    /// The cards' room.
    @State private var width: CGFloat = 1000

    var body: some View {
        let prefs = model.homePrefs
        let kind = window.recentKind
        let items = model.recentNotes(kind)
        Group {
            if items.isEmpty {
                if model.isIndexing {
                    // Still reading the vault: saying it is empty would be
                    // wrong.
                    let reading = model.session?.reading
                    ProgressPage(title: String(localized: "Reading Notes"), done: reading?.done ?? 0, total: reading?.total ?? 0)
                } else {
                    EmptyState(systemImage: kind.symbol, message: kind.emptyMessage)
                }
            } else {
                ScrollView {
                    Group {
                        switch prefs.recentLayout {
                        case .list: list(items, prefs)
                        case .cards: cards(items, prefs)
                        case .table: table(items, prefs)
                        }
                    }
                    .padding(.horizontal, Theme.wellPadding)
                    .padding(.bottom, Theme.wellPadding)
                    .animation(Theme.motion, value: items.map(\.id))
                }
                .scrollIndicators(.never)
                // Another kind or layout starts at its top.
                .id("\(kind)|\(prefs.recentLayout)")
            }
        }
        .background(Theme.page)
    }

    private func list(_ items: [BaseItem], _ prefs: HomePrefs) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(prefs.days(of: items)) { day in
                RecentDay(title: day.title)
                ForEach(day.items) { RecentRow(item: $0, prefs: prefs) }
            }
        }
        .padding(.top, Theme.wellPadding)
        .animation(Theme.motion, value: prefs)
    }

    /// The columns picked, fewer when the cards would be too thin to read,
    /// as a base's.
    private func cards(_ items: [BaseItem], _ prefs: HomePrefs) -> some View {
        let spacing = CardsController.spacing
        let fit = Int((width + spacing) / (CardsController.minCardWidth + spacing))
        let count = max(1, min(prefs.cardColumns, fit))
        let column = GridItem(.flexible(), spacing: spacing, alignment: .top)
        return Group {
            // Pictures shown whole leave each card its own height: the cards
            // go column by column, each right under the one above.
            if prefs.cardParts.cover, prefs.coverFormat == .original {
                LazyVStack(spacing: spacing) {
                    ForEach(prefs.days(of: items)) { day in
                        if !day.title.isEmpty { RecentDay(title: day.title) }
                        HStack(alignment: .top, spacing: spacing) {
                            ForEach(0..<count, id: \.self) { column in
                                LazyVStack(spacing: spacing) {
                                    let places = stride(from: column, to: day.items.count, by: count)
                                    ForEach(places.map { day.items[$0] }) { card($0, prefs) }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            } else {
                LazyVGrid(columns: Array(repeating: column, count: count), spacing: spacing) {
                    ForEach(prefs.days(of: items)) { day in
                        let cards = ForEach(day.items) { card($0, prefs) }
                        if day.title.isEmpty {
                            cards
                        } else {
                            Section { cards } header: { RecentDay(title: day.title) }
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.top, Theme.wellPadding)
        .animation(Theme.motion, value: prefs)
    }

    private func card(_ item: BaseItem, _ prefs: HomePrefs) -> some View {
        RecentCard(item: item, parts: prefs.cardParts, sort: prefs.sort, format: prefs.coverFormat)
    }

    private func table(_ items: [BaseItem], _ prefs: HomePrefs) -> some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(prefs.days(of: items)) { day in
                    RecentDay(title: day.title)
                    ForEach(day.items) { RecentTableRow(item: $0, parts: prefs.tableParts) }
                }
            } header: {
                RecentTableHeader(parts: prefs.tableParts)
            }
        }
    }
}

/// Above the notes of a day, or of a longer stretch; nothing when they are
/// not grouped.
private struct RecentDay: View {
    let title: String

    var body: some View {
        if !title.isEmpty {
            SectionTitle(title)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: List

/// A line of the List. Large, its picture, then its title, its base and
/// date, and the start of its text; compact, on one line.
private struct RecentRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let prefs: HomePrefs

    var body: some View {
        let cover = prefs.listParts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil
        RecentNoteButton(item: item) { isHovered in
            Group {
                switch prefs.recentRowSize {
                case .large: large(cover)
                case .compact: compact(cover)
                }
            }
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
            .contentShape(.rect)
        }
    }

    private func large(_ cover: URL?) -> some View {
        let excerpt = prefs.listParts.content ? item.plainExcerpt : ""
        return HStack(spacing: 14) {
            if let cover {
                RecentPicture(url: cover, radius: Theme.coverRadius)
                    .frame(width: 56, height: 74)
            }
            VStack(alignment: .leading, spacing: 4) {
                RecentTitle(item: item)
                RecentSource(item: item, parts: prefs.listParts, sort: prefs.sort)
                if !excerpt.isEmpty {
                    Text(excerpt)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
    }

    private func compact(_ cover: URL?) -> some View {
        HStack(spacing: 9) {
            if let cover {
                RecentPicture(url: cover, radius: Theme.coverRadius)
                    .frame(width: 24, height: 24)
            }
            Text(item.title)
                .font(Theme.bodyMedium)
                .lineLimit(1)
            KindMark(item: item)
            Spacer(minLength: 12)
            RecentSource(item: item, parts: prefs.listParts, sort: prefs.sort)
        }
        .padding(.leading, cover == nil ? 16 : 5)
        .padding(.trailing, 16)
        .frame(height: 34)
    }
}

// MARK: Table

/// The columns of the table, shared by its header and its rows.
private struct RecentColumns<Title: View, Base: View, Modified: View, Created: View>: View {
    let parts: NoteParts
    @ViewBuilder let title: Title
    @ViewBuilder let base: Base
    @ViewBuilder let modified: Modified
    @ViewBuilder let created: Created

    var body: some View {
        HStack(spacing: 0) {
            title
                .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            if parts.base {
                base
                    .padding(.horizontal, 10)
                    .frame(width: 210, alignment: .leading)
            }
            if parts.date {
                modified
                    .padding(.horizontal, 10)
                    .frame(width: 140, alignment: .leading)
            }
            if parts.created {
                created
                    .padding(.horizontal, 10)
                    .frame(width: 140, alignment: .leading)
            }
        }
    }
}

private struct RecentTableHeader: View {
    let parts: NoteParts

    var body: some View {
        RecentColumns(parts: parts) {
            name(String(localized: "Title"), symbol: "textformat")
                .padding(.leading, 10)
        } base: {
            name(String(localized: "Base"), symbol: "square.stack")
        } modified: {
            name(HomePrefs.Sort.modified.title, symbol: FieldType.date.symbol)
        } created: {
            name(HomePrefs.Sort.created.title, symbol: FieldType.date.symbol)
        }
        .frame(height: TableController.headerHeight)
        .background(Theme.page)
    }

    private func name(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            Text(title)
        }
        .foregroundStyle(Theme.secondaryText)
        .font(Theme.smallMedium)
        .lineLimit(1)
    }
}

private struct RecentTableRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let parts: NoteParts

    var body: some View {
        let cover = parts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil
        RecentNoteButton(item: item) { isHovered in
            RecentColumns(parts: parts) {
                HStack(spacing: 9) {
                    if let cover {
                        RecentPicture(url: cover, radius: Theme.coverRadius)
                            .frame(width: 28, height: 28)
                    }
                    Text(item.title)
                        .font(Theme.bodyMedium)
                        .lineLimit(1)
                    KindMark(item: item)
                }
                .padding(.leading, cover == nil ? 10 : 6)
            } base: {
                RecentBase(item: item)
            } modified: {
                Text(item.modified.listLabel)
            } created: {
                Text(item.created.shortLabel)
            }
            .font(Theme.body)
            .lineLimit(1)
            .frame(height: TableController.rowHeight)
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
            .contentShape(.rect)
        }
    }
}
