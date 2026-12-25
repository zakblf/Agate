import SwiftUI
import VaultKit

// The Options, as the system's menus: Home's, a base's, and a view's, also
// under its tab held. What a menu can't hold, a value to type or lines to
// move, opens in a sheet (`OptionsSheet`), and its line ends with "…".

/// A line of a menu: its symbol, its name, and what it is now under it.
struct MenuLine: View {
    let title: String
    var value: String?
    let symbol: String

    var body: some View {
        Text(title)
        if let value { Text(value) }
        Image(systemName: symbol)
    }
}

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
            MenuLine(title: title, value: name(selection), symbol: symbol)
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
                MenuPicker(
                    title: String(localized: "Columns"), symbol: "square.grid.3x2", values: [2, 3],
                    selection: model.homePref(\.folderColumns)) { "\($0)" }
            }
        } label: {
            RoundIcon(systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Options")
    }
}

/// Recent's own page has the same, without what is about Home.
struct RecentOptionsMenu: View {
    var body: some View {
        Menu {
            RecentSortPicker()
            Section("Cards Show") { RecentCardToggles() }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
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

// MARK: A base

/// A base's options, on its page: its views, each with its own, its fields
/// and templates, then what its menu has on Home.
struct BaseOptionButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let addFiles: () -> Void

    var body: some View {
        // One behind a padlock can only be unlocked or thrown away.
        if model.canOpen(node) {
            let views = model.config(of: node)?.views ?? [.defaultList]
            Section {
                Menu("Views", systemImage: "square.stack") {
                    Section {
                        ForEach(views) { view in
                            Menu {
                                ViewOptionButtons(node: node, view: view)
                            } label: {
                                IconMenuLabel(title: view.name, icon: view.iconChoice)
                            }
                        }
                    }
                    Section {
                        Menu("New View", systemImage: "plus") { NewViewButtons(node: node) }
                        if views.count > 1 {
                            Button("Reorder Views…", systemImage: "arrow.up.arrow.down") { open(.views) }
                        }
                    }
                }
                Button("Fields…", systemImage: "list.bullet.rectangle") { open(.baseFields) }
                Button("Note Templates…", systemImage: "doc.text") { open(.templates) }
            }
        }
        BaseActionButtons(node: node, addFiles: addFiles)
    }

    private func open(_ page: OptionsPage) { model.options.open(node.id, at: page) }
}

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

// MARK: A view

/// A view's options: its name and icon, its layout, fields, filter, sort
/// and group, then copying or deleting it.
struct ViewOptionButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = model.config(of: node)
        Group {
            Section {
                Button("Rename View…", systemImage: "pencil") { model.basePrompt = .renameView(view.id, base: node.id) }
                Button("Icon…", systemImage: "face.smiling") { open(.viewIcon) }
            }
            Section {
                layout
                shownFields(config)
                Button { open(.filter) } label: {
                    MenuLine(title: String(localized: "Filter…"), value: view.filterSummary(in: config), symbol: "line.3.horizontal.decrease")
                }
                Button { open(.sort) } label: {
                    MenuLine(title: String(localized: "Sort…"), value: view.sortSummary(in: config), symbol: "arrow.up.arrow.down")
                }
                choice(view.type == .cards ? .columns : .group)
            }
            Section {
                Button("Duplicate View", systemImage: "plus.square.on.square") {
                    Task { await model.duplicateView(view.id, of: node) }
                }
                Button("Delete View…", systemImage: "trash", role: .destructive) {
                    model.basePrompt = .deleteView(view.id, base: node.id)
                }
                .disabled((config?.views.count ?? 1) < 2)
            }
        }
        .toggleStyle(.automatic)
    }

    /// The sheet is about the view open.
    private func open(_ page: OptionsPage) {
        withAnimation(Theme.motion) { model.selectView(view.id, in: node) }
        model.options.open(node.id, at: page)
    }

    private func change(_ apply: @escaping @Sendable (inout ViewConfig) -> Void) {
        Task { await model.updateView(view.id, of: node, apply) }
    }

    // MARK: Layout

    /// The layouts, then what the chosen one has.
    private var layout: some View {
        Menu {
            Section {
                Picker("Layout", selection: Binding(
                    get: { view.type },
                    set: { type in Task { await model.setLayout(type, of: view.id, in: node) } }
                )) {
                    ForEach(ViewType.layouts, id: \.self) { Label($0.defaultName, systemImage: $0.symbol) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                switch view.layout {
                case .cards, .board: cards
                case .table:
                    Toggle("Show Totals", systemImage: "sum", isOn: Binding(
                        get: { view.showsTotals == true },
                        set: { isOn in change { $0.showsTotals = isOn ? true : nil } }))
                case .list, .checklist:
                    choice(.checkbox)
                    if view.layout == .checklist {
                        Toggle("Hide Checked", systemImage: "eye.slash", isOn: Binding(
                            get: { view.hideChecked == true },
                            set: { isOn in change { $0.hideChecked = isOn ? true : nil } }))
                    }
                }
            }
        } label: {
            MenuLine(title: String(localized: "Layout"), value: view.type.defaultName, symbol: view.type.symbol)
        }
    }

    @ViewBuilder
    private var cards: some View {
        choice(.cover, title: String(localized: "Card Preview"))
        if view.cover != nil {
            pick(String(localized: "Cover Format"), "aspectratio", CoverFormat.allCases, view.coverFormat ?? .landscape) { format in
                change { view in
                    view.coverFormat = format
                    view.coverRatio = nil
                    view.coverSize = nil
                }
            } name: { format in
                format == .original ? format.title : "\(format.title) \(format.ratioLabel)"
            }
        }
        pick(String(localized: "Field Style"), "list.bullet.rectangle", FieldStyle.allCases, view.shownFieldStyle) { style in
            change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style }
        } name: { $0.title }
        // How many fill this iPhone's width: the Mac's own counts are for
        // its wider window.
        if view.isBoard {
            pick(String(localized: "Columns per Screen"), "rectangle.split.3x1", [1, 2, 3], model.columnsPerScreen(view.id, in: node)) {
                model.setColumnsPerScreen($0, of: view.id, in: node)
            } name: { "\($0)" }
        } else {
            pick(String(localized: "Columns"), "square.grid.3x2", [1, 2, 3], model.cardsPerRow(view.id, in: node)) {
                model.setCardsPerRow($0, of: view.id, in: node)
            } name: { "\($0)" }
        }
    }

    private func pick<Value: Hashable>(
        _ title: String, _ symbol: String, _ values: [Value], _ current: Value,
        set: @escaping (Value) -> Void, name: @escaping (Value) -> String
    ) -> some View {
        MenuPicker(title: title, symbol: symbol, values: values, selection: Binding(get: { current }, set: set), name: name)
    }

    // MARK: Fields

    /// The fields the view shows, checked; Content, the start of a note's
    /// text, first on the layouts that can show it.
    private func shownFields(_ config: BaseConfig?) -> some View {
        let shown = Set(ShownFields.fields(for: view, config: config).map(\.id))
        return Menu {
            Section {
                if view.canShowContent {
                    Toggle("Content", systemImage: "text.alignleft", isOn: Binding(
                        get: { view.isContentShown },
                        set: { _ in Task { await model.toggleContent(in: view.id, of: node) } }))
                }
                ForEach(ViewEngine.allFields(config).filter { $0.id != "title" }) { field in
                    Toggle(field.name, systemImage: field.type.symbol, isOn: Binding(
                        get: { shown.contains(field.id) },
                        set: { _ in Task { await model.toggleShown(field.id, in: view.id, of: node) } }))
                }
            }
            .menuActionDismissBehavior(.disabled)
            if shown.count > 1 {
                Section {
                    Button("Reorder Fields…", systemImage: "arrow.up.arrow.down") { open(.fields) }
                }
            }
        } label: {
            let count = shown.count + (view.isContentShown ? 1 : 0)
            MenuLine(title: String(localized: "Visible Fields"), value: String(localized: "\(count) shown"), symbol: "eye")
        }
    }

    /// The fields one setting of the view can be, the one it is checked.
    private func choice(_ choice: ViewChoice, title: String? = nil) -> some View {
        let config = model.config(of: node)
        let candidates = ViewEngine.allFields(config).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        return Menu {
            Picker(title ?? choice.title, selection: Binding(
                get: { view[keyPath: choice.keyPath] },
                set: { id in change { $0[keyPath: choice.keyPath] = id } }
            )) {
                Text("None").tag(String?.none)
                ForEach(candidates) { field in
                    Label(field.name, systemImage: field.type.symbol).tag(String?.some(field.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if candidates.isEmpty, choice == .columns {
                // Columns are the options of a Select field.
                Button("Add a Select Field…", systemImage: "plus") { open(.baseFields) }
            }
        } label: {
            MenuLine(title: title ?? choice.title, value: choice.value(of: view, in: config), symbol: choice.symbol)
        }
    }
}
