import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, shown as a base's view: a
/// List, Cards or a Table, as Options says, their kinds as tabs over it,
/// which rise to the page's name as a base's views.
struct RecentScreen: View {
    @Environment(MobileModel.self) private var model
    @State private var top = PageTop()
    @State private var kind = RecentKind.all

    var body: some View {
        let prefs = model.homePrefs
        RecentNotes(kind: kind, prefs: prefs)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { PageTopFollower(top: top, page: .recent) }
            // Another kind or layout starts at its top, the tabs where they
            // are.
            .onChange(of: "\(kind)|\(prefs.recentLayout)") { Task { await top.startOver(in: model) } }
            .safeAreaInset(edge: .top, spacing: 8) {
                TabStrip(
                    RecentKind.allCases.map { TabItem(id: $0, title: $0.title, icon: .symbol($0.symbol)) },
                    selection: $kind
                )
                .risingTabs(top, buttons: 1)
            }
            .background(Theme.page)
            .safeAreaBar(edge: .top, spacing: 0) {
                PageTopLine(top: top) {
                    Text("Recent")
                } buttons: {
                    RoundButton(systemImage: "slider.horizontal.3", label: String(localized: "Options")) { model.options.open(.recent) }
                }
            }
            // The page's own line in its place.
            .toolbarVisibility(.hidden, for: .navigationBar)
            .background(BackSwipe())
    }
}

/// The recent notes of a kind, with the rows, the cards and the table of the
/// bases: each says its base and its date, in place of a base's fields.
private struct RecentNotes: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @AppStorage(WebImageStore.enabledKey) private var loadsWebImages = false
    let kind: RecentKind
    let prefs: HomePrefs

    var body: some View {
        let items = model.recentNotes(kind)
        if items.isEmpty {
            if model.recentItems.isEmpty, model.isIndexing {
                // Still reading the vault: saying it is empty would be wrong.
                let reading = model.session?.reading
                ProgressPage(title: String(localized: "Reading Notes"), done: reading?.done ?? 0, total: reading?.total ?? 0)
            } else {
                EmptyState(systemImage: kind.symbol, message: kind.emptyMessage)
            }
        } else {
            switch prefs.recentLayout {
            case .list: list(items).refreshable { await model.reloadEverything() }
            case .cards: cards(items).refreshable { await model.reloadEverything() }
            case .table: table(items)
            }
        }
    }

    private func list(_ items: [BaseItem]) -> some View {
        let size = prefs.recentRowSize
        let parts = prefs.listParts
        return List {
            ForEach(prefs.days(of: items)) { day in
                if !day.title.isEmpty {
                    // A line as the others, as a base's groups.
                    SectionTitle(day.title)
                        .padding(.top, 12)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin))
                }
                ForEach(day.items) { item in
                    let open = { router.open(.note(item.id)) }
                    Button(action: open) {
                        NoteRow(
                            item: item, fields: [], image: parts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil,
                            size: size, isChecked: false, source: model.noteSource(item, parts), excerpt: excerpt(item),
                            open: open)
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: size == .compact ? 68 : Theme.buttonSize)
                    .noteLine(item)
                }
            }
        }
        .noteList()
        .animation(Theme.motion, value: items.map(\.id))
    }

    private func cards(_ items: [BaseItem]) -> some View {
        let parts = prefs.cardParts
        let keepsHeights = parts.cover && prefs.coverFormat == .original
        let view = ViewConfig(
            id: "recent", name: "", type: .cards, cover: parts.cover ? "cover" : nil, coverFormat: prefs.coverFormat)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(prefs.days(of: items)) { day in
                    if !day.title.isEmpty { SectionTitle(day.title).padding(.top, 10) }
                    CardGrid(
                        items: day.items, columns: prefs.cardColumns, keepsHeights: keepsHeights,
                        coverURL: keepsHeights ? { model.homeCoverURL($0, loadsWeb: loadsWebImages) } : nil
                    ) { item in
                        ItemCard(
                            item: item, fields: parts.content ? [ShownFields.content] : [], cover: parts.cover ? model.homeCoverURL(item, loadsWeb: loadsWebImages) : nil,
                            view: view, source: model.noteSource(item, parts))
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 10)
        }
        .animation(Theme.motion, value: items.map(\.id))
        .animation(Theme.motion, value: prefs)
    }

    private func table(_ items: [BaseItem]) -> some View {
        let parts = prefs.tableParts
        let dates = (parts.date ? ["modified"] : []) + (parts.created ? ["created"] : [])
        let view = ViewConfig(id: "recent", name: "", type: .table, show: dates)
        return TableLayout(
            node: nil, view: view, config: nil, items: items, days: prefs.days(of: items), showsCover: parts.cover,
            source: parts.base ? { model.noteSource($0, NoteParts(date: false)) } : nil,
            refresh: { [model] in await model.reloadEverything() })
            .dynamicTypeSize(...Theme.cardTypeLimit)
    }

    private func excerpt(_ item: BaseItem) -> String? {
        guard prefs.listParts.content else { return nil }
        let text = item.plainExcerpt
        return text.isEmpty ? nil : text
    }
}
