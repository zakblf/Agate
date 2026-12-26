import SwiftUI
import VaultKit

/// The base's views: a tap opens one's options and shows it, holding one
/// moves it.
struct ViewsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let views = model.config(of: node)?.views ?? [.defaultList]
        OptionsForm {
            OptionsSection(hint: views.count > 1 ? String(localized: "Hold a view to move it.") : nil) {
                ForEach(views) { view in
                    PageLine(title: view.name, value: view.type.defaultName, page: .view(view.id)) {
                        IconGlyph(icon: view.iconChoice)
                    }
                }
                .movable { ids in
                    Task { await model.orderViews(ids, of: node) }
                }
            }
            OptionsSection {
                MenuLine(title: String(localized: "New View"), symbol: "plus") { NewViewButtons(node: node) }
            }
        }
    }
}

/// A view's options: its layout, the notes it shows and how, what the
/// layout has, then the view itself.
struct ViewPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = model.config(of: node)
        OptionsForm {
            Section {
                SegmentPicker(
                    options: ViewType.layouts,
                    selection: Binding(
                        get: { view.type },
                        set: { type in Task { await model.setLayout(type, of: view.id, in: node) } }),
                    symbol: { $0.symbol }, title: { $0.defaultName })
                    .dynamicTypeSize(...Theme.controlTypeLimit)
                    .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.clear)
            OptionsSection {
                PageLine(String(localized: "Visible Fields"), symbol: "eye", value: shownCount(config), page: .fields)
                PageLine(
                    String(localized: "Filter"), symbol: "line.3.horizontal.decrease",
                    value: view.filterSummary(in: config) ?? String(localized: "None"), page: .filter)
                PageLine(
                    String(localized: "Sort"), symbol: "arrow.up.arrow.down",
                    value: view.sortSummary(in: config) ?? String(localized: "None"), page: .sort)
                choice(view.type == .cards ? .columns : .group)
            }
            OptionsSection { layoutOptions }
            OptionsSection {
                ActionLine(String(localized: "Rename View…"), symbol: "pencil") {
                    model.basePrompt = .renameView(view.id, base: node.id)
                }
                NavigationLink(value: OptionsPage.viewIcon) {
                    LabeledContent {
                        IconGlyph(icon: view.iconChoice)
                    } label: {
                        Label("Icon", systemImage: "face.smiling")
                    }
                }
                ActionLine(String(localized: "Duplicate View"), symbol: "plus.square.on.square") {
                    // The copy shows, so this page is no longer about the
                    // view open.
                    model.options.back()
                    Task { await model.duplicateView(view.id, of: node) }
                }
            }
            // A base keeps at least one view.
            if (config?.views.count ?? 1) > 1 {
                OptionsSection {
                    DeleteLine(String(localized: "Delete View…")) { model.basePrompt = .deleteView(view.id, base: node.id) }
                }
            }
        }
    }

    private func shownCount(_ config: BaseConfig?) -> String {
        let count = ShownFields.fields(for: view, config: config).count + (view.isContentShown ? 1 : 0)
        return String(localized: "\(count) shown")
    }

    private func change(_ apply: @escaping @Sendable (inout ViewConfig) -> Void) {
        Task { await model.updateView(view.id, of: node, apply) }
    }

    // MARK: What the layout has

    @ViewBuilder
    private var layoutOptions: some View {
        switch view.layout {
        case .cards, .board: cards
        case .table:
            Toggle("Show Totals", systemImage: "sum", isOn: Binding(
                get: { view.showsTotals == true },
                set: { isOn in change { $0.showsTotals = isOn ? true : nil } }))
        case .list, .checklist:
            pick(String(localized: "Row Size"), "rectangle.grid.1x2", RowSize.allCases, view.rowSize ?? .large) { size in
                change { $0.rowSize = size == .large ? nil : size }
            } name: { $0 == .large ? String(localized: "Large") : String(localized: "Compact") }
            rowImage
            choice(.checkbox)
            if view.layout == .checklist {
                Toggle("Hide Checked", systemImage: "eye.slash", isOn: Binding(
                    get: { view.hideChecked == true },
                    set: { isOn in change { $0.hideChecked = isOn ? true : nil } }))
            }
        }
    }

    /// The picture a List's lines start with: one of the base's fields, the
    /// first Image one until another, or None, is picked.
    private var rowImage: some View {
        let config = model.config(of: node)
        let current = view.rowImage(in: config)
        let title = String(localized: "Image")
        return MenuLine(
            title: title, symbol: ViewChoice.cover.symbol,
            value: current.map { ViewEngine.field($0, in: config).name } ?? String(localized: "None")
        ) {
            Picker(title, selection: Binding(
                get: { current },
                set: { id in
                    change { view in
                        view.showsImage = id == nil ? false : nil
                        if let id { view.cover = id }
                    }
                }
            )) {
                Text("None").tag(String?.none)
                ForEach(candidates(for: .cover, in: config)) { field in
                    Label(field.name, systemImage: field.type.symbol).tag(String?.some(field.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    /// The fields one setting of the view can be.
    private func candidates(for choice: ViewChoice, in config: BaseConfig?) -> [FieldDefinition] {
        ViewEngine.allFields(config).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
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
        pick(String(localized: "Field Style"), "list.bullet.rectangle", FieldStyle.allCases, view.shownFieldStyle) { style in
            change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style }
        } name: { $0.title }
    }

    private func pick<Value: Hashable>(
        _ title: String, _ symbol: String, _ values: [Value], _ current: Value,
        set: @escaping (Value) -> Void, name: @escaping (Value) -> String
    ) -> some View {
        PickLine(title: title, symbol: symbol, values: values, selection: Binding(get: { current }, set: set), name: name)
    }

    /// The fields one setting of the view can be, the one it is checked.
    private func choice(_ choice: ViewChoice, title: String? = nil) -> some View {
        let config = model.config(of: node)
        let candidates = candidates(for: choice, in: config)
        return MenuLine(title: title ?? choice.title, symbol: choice.symbol, value: choice.value(of: view, in: config)) {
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
                Button("Add a Select Field…", systemImage: "plus") { model.options.push(.baseFields) }
            }
        }
    }
}

/// The view's icon: an emoji or a symbol, saved at each pick. The
/// layout's own symbol, or Use Layout Icon, lets it follow the layout
/// again.
struct ViewIconPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        IconPicker(current: view.iconChoice.text) { icon in
            Task { await model.updateView(view.id, of: node) { $0.icon = icon == $0.type.symbol ? nil : icon } }
        }
        .toolbar {
            if view.icon != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Use Layout Icon", systemImage: "arrow.counterclockwise") {
                        Task { await model.updateView(view.id, of: node) { $0.icon = nil } }
                    }
                }
            }
        }
    }
}
