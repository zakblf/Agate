import SwiftUI
import VaultKit

// Home's and Recent's options, a page each, kept for each vault and
// applied at once.

/// Home's: the bases' folders, then the recent notes.
struct HomeOptionsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let prefs = model.homePrefs
        OptionsForm {
            OptionsSection(title: String(localized: "Bases")) {
                SizeLine(
                    title: String(localized: "Folder Size"), symbol: "folder", range: HomePrefs.folderWidths,
                    size: model.homePref(\.folderWidth))
                Toggle("Base Colors", systemImage: "paintpalette", isOn: model.homePref(\.showsBaseColors))
                if !model.favoriteBases.isEmpty || !model.categoryNames.isEmpty {
                    PageLine(.homeCollections, symbol: "rectangle.split.3x1", value: prefs.collectionTabs.title)
                }
            }
            OptionsSection(title: String(localized: "Recent")) {
                Toggle("Show on Home", systemImage: "eye", isOn: model.homePref(\.showsRecent))
                if prefs.showsRecent {
                    RecentSortLine()
                    if prefs.homeParts.cover {
                        PageLine(.homeCoverFormat, symbol: "aspectratio", value: prefs.homeCoverFormat.title)
                    }
                    PageLine(.homeCardSize, symbol: "rectangle.expand.diagonal", value: prefs.homeCardSize.title)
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
    @Environment(AppModel.self) private var model

    var body: some View {
        let prefs = model.homePrefs
        let layout = prefs.recentLayout
        OptionsForm {
            LayoutPicker(selection: model.homePref(\.recentLayout))
        } content: {
            OptionsSection {
                RecentSortLine()
                Toggle("Group by Date", systemImage: "calendar.day.timeline.left", isOn: model.homePref(\.groupsByDate))
                switch layout {
                case .list: PageLine(.recentRowSize, symbol: "rectangle.grid.1x2", value: prefs.recentRowSize.title)
                case .cards:
                    if prefs.cardParts.cover {
                        PageLine(.recentCoverFormat, symbol: "aspectratio", value: prefs.coverFormat.title)
                    }
                    StepLine(
                        title: String(localized: "Columns"), symbol: "square.grid.3x2", range: ViewConfig.columnCounts,
                        selection: model.homePref(\.cardColumns))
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
    @Environment(AppModel.self) private var model

    var body: some View {
        PageLine(.recentSort, symbol: "arrow.up.arrow.down", value: model.homePrefs.sort.title)
    }
}

extension AppModel {
    /// One of these options, changed in place.
    func homePref<Value>(_ path: WritableKeyPath<HomePrefs, Value>) -> Binding<Value> {
        Binding(
            get: { self.homePrefs[keyPath: path] },
            set: { value in withAnimation(Theme.motion) { self.homePrefs[keyPath: path] = value } })
    }
}
