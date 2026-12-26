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
                PageLine(String(localized: "New View"), symbol: "plus", page: .choice(.newView))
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
            LayoutPicker(selection: Binding(
                get: { view.type },
                set: { type in withAnimation(Theme.motion) { model.setLayout(type, of: view) } }))
        } content: {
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
                SegmentLine(
                    title: String(localized: "Open Notes"), symbol: "macwindow", values: [false, true],
                    selection: Binding(get: { view.open == .full }, set: { full in change { $0.open = full ? .full : nil } }),
                    picture: { $0 ? "rectangle.inset.filled" : "rectangle.righthalf.inset.filled" }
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
            SegmentLine(
                title: String(localized: "Cover Format"), symbol: "aspectratio", values: CoverFormat.allCases,
                selection: Binding(get: { view.coverFormat ?? .landscape }, set: { format in
                    change { view in
                        view.coverFormat = format
                        view.coverRatio = nil
                        view.coverSize = nil
                    }
                }), picture: { $0.symbol }
            ) { format in
                format == .original ? format.title : "\(format.title) \(format.ratioLabel)"
            }
        }
        if view.isBoard { boardCardSize } else { columns }
        SegmentLine(
            title: String(localized: "Field Style"), symbol: "list.bullet.rectangle", values: FieldStyle.allCases,
            selection: Binding(get: { view.shownFieldStyle }, set: { style in
                change { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style }
            }), picture: { $0.symbol }
        ) { $0.title }
    }

    /// How many cards fill the view's width. A pick replaces the card
    /// size of earlier builds, which stood for a number of columns.
    private var columns: some View {
        StepLine(
            title: String(localized: "Columns"), symbol: "square.grid.3x2", range: ViewConfig.columnCounts,
            selection: Binding(get: { view.columnCount }, set: { count in
                change { view in
                    view.cardsPerRow = count == ViewConfig.defaultColumnCount ? nil : count
                    view.cardWidth = nil
                }
            }))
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
            .accentTint()
            .frame(width: 130)
            .accessibilityLabel("Card Size")
        } label: {
            Label("Card Size", systemImage: "arrow.left.and.right.square")
        }
    }

    /// The field one setting of the view uses, picked on its own page.
    private func choice(_ choice: ViewChoice) -> some View {
        PageLine(choice.title, symbol: choice.symbol, value: choice.value(of: view, in: base.config), page: .choice(.viewField(choice)))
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
