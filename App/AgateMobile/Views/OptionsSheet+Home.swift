import SwiftUI
import VaultKit

// Home's and Recent's options, a page each, kept for each vault on this
// iPhone and applied at once.

/// Home's: the bases' folders, then the recent notes.
struct HomeOptionsPage: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        OptionsForm {
            SegmentSection(
                title: String(localized: "Bases"), options: [2, 3], selection: model.homePref(\.folderColumns),
                symbol: { $0 == 2 ? "square.grid.2x2" : "square.grid.3x3" },
                name: { $0 == 2 ? String(localized: "Large") : String(localized: "Small") })
            if !model.favoriteBases.isEmpty || !model.categoryNames.isEmpty {
                OptionsSection {
                    PickLine(
                        title: String(localized: "Show Collections As"), symbol: "rectangle.split.3x1",
                        values: HomePrefs.collectionTabsStyles, selection: model.homePref(\.collectionTabs)) { $0.title }
                }
            }
            OptionsSection(title: String(localized: "Recent")) {
                Toggle("Show on Home", systemImage: "eye", isOn: model.homePref(\.showsRecent))
                if model.homePrefs.showsRecent { RecentSortLine() }
            }
        }
    }
}

/// Recent's, as a view's: its layout, then what it has.
struct RecentOptionsPage: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        let layout = model.homePrefs.recentLayout
        OptionsForm {
            // Not in an animation: two layouts at once would both scroll.
            LayoutSection(selection: model.homePref(\.recentLayout, animated: false))
            OptionsSection {
                RecentSortLine()
                switch layout {
                case .list: RowSizeLine(selection: model.homePref(\.recentRowSize))
                case .cards: CardColumnsLine(selection: model.homePref(\.recentColumns))
                case .table: EmptyView()
                }
            }
            OptionsSection(title: String(localized: "Show")) {
                Toggle("Base", systemImage: "cylinder.split.1x2", isOn: model.homePref(\.showsBase))
                Toggle("Date", systemImage: "calendar", isOn: model.homePref(\.showsDate))
                // Neither a table nor a compact line has the room.
                if layout == .cards || layout == .list && model.homePrefs.recentRowSize == .large {
                    Toggle("Excerpt", systemImage: "text.alignleft", isOn: model.homePref(\.showsExcerpt))
                }
            }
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
