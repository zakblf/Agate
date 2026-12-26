import SwiftUI
import VaultKit

/// The base's views: a click shows one and opens its options, a drag
/// moves it.
struct ViewsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let views = base.config?.views ?? [.defaultList]
        OptionsForm {
            OptionsSection(hint: views.count > 1 ? String(localized: "Drag a view to move it.") : nil) {
                ForEach(views) { view in
                    PageLine(title: view.name, value: view.type.defaultName, page: .view, willOpen: { window.selectView(view.id) }) {
                        IconImage(icon: view.iconChoice, style: AnyShapeStyle(Theme.secondaryText), size: 14)
                    }
                    .contextMenu { MenuEntriesView(entries: model.viewMenu(for: view, views: views)) }
                }
                .movable { ids in
                    model.updateConfig(of: base) { config in
                        config.views.sort { (ids.firstIndex(of: $0.id) ?? 0) < (ids.firstIndex(of: $1.id) ?? 0) }
                    }
                }
            }
            OptionsSection {
                Menu {
                    ForEach(ViewType.layouts, id: \.self) { type in
                        Button(type.defaultName, systemImage: type.symbol) {
                            model.addView(type)
                            window.optionsPath.append(.view)
                        }
                    }
                } label: {
                    Label("New View", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            }
        }
    }
}

/// A view's options: its layout, the notes it shows and how, what the
/// layout has, then the view itself.
struct ViewPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = base.config
        let shown = ShownFields.ids(for: view, config: config).count + (view.isContentShown ? 1 : 0)
        OptionsForm {
            OptionsSection {
                LayoutLine(selection: Binding(
                    get: { view.type },
                    set: { type in withAnimation(Theme.motion) { model.setLayout(type, of: view) } }))
            }
            OptionsSection {
                PageLine(String(localized: "Visible Fields"), symbol: "eye", value: String(localized: "\(shown) shown"), page: .fields)
                PageLine(
                    String(localized: "Filter"), symbol: "line.3.horizontal.decrease",
                    value: view.filterSummary(in: config) ?? String(localized: "None"), page: .filter)
                PageLine(
                    String(localized: "Sort"), symbol: "arrow.up.arrow.down",
                    value: view.sortSummary(in: config) ?? String(localized: "None"), page: .sort)
                choice(view.type == .cards ? .columns : .group)
            }
            OptionsSection {
                layoutOptions
                PickLine(
                    title: String(localized: "Open Notes"), symbol: "rectangle.righthalf.inset.filled", values: [false, true],
                    selection: Binding(get: { view.open == .full }, set: { full in change { $0.open = full ? .full : nil } })
                ) { $0 ? String(localized: "Full Page") : String(localized: "Beside the View") }
            }
            OptionsSection {
                ActionLine(String(localized: "Rename View…"), symbol: "pencil") {
                    window.optionsPath = []
                    model.sheet = .name(.renameView(view))
                }
                PageLine(title: String(localized: "Icon"), page: .viewIcon) {
                    IconImage(icon: view.iconChoice, style: AnyShapeStyle(Theme.secondaryText), size: 14)
                }
                ActionLine(String(localized: "Duplicate View"), symbol: "plus.square.on.square") {
                    window.optionsPath = OptionsPage.views.path
                    model.duplicateView(view)
                }
            }
            // A base keeps at least one view.
            if (config?.views.count ?? 1) > 1 {
                OptionsSection {
                    ActionLine(String(localized: "Delete View"), symbol: "trash", isDestructive: true) {
                        window.optionsPath = OptionsPage.views.path
                        model.deleteView(view)
                    }
                }
            }
        }
    }

    private func change(_ apply: (inout ViewConfig) -> Void) {
        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply(apply)
    }

    // MARK: What the layout has

    @ViewBuilder
    private var layoutOptions: some View {
        // The same first line in every layout.
        choice(.cover)
        switch view.layout {
        case .cards, .board: cards
        case .table:
            Toggle("Show Totals", systemImage: "sum", isOn: Binding(
                get: { view.showsTotals == true },
                set: { isOn in change { $0.showsTotals = isOn ? true : nil } }))
        case .list, .checklist:
            RowSizeLine(selection: Binding(
                get: { view.rowSize ?? .large },
                set: { size in change { $0.rowSize = size == .large ? nil : size } }))
            choice(.checkbox)
            if view.layout == .checklist {
                Toggle("Hide Checked", systemImage: "eye.slash", isOn: Binding(
                    get: { view.hideChecked == true },
                    set: { isOn in change { $0.hideChecked = isOn ? true : nil } }))
            }
        }
    }

    @ViewBuilder
    private var cards: some View {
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
        if view.isBoard { boardCardSize } else { columns }
        pick(String(localized: "Field Style"), "list.bullet.rectangle", FieldStyle.allCases, view.shownFieldStyle) { style in
            change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style }
        } name: { $0.title }
    }

    /// How many cards fill the view's width. A pick replaces the card
    /// size of earlier builds, which stood for a number of columns.
    private var columns: some View {
        pick(String(localized: "Columns"), "square.grid.3x2", Array(ViewConfig.columnCounts), view.columnCount) { count in
            change { view in
                view.cardsPerRow = count == ViewConfig.defaultColumnCount ? nil : count
                view.cardWidth = nil
            }
        } name: { "\($0)" }
    }

    /// How wide a board's cards are, from the narrowest to the widest.
    private var boardCardSize: some View {
        let widths = BoardController.cardWidths
        let width = view.cardWidth(default: BoardController.defaultCardWidth)
        let notch = widths.indices.min { abs(widths[$0] - width) < abs(widths[$1] - width) } ?? 0
        return LabeledContent {
            Slider(value: Binding(get: { Double(notch) }, set: { picked in
                let picked = Int(picked.rounded())
                guard picked != notch else { return }
                change { $0.cardWidth = widths[picked] == Double(BoardController.defaultCardWidth) ? nil : widths[picked] }
            }), in: 0...Double(widths.count - 1))
            .labelsHidden()
            .frame(width: 130)
            .accessibilityLabel("Card Size")
        } label: {
            Label("Card Size", systemImage: "arrow.left.and.right.square")
        }
    }

    private func pick<Value: Hashable>(
        _ title: String, _ symbol: String, _ values: [Value], _ current: Value,
        set: @escaping (Value) -> Void, name: @escaping (Value) -> String
    ) -> some View {
        PickLine(title: title, symbol: symbol, values: values, selection: Binding(get: { current }, set: set), name: name)
    }

    /// The fields one setting of the view can be, the one it is checked.
    private func choice(_ choice: ViewChoice) -> some View {
        let fields = ViewEngine.allFields(base.config).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        return FieldPickLine(title: choice.title, symbol: choice.symbol, fields: fields, selection: Binding(
            get: { choice.field(of: view, in: base.config) },
            set: { id in change { choice.set(id, of: &$0) } }))
    }
}

/// The view's icon: an emoji or a symbol, saved at each pick. The
/// layout's own symbol, or Remove, lets the icon follow the layout again.
struct ViewIconPage: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let change = ViewChanger(model: model, baseID: base.id, viewID: view.id)
        IconPicker(current: view.iconChoice.text, choose: { icon in
            change.apply { $0.icon = icon == $0.type.symbol ? nil : icon }
        }, remove: view.icon == nil ? nil : {
            change.apply { $0.icon = nil }
        })
    }
}
