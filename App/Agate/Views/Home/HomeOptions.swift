import SwiftUI
import VaultKit

// Home's and Recent's options, a page each, kept for each vault and
// applied at once.

/// Home's: the bases' folders, then the recent notes.
struct HomeOptionsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        OptionsForm {
            OptionsSection(title: String(localized: "Bases")) {
                SegmentLine(
                    label: String(localized: "Bases"), options: [2, 3], selection: model.homePref(\.folderColumns)
                ) { $0 == 2 ? String(localized: "Large") : String(localized: "Small") }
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
    @Environment(AppModel.self) private var model

    var body: some View {
        let layout = model.homePrefs.recentLayout
        OptionsForm {
            OptionsSection {
                LayoutLine(selection: model.homePref(\.recentLayout))
            }
            OptionsSection {
                RecentSortLine()
                if layout == .list { RowSizeLine(selection: model.homePref(\.recentRowSize)) }
            }
            OptionsSection(title: String(localized: "Show")) {
                Toggle("Base", systemImage: "square.stack", isOn: model.homePref(\.showsBase))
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
    @Environment(AppModel.self) private var model

    var body: some View {
        PickLine(
            title: String(localized: "Sort By"), symbol: "arrow.up.arrow.down", values: HomePrefs.Sort.allCases,
            selection: model.homePref(\.sort)) { $0.title }
    }
}

extension AppModel {
    /// One of these options, changed in place.
    fileprivate func homePref<Value>(_ path: WritableKeyPath<HomePrefs, Value>) -> Binding<Value> {
        Binding(
            get: { self.homePrefs[keyPath: path] },
            set: { value in withAnimation(Theme.motion) { self.homePrefs[keyPath: path] = value } })
    }
}
