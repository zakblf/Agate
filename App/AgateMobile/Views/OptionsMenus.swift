import SwiftUI
import VaultKit

// The Options short enough for one of the system's menus: Home's, Recent's
// and those of a view's tab held. A base's are a sheet (`OptionsSheet`).

/// A line of a menu that opens its values, the one it has checked and under
/// its name: a menu's own picker does not say it.
struct MenuPicker<Value: Hashable>: View {
    let title: String
    let symbol: String
    let values: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(values, id: \.self) { Text(name($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(title)
            Text(name(selection))
            Image(systemName: symbol)
        }
    }
}

// MARK: Home

/// Home's options, under the name of the part of the page each is about:
/// the recent notes, then the bases. Kept for each vault, applied at once,
/// the menu open until a tap beside it.
struct HomeOptionsMenu: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        Menu {
            Section("Recent") {
                PrefToggle(title: "Show on Home", symbol: "eye", path: \.showsRecent)
                if model.homePrefs.showsRecent {
                    RecentSortPicker()
                    Menu("Cards Show", systemImage: "text.below.photo") { RecentCardToggles() }
                }
            }
            Section("Bases") {
                FolderSizePicker()
            }
        } label: {
            RoundIcon(systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Options")
    }
}

/// The size of the folders, two to a row or three, as two buttons side by
/// side.
private struct FolderSizePicker: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        ControlGroup {
            choice("Large", symbol: "square.grid.2x2", columns: 2)
            choice("Small", symbol: "square.grid.3x3", columns: 3)
        }
        .controlGroupStyle(.menu)
    }

    private func choice(_ title: LocalizedStringKey, symbol: String, columns: Int) -> some View {
        let chosen = model.homePref(\.folderColumns)
        return Toggle(isOn: Binding { chosen.wrappedValue == columns } set: { _ in chosen.wrappedValue = columns }) {
            Label(title, systemImage: symbol)
        }
        .toggleStyle(.automatic)
        .menuActionDismissBehavior(.disabled)
    }
}

/// Recent's own page has the same, without what is about Home.
struct RecentOptionsMenu: View {
    var body: some View {
        Menu {
            RecentSortPicker()
            Section("Cards Show") { RecentCardToggles() }
        } label: {
            RoundIcon(systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Options")
    }
}

private struct RecentSortPicker: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        MenuPicker(
            title: String(localized: "Sort By"), symbol: "arrow.up.arrow.down", values: HomePrefs.Sort.allCases,
            selection: model.homePref(\.sort)) { $0.title }
    }
}

/// What the cards of the recent notes say.
private struct RecentCardToggles: View {
    var body: some View {
        PrefToggle(title: "Title", symbol: "textformat", path: \.showsTitle)
        PrefToggle(title: "Base", symbol: "square.stack", path: \.showsBase)
        PrefToggle(title: "Date", symbol: "calendar", path: \.showsDate)
        PrefToggle(title: "Excerpt", symbol: "text.alignleft", path: \.showsExcerpt)
    }
}

private struct PrefToggle: View {
    @Environment(MobileModel.self) private var model
    let title: LocalizedStringKey
    let symbol: String
    let path: WritableKeyPath<HomePrefs, Bool>

    var body: some View {
        Toggle(isOn: model.homePref(path)) { Label(title, systemImage: symbol) }
            // The app's own is not one a menu can draw.
            .toggleStyle(.automatic)
            .menuActionDismissBehavior(.disabled)
    }
}

extension MobileModel {
    /// One of Home's options, changed in place.
    fileprivate func homePref<Value>(_ path: WritableKeyPath<HomePrefs, Value>) -> Binding<Value> {
        Binding(
            get: { self.homePrefs[keyPath: path] },
            set: { value in
                var prefs = self.homePrefs
                prefs[keyPath: path] = value
                withAnimation(Theme.motion) { self.homePrefs = prefs }
            })
    }
}

// MARK: A view

/// A new view, of one of the layouts.
struct NewViewButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        ForEach(ViewType.layouts, id: \.self) { type in
            Button(type.defaultName, systemImage: type.symbol) {
                Task { await model.addView(type, to: node) }
            }
        }
    }
}

/// A view's menu, under its tab held: its page of Options, and what is done
/// at once.
struct ViewButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        Button("View Options", systemImage: "slider.horizontal.3") { model.options.open(node.id, at: .view(view.id)) }
        Button("Rename View…", systemImage: "pencil") { model.basePrompt = .renameView(view.id, base: node.id) }
        Button("Duplicate View", systemImage: "plus.square.on.square") {
            Task { await model.duplicateView(view.id, of: node) }
        }
        // A base keeps at least one view.
        if (model.config(of: node)?.views.count ?? 1) > 1 {
            Divider()
            Button("Delete View…", systemImage: "trash", role: .destructive) {
                model.basePrompt = .deleteView(view.id, base: node.id)
            }
        }
    }
}
