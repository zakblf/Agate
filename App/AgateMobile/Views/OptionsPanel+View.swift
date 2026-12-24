import SwiftUI
import VaultKit

// MARK: The open view

/// The open view's options: its name and icon, its layout, fields,
/// filter, sort and group, then copying or deleting it.
struct ViewPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @State private var confirmsDelete = false

    var body: some View {
        let config = model.config(of: node)
        let shown = ShownFields.fields(for: view, config: config).count + (view.isContentShown ? 1 : 0)
        let group: ViewChoice = view.type == .cards ? .columns : .group
        PanelNameLine(name: view.name, placeholder: String(localized: "View Name")) { name in
            Task { await model.renameView(view.id, of: node, to: name) }
        } openIcons: {
            model.options.push(.viewIcon)
        } icon: {
            IconGlyph(icon: view.iconChoice)
                .foregroundStyle(Color.primary)
        }
        .id(view.id)
        PanelPageLine(symbol: view.type.symbol, title: String(localized: "Layout"), value: view.type.defaultName, page: .layout)
        PanelPageLine(symbol: "eye", title: String(localized: "Visible Fields"), value: String(localized: "\(shown) shown"), page: .fields)
        PanelPageLine(symbol: "line.3.horizontal.decrease", title: String(localized: "Filter"), value: view.filterSummary(in: config), page: .filter)
        PanelPageLine(symbol: "arrow.up.arrow.down", title: String(localized: "Sort"), value: view.sortSummary(in: config), page: .sort)
        PanelPageLine(symbol: group.symbol, title: group.title, value: group.value(of: view, in: config), page: .choice(group))
        PanelActionLine(symbol: "plus.square.on.square", title: String(localized: "Duplicate View")) {
            model.options.close()
            Task { await model.duplicateView(view.id, of: node) }
        }
        PanelActionLine(symbol: "trash", title: String(localized: "Delete View"), isDestructive: true) { confirmsDelete = true }
            .disabled((config?.views.count ?? 1) < 2)
            .alert("Delete the view “\(view.name)”?", isPresented: $confirmsDelete) {
                Button("Delete View", role: .destructive) {
                    model.options.back()
                    Task { await model.deleteView(view.id, of: node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its notes stay in the base.")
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
        VStack(spacing: 0) {
            IconPicker(current: view.iconChoice.text, color: nil, isInPanel: true) { icon in
                Task { await model.updateView(view.id, of: node) { $0.icon = icon == $0.type.symbol ? nil : icon } }
            }
            if view.icon != nil {
                PanelActionLine(symbol: "arrow.counterclockwise", title: String(localized: "Use Layout Icon")) {
                    Task { await model.updateView(view.id, of: node) { $0.icon = nil } }
                }
                .padding(.bottom, PanelLook.inset)
            }
        }
    }
}

// MARK: Layout

/// The layouts, each drawn small, then what the chosen one has.
struct LayoutPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        LayoutTiles(current: view.type) { type in
            Task { await model.setLayout(type, of: view.id, in: node) }
        }
        .padding(.horizontal, PanelLook.textInset)
        .padding(.top, 2)
        PanelDivider()
        switch view.layout {
        case .cards, .board: cardLines
        case .table:
            PanelToggleLine(symbol: "sum", title: String(localized: "Show Totals"), isOn: Binding {
                view.showsTotals == true
            } set: { isOn in
                change { $0.showsTotals = isOn ? true : nil }
            })
        case .list, .checklist:
            choiceLine(.cover, title: String(localized: "Image"))
            choiceLine(.checkbox, title: ViewChoice.checkbox.title)
            if view.layout == .checklist {
                PanelToggleLine(symbol: "eye.slash", title: String(localized: "Hide Checked"), isOn: Binding {
                    view.hideChecked == true
                } set: { isOn in
                    change { $0.hideChecked = isOn ? true : nil }
                })
            }
        }
    }

    @ViewBuilder
    private var cardLines: some View {
        choiceLine(.cover, title: String(localized: "Card Preview"))
        if view.cover != nil {
            PanelPageLine(symbol: "aspectratio", title: String(localized: "Cover Format"), value: (view.coverFormat ?? .landscape).title, page: .coverFormat)
        }
        PanelPageLine(symbol: "list.bullet.rectangle", title: String(localized: "Field Style"), value: view.shownFieldStyle.title, page: .fieldStyle)
        // How many fill this iPhone's width: the Mac's own counts are for
        // its wider window.
        if view.isBoard {
            PanelPickerLine(symbol: "rectangle.split.3x1", title: String(localized: "Columns per Screen"), options: [1, 2, 3], selection: Binding {
                model.columnsPerScreen(view.id, in: node)
            } set: {
                model.setColumnsPerScreen($0, of: view.id, in: node)
            }) { "\($0)" }
        } else {
            PanelPickerLine(symbol: "square.grid.3x2", title: String(localized: "Columns"), options: [1, 2, 3], selection: Binding {
                model.cardsPerRow(view.id, in: node)
            } set: {
                model.setCardsPerRow($0, of: view.id, in: node)
            }) { "\($0)" }
        }
    }

    private func choiceLine(_ choice: ViewChoice, title: String) -> some View {
        PanelPageLine(symbol: choice.symbol, title: title, value: choice.value(of: view, in: model.config(of: node)), page: .choice(choice))
    }

    private func change(_ apply: @escaping @Sendable (inout ViewConfig) -> Void) {
        Task { await model.updateView(view.id, of: node, apply) }
    }
}

/// The covers' shape, each with its proportions.
struct CoverFormatPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        ForEach(CoverFormat.allCases, id: \.self) { format in
            PanelCheckLine(title: format.title, detail: format == .original ? nil : format.ratioLabel, symbol: format.symbol,
                           isOn: (view.coverFormat ?? .landscape) == format) {
                Task {
                    await model.updateView(view.id, of: node) { view in
                        view.coverFormat = format
                        view.coverRatio = nil
                        view.coverSize = nil
                    }
                }
                model.options.back()
            }
        }
    }
}

/// How the cards show their fields, each saying what it looks like.
struct FieldStylePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        ForEach(FieldStyle.allCases, id: \.self) { style in
            PanelCheckLine(title: style.title, detail: style.example, isOn: view.shownFieldStyle == style) {
                Task { await model.updateView(view.id, of: node) { $0.fieldStyle = style == $0.defaultFieldStyle ? nil : style } }
                model.options.back()
            }
        }
    }
}

/// The fields one setting of the view can be, the one it is checked. A
/// pick goes back.
struct ChoicePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    let choice: ViewChoice

    var body: some View {
        let candidates = ViewEngine.allFields(model.config(of: node)).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        let current = view[keyPath: choice.keyPath]
        PanelCheckLine(title: choice.noFieldTitle ?? String(localized: "None"), isOn: current == nil) { set(nil) }
        ForEach(candidates) { field in
            PanelCheckLine(title: field.name, symbol: field.type.symbol, isOn: current == field.id) { set(field.id) }
        }
        if candidates.isEmpty, choice == .columns {
            PanelHint(text: String(localized: "Columns are the options of a Select field, such as Status. Add one in Fields."))
        }
    }

    private func set(_ id: String?) {
        let choice = choice
        Task { await model.updateView(view.id, of: node) { $0[keyPath: choice.keyPath] = id } }
        model.options.back()
    }
}
