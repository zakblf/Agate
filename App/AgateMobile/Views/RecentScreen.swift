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
                ProgressView()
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
        return List(items) { item in
            let open = { router.open(.note(item.id)) }
            Button(action: open) {
                NoteRow(
                    item: item, fields: [], image: model.recentCover(item, loadsWeb: loadsWebImages), size: size,
                    isChecked: false, source: model.noteSource(item, prefs), excerpt: excerpt(item), open: open)
            }
            .buttonStyle(.plain)
            .frame(minHeight: size == .compact ? 68 : Theme.buttonSize)
            .noteLine(item)
        }
        .noteList()
        .animation(Theme.motion, value: items.map(\.id))
    }

    private func cards(_ items: [BaseItem]) -> some View {
        let view = ViewConfig(id: "recent", name: "", type: .cards, showsContent: prefs.showsExcerpt)
        return ScrollView {
            CardGrid(items: items, columns: prefs.recentColumns) { item in
                ItemCard(
                    item: item, fields: [], cover: model.recentCover(item, loadsWeb: loadsWebImages), view: view,
                    source: model.noteSource(item, prefs), isUniform: true)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 10)
        }
        .animation(Theme.motion, value: items.map(\.id))
        .animation(Theme.motion, value: prefs)
    }

    private func table(_ items: [BaseItem]) -> some View {
        let date = prefs.sort == .created ? "created" : "modified"
        let view = ViewConfig(id: "recent", name: "", type: .table, show: prefs.showsDate ? [date] : [])
        return TableLayout(
            node: nil, view: view, config: nil, items: items,
            source: prefs.showsBase ? { model.noteSource($0, prefs, showsDate: false) } : nil,
            refresh: { [model] in await model.reloadEverything() })
            .dynamicTypeSize(...Theme.cardTypeLimit)
    }

    private func excerpt(_ item: BaseItem) -> String? {
        guard prefs.showsExcerpt else { return nil }
        let text = item.plainExcerpt
        return text.isEmpty ? nil : text
    }
}
