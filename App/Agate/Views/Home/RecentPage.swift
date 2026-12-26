import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, shown as a base's view: a
/// List, Cards or a Table, as Options says, of the kind picked in the
/// toolbar's views bar. Each note says its base and its dates in place of a
/// base's fields.
struct RecentPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    var body: some View {
        let prefs = model.homePrefs
        let kind = window.recentKind
        let items = model.recentNotes(kind)
        Group {
            if items.isEmpty {
                if model.isIndexing {
                    // Still reading the vault: saying it is empty would be
                    // wrong.
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        LazyVStack(spacing: 2) {
            ForEach(items) { RecentRow(item: $0, prefs: prefs) }
        }
        .padding(.top, Theme.wellPadding)
        .animation(Theme.motion, value: prefs)
    }

    private func cards(_ items: [BaseItem], _ prefs: HomePrefs) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 14)], spacing: 14) {
            ForEach(items) { item in
                RecentCard(item: item, prefs: prefs, showsDate: true)
                    .frame(height: 210)
            }
        }
        .padding(.top, Theme.wellPadding)
        .animation(Theme.motion, value: prefs)
    }

    private func table(_ items: [BaseItem], _ prefs: HomePrefs) -> some View {
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                ForEach(items) { RecentTableRow(item: $0, prefs: prefs) }
            } header: {
                RecentTableHeader(prefs: prefs)
            }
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
        let cover = model.homeCoverURL(item, loadsWeb: loadsWebImages)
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
        let excerpt = prefs.showsExcerpt ? item.plainExcerpt : ""
        return HStack(spacing: 14) {
            if let cover {
                RecentPicture(url: cover, radius: 10)
                    .frame(width: 56, height: 74)
            }
            VStack(alignment: .leading, spacing: 4) {
                RecentTitle(item: item)
                RecentSource(item: item, prefs: prefs)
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
                RecentPicture(url: cover, radius: 6)
                    .frame(width: 24, height: 24)
            }
            Text(item.title)
                .font(Theme.body)
                .lineLimit(1)
            KindMark(item: item)
            Spacer(minLength: 12)
            RecentSource(item: item, prefs: prefs)
        }
        .padding(.leading, cover == nil ? 16 : 5)
        .padding(.trailing, 16)
        .frame(height: 34)
    }
}

// MARK: Table

/// The columns of the table, shared by its header and its rows.
private struct RecentColumns<Title: View, Base: View, Modified: View, Created: View>: View {
    let prefs: HomePrefs
    @ViewBuilder let title: Title
    @ViewBuilder let base: Base
    @ViewBuilder let modified: Modified
    @ViewBuilder let created: Created

    var body: some View {
        HStack(spacing: 0) {
            title
                .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
            if prefs.showsBase {
                base
                    .padding(.horizontal, 10)
                    .frame(width: 210, alignment: .leading)
            }
            if prefs.showsDate {
                modified
                    .padding(.horizontal, 10)
                    .frame(width: 130, alignment: .leading)
                created
                    .padding(.horizontal, 10)
                    .frame(width: 130, alignment: .leading)
            }
        }
    }
}

private struct RecentTableHeader: View {
    let prefs: HomePrefs

    var body: some View {
        RecentColumns(prefs: prefs) {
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
                .foregroundStyle(Theme.tertiaryText)
            Text(title)
                .foregroundStyle(Theme.secondaryText)
        }
        .font(Theme.smallMedium)
        .lineLimit(1)
    }
}

private struct RecentTableRow: View {
    @Environment(AppModel.self) private var model
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let item: BaseItem
    let prefs: HomePrefs

    var body: some View {
        let cover = model.homeCoverURL(item, loadsWeb: loadsWebImages)
        RecentNoteButton(item: item) { isHovered in
            RecentColumns(prefs: prefs) {
                HStack(spacing: 9) {
                    if let cover {
                        RecentPicture(url: cover, radius: 6)
                            .frame(width: 30, height: 30)
                    }
                    Text(item.title)
                        .font(Theme.bodyMedium)
                        .lineLimit(1)
                    KindMark(item: item)
                }
                .padding(.leading, cover == nil ? 10 : 5)
            } base: {
                RecentBase(item: item)
            } modified: {
                Text(item.modified.compactLabel)
            } created: {
                Text(item.created.compactLabel)
            }
            .font(Theme.body)
            .lineLimit(1)
            .frame(height: TableController.rowHeight)
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
            .contentShape(.rect)
        }
    }
}
