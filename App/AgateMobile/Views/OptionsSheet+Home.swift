import SwiftUI
import VaultKit

// Home's and Recent's options, a page each, kept for each vault on this
// iPhone and applied at once.

/// Home's: the bases' folders, then the recent notes.
struct HomeOptionsPage: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let prefs = model.homePrefs
        OptionsForm {
            SegmentSection(
                title: String(localized: "Bases"), options: [2, 3], selection: model.homePref(\.folderColumns),
                symbol: { $0 == 2 ? "square.grid.2x2" : "square.grid.3x3" },
                name: { $0 == 2 ? String(localized: "Large") : String(localized: "Small") })
            OptionsSection {
                Toggle("Base Colors", systemImage: "paintpalette", isOn: model.homePref(\.showsBaseColors))
                if !model.favoriteBases.isEmpty || !model.categoryNames.isEmpty {
                    PickLine(
                        title: String(localized: "Show Collections As"), symbol: "rectangle.split.3x1",
                        values: HomePrefs.collectionTabsStyles, selection: model.homePref(\.collectionTabs)) { $0.title }
                }
            }
            OptionsSection(title: String(localized: "Recent")) {
                Toggle("Show on Home", systemImage: "eye", isOn: model.homePref(\.showsRecent))
                if prefs.showsRecent {
                    RecentSortLine()
                    if prefs.homeParts.cover {
                        PickLine(
                            title: String(localized: "Cover Format"), symbol: "aspectratio", values: HomePrefs.homeCoverFormats,
                            selection: model.homePref(\.homeCoverFormat)) { $0.fullTitle }
                    }
                    PickLine(
                        title: String(localized: "Card Size"), symbol: "rectangle.expand.diagonal", values: HomeCardSize.allCases,
                        selection: model.homePref(\.homeCardSize)) { $0.title }
                }
            }
            if prefs.showsRecent {
                NotePartsSection(parts: model.homePref(\.homeParts))
            }
        }
    }
}

/// Recent's, as a view's: its layout, then what it has.
struct RecentOptionsPage: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let prefs = model.homePrefs
        let layout = prefs.recentLayout
        OptionsForm {
            // Not in an animation: two layouts at once would both scroll.
            LayoutSection(selection: model.homePref(\.recentLayout, animated: false))
            OptionsSection {
                RecentSortLine()
                Toggle("Group by Date", systemImage: "calendar.day.timeline.left", isOn: model.homePref(\.groupsByDate))
                switch layout {
                case .list: RowSizeLine(selection: model.homePref(\.recentRowSize))
                case .cards:
                    if prefs.cardParts.cover {
                        PickLine(
                            title: String(localized: "Cover Format"), symbol: "aspectratio", values: CoverFormat.allCases,
                            selection: model.homePref(\.coverFormat)) { $0.fullTitle }
                    }
                    CardColumnsLine(selection: model.homePref(\.cardColumns))
                case .table: EmptyView()
                }
            }
            NotePartsSection(
                parts: model.homePref(\.recentParts), isTable: layout == .table,
                hasContent: layout == .cards || layout == .list && prefs.recentRowSize == .large)
        }
    }
}

private struct RecentSortLine: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        PickLine(
            title: String(localized: "Sort By"), symbol: "arrow.up.arrow.down", values: HomePrefs.Sort.allCases,
            selection: model.homePref(\.sort)) { $0.title }
    }
}

extension MobileModel {
    /// One of these options, changed in place.
    fileprivate func homePref<Value>(_ path: WritableKeyPath<HomePrefs, Value>, animated: Bool = true) -> Binding<Value> {
        Binding(
            get: { self.homePrefs[keyPath: path] },
            set: { value in
                var prefs = self.homePrefs
                prefs[keyPath: path] = value
                withAnimation(animated ? Theme.motion : nil) { self.homePrefs = prefs }
            })
    }
}
