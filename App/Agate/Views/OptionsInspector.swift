import AppKit
import SwiftUI
import VaultKit

// The Options, in the menus under the toolbar's buttons, laid out as
// Notion's view settings and drawn with Agate's own look: a line for each
// setting with its gray symbol, its value and a chevron, the hover as the
// sidebar's, small switches in the accent, Apple's own menus for the
// choices, and the Layout page, each layout drawn small and said in a few
// words, then the view's settings for it. The Options button shows the
// base's; the views' menu, the open view's.

/// The pages of the Options, at the window's page: the base's first, or
/// the view's when the views' menu shows them.
struct OptionsInspector: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(MenuKeys.self) private var keys: MenuKeys?
    @State private var picks = InspectorPicks()

    static let width = Theme.panelWidth

    var body: some View {
        pages
            .onAppear { keys?.back = { [window] in Self.goBack(in: window) } }
    }

    /// ← in the panel: the page before, or, in the views' menu, the views.
    private static func goBack(in window: WindowModel) -> Bool {
        if window.optionsPath.count > 1 {
            window.optionsPath.removeLast()
        } else if window.optionsInViews, !window.optionsPath.isEmpty {
            window.optionsPath = []
            window.optionsInViews = false
        } else {
            return false
        }
        return true
    }

    @ViewBuilder
    private var pages: some View {
        let path = window.optionsPath
        if let base = window.selectedBase, base.isOpen, let view = window.currentView, let page = path.last {
            // A page opened slides in from the right, as a note does, and
            // one gone back to from the left.
            ZStack(alignment: .topLeading) {
                Group {
                    if path.count > 1 {
                        SettingsPage(page: page, base: base, view: view)
                    } else if page == .view {
                        ViewSettings(base: base, view: view)
                    } else {
                        SettingsRoot(base: base)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.vertical, Inspector.inset)
                .id(page)
                // The page left goes at once, not faded: one fading kept its
                // controls over the top of the page come in.
                .transition(.asymmetric(
                    insertion: .offset(x: window.optionsWentBack ? -Theme.slideDistance : Theme.slideDistance)
                        .combined(with: .opacity),
                    removal: .identity))
            }
            .clipped()
            .animation(reduceMotion ? nil : Theme.slide, value: path)
            .font(Inspector.font)
            .frame(width: Self.width)
            .environment(picks)
            .keyboardFocusRings()
        } else {
            OptionsPanel()
        }
    }
}

// MARK: Inspector's look

/// The column's look, from Agate's own tokens: the body's type, the
/// sidebar's grays and hover, gray fields without a border, the accent
/// only to choose.
enum Inspector {
    static let font = Theme.body
    static let smallFont = Theme.small
    static let lineHeight = Theme.panelLineHeight
    static let radius = Theme.controlRadius
    /// A row's highlight inside the panel's edge, as a menu's: 5 points in,
    /// its corners 7, concentric with the menu's 12.
    static let inset: CGFloat = 5
    /// A row's text from its highlight's edge: 14 points from the panel's,
    /// as a menu's items.
    static let textInset: CGFloat = 9
    static var rowShape: ConcentricRectangle {
        ConcentricRectangle(corners: .concentric(minimum: .fixed(7)), isUniform: false)
    }

    static let text = Color.primary
    static let secondary = Theme.secondaryText
    static let tertiary = Theme.tertiaryText
    static let hover = Theme.hover
    static let divider = Theme.border
    static let input = Theme.fill
    static let switchOff = Theme.fill
    static let red = Color.red
    @MainActor static var blue: Color { Theme.accent }
}

/// Inspector's line: a gray symbol, the title, then whatever goes on the
/// right; 28 points tall.
private struct InspectorLine<Trailing: View>: View {
    var symbol: String?
    let title: String
    var isDestructive = false
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(isDestructive ? Inspector.red : Inspector.secondary)
                    .frame(width: 18)
            }
            Text(title)
                .foregroundStyle(isDestructive ? Inspector.red : Inspector.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, Inspector.textInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Inspector.lineHeight)
        .contentShape(.rect)
    }
}

/// What Inspector shows on the right of a line: the value in gray, and a
/// chevron when the line opens a page.
private struct InspectorValue: View {
    var value: String?
    var chevron = true

    var body: some View {
        HStack(spacing: 4) {
            if let value {
                Text(value)
                    .foregroundStyle(Inspector.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(Theme.glyph)
                    .foregroundStyle(Inspector.tertiary)
            }
        }
    }
}

/// A line as a button, on Inspector's hover gray, 6 points in from the
/// menu's edges, its corners concentric to the menu's.
private struct InspectorButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        InspectorButton(configuration: configuration)
    }
}

private struct InspectorButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    /// Lit by the pointer or the keys, on a line said to be one.
    @Environment(\.menuItemLit) private var lit
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(
                isEnabled && ((lit ?? isHovered) || configuration.isPressed) ? Inspector.hover : .clear,
                in: Inspector.rowShape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { if lit == nil { isHovered = $0 } }
            .padding(.horizontal, Inspector.inset)
    }
}

/// A line that opens a page.
private struct InspectorPageLine: View {
    @Environment(WindowModel.self) private var window
    let symbol: String
    let title: String
    let value: String?
    let page: OptionsPage

    var body: some View {
        Button(action: open) {
            InspectorLine(symbol: symbol, title: title) { InspectorValue(value: value) }
        }
        .buttonStyle(InspectorButtonStyle())
        .menuItem(opensPage: true, open)
    }

    private func open() {
        window.optionsPath.append(page)
    }
}

/// A line that does something at once.
private struct InspectorActionLine: View {
    let symbol: String
    let title: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            InspectorLine(symbol: symbol, title: title, isDestructive: isDestructive) { EmptyView() }
        }
        .buttonStyle(InspectorButtonStyle())
        .menuItem(action)
    }
}

/// Inspector's switch: a small pill, blue when on.
struct InspectorSwitch: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Inspector.blue : Inspector.switchOff)
            .frame(width: 26, height: 14)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(isOn ? Theme.onAccent : .white)
                    .frame(width: 10, height: 10)
                    .padding(2)
            }
            .animation(Theme.quick, value: isOn)
    }
}

/// A line with Inspector's switch; the whole line switches it.
private struct InspectorToggleLine: View {
    let symbol: String
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            InspectorLine(symbol: symbol, title: title) { InspectorSwitch(isOn: isOn) }
        }
        .buttonStyle(InspectorButtonStyle())
        .menuItem(toggle)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Inspector's hairline between parts, the column's full width.
private struct InspectorDivider: View {
    var body: some View {
        Rectangle()
            .fill(Inspector.divider)
            .frame(height: 1)
            .padding(.vertical, 6)
    }
}

/// A view's or a base's icon and name on a line, without a box: the
/// icon opens the icons in a popover, the name is typed in where it is.
private struct NameLine<Icon: View, Icons: View>: View {
    let name: String
    let save: (String) -> Void
    @ViewBuilder let icon: Icon
    @ViewBuilder let picker: Icons
    @State private var showsIcons = false
    @State private var isEditing = false

    var body: some View {
        HStack(spacing: 8) {
            Button {
                showsIcons = true
            } label: {
                icon
                    .frame(width: 18, height: 18)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Icon")
            .accessibilityLabel("Icon")
            .popover(isPresented: $showsIcons, arrowEdge: .bottom) {
                picker
            }
            // The name as text, a field only once clicked: a field left
            // behind by the page slid away kept the clicks on the top of
            // the next page.
            if isEditing {
                InlineTextField(
                    text: name, placeholder: String(localized: "Name"), font: Theme.bodySemibold,
                    focusesOnAppear: true, onEnd: { isEditing = false }
                ) { name in
                    guard !name.isEmpty else { return }
                    save(name)
                }
                .onSubmit { isEditing = false }
                .onExitCommand { isEditing = false }
            } else {
                Text(name.isEmpty ? String(localized: "Name") : name)
                    .font(Theme.bodySemibold)
                    .foregroundStyle(name.isEmpty ? Theme.tertiaryText : Inspector.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { isEditing = true }
                    .help("Rename")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
    }
}

/// The base's views: a click opens one and its page of settings, the
/// open one checked; dragged, one takes its new place. New View adds one.
private struct ViewList: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let views: [ViewConfig]
    let current: String
    @State private var drag = PanelReorder()

    var body: some View {
        let shown = drag.id == nil ? views : drag.order.compactMap { id in views.first { $0.id == id } }
        VStack(spacing: 0) {
            ForEach(shown) { view in
                ViewListRow(view: view, isOpen: view.id == current, isDragged: drag.id == view.id)
                    .onTapGesture { open(view) }
                    .menuItem(opensPage: true) { open(view) }
                .panelReorderPosition(view.id, drag: drag)
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in
                        guard views.count > 1 else { return }
                        if drag.id == nil { drag.begin(view.id, in: views.map(\.id)) }
                        if drag.id == view.id { drag.update(translation: value.translation.height, step: Inspector.lineHeight) }
                    }
                    .onEnded { _ in drop() })
                .accessibilityAddTraits(view.id == current ? .isSelected : [])
            }
            InspectorPageLine(symbol: "plus", title: String(localized: "New View"), value: nil, page: .newView)
        }
    }

    private func open(_ view: ViewConfig) {
        window.selectView(view.id)
        window.optionsPath.append(.view)
    }

    private func drop() {
        if drag.didMove, let id = drag.id, let index = drag.order.firstIndex(of: id) {
            model.moveView(id, before: drag.order.dropFirst(index + 1).first)
        }
        withAnimation(Theme.motion) { drag = PanelReorder() }
    }
}

/// A view on its line: its icon, its name, a check when open, its layout
/// in gray and a chevron, for its page.
private struct ViewListRow: View {
    let view: ViewConfig
    let isOpen: Bool
    let isDragged: Bool
    @Environment(\.menuItemLit) private var lit

    var body: some View {
        HStack(spacing: 8) {
            IconImage(icon: view.iconChoice, style: view.iconStyle(Inspector.secondary), size: 14)
                .frame(width: 18)
            Text(view.name)
                .foregroundStyle(Inspector.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            InspectorValue(value: view.type.defaultName)
        }
        .padding(.horizontal, Inspector.textInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Inspector.lineHeight)
        .background(lit == true || isDragged ? Inspector.hover : .clear, in: Inspector.rowShape)
        .padding(.horizontal, Inspector.inset)
        .contentShape(.rect)
    }
}

// MARK: Inspector's menus

/// One of the things a line can be set to: its name, what it does in a
/// few words, and a symbol before them.
struct LineChoice: Identifiable {
    let id: String
    let title: String
    var detail: String?
    var symbol: String?
    let isOn: Bool
    let pick: () -> Void
}

/// The choices of the line last opened, for the page that lists them.
struct PickRequest {
    let title: String
    let choices: [LineChoice]
}

@MainActor @Observable
final class InspectorPicks {
    var current: PickRequest?
}

/// A line whose value opens a page of its choices, the chosen one
/// checked; a pick goes back.
private struct InspectorChoiceLine: View {
    @Environment(WindowModel.self) private var window
    @Environment(InspectorPicks.self) private var picks
    let symbol: String
    let title: String
    let value: String
    let choices: [LineChoice]

    var body: some View {
        Button(action: open) {
            InspectorLine(symbol: symbol, title: title) { InspectorValue(value: value) }
        }
        .buttonStyle(InspectorButtonStyle())
        .menuItem(opensPage: true, open)
    }

    private func open() {
        picks.current = PickRequest(title: title, choices: choices)
        window.optionsPath.append(.pick(title))
    }
}

/// The choices of a line, each on its line as the layouts are; a pick
/// goes back to the line.
private struct PickPage: View {
    @Environment(WindowModel.self) private var window
    let request: PickRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(request.choices) { choice in
                InspectorChoiceRow(title: choice.title, detail: choice.detail, isOn: choice.isOn) {
                    withAnimation(Theme.motion) { choice.pick() }
                    if case .pick? = window.optionsPath.last { window.optionsPath.removeLast() }
                } picture: {
                    if let symbol = choice.symbol {
                        Image(systemName: symbol)
                            .foregroundStyle(Inspector.secondary)
                            .frame(width: 18)
                    }
                }
            }
        }
    }
}

/// A choice on its line in a page, as a menu's item: a small picture,
/// the name and what it does under it, a check when chosen.
private struct InspectorChoiceRow<Picture: View>: View {
    let title: String
    var detail: String?
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                picture
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .foregroundStyle(Inspector.text)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(Inspector.smallFont)
                            .foregroundStyle(Inspector.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(Theme.glyph)
                        .foregroundStyle(Inspector.blue)
                }
            }
            .padding(.horizontal, Inspector.textInset)
            .padding(.vertical, detail == nil ? 0 : 6)
            .frame(maxWidth: .infinity, minHeight: Inspector.lineHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(InspectorButtonStyle())
        .menuItem(pick)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: First page

/// The view's settings: its name and icon, its layout, fields, filter,
/// sort and group; in the views' menu, for the open view.
private struct ViewSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = base.config
        let shown = ShownFields.ids(for: view, config: config).count + (view.isContentShown ? 1 : 0)
        let group: ViewChoice = view.type == .cards ? .columns : .group
        let views = config?.views ?? [.defaultList]
        VStack(alignment: .leading, spacing: 0) {
            NameLine(name: view.name, save: { model.renameView(view, to: $0) }) {
                IconImage(icon: view.iconChoice, style: view.iconStyle(Inspector.text), size: 16)
            } picker: {
                ViewIconPage(base: base, view: view)
            }
            InspectorPageLine(symbol: view.type.symbol, title: String(localized: "Layout"),
                              value: view.type.defaultName, page: .layout)
            // Where a note opens is the view's, whatever its layout: beside
            // Layout, on its own page drawn as the layouts are.
            InspectorPageLine(
                symbol: view.open == .full ? "rectangle.inset.filled" : "rectangle.righthalf.inset.filled",
                title: String(localized: "Open Notes"),
                value: view.open == .full ? String(localized: "Full Page") : String(localized: "Beside"),
                page: .openNotes)
            InspectorPageLine(symbol: "eye", title: String(localized: "Visible Fields"), value: String(localized: "\(shown) shown"), page: .fields)
            InspectorPageLine(symbol: "line.3.horizontal.decrease", title: String(localized: "Filter"),
                              value: view.filterSummary(in: config), page: .filter)
            InspectorPageLine(symbol: "arrow.up.arrow.down", title: String(localized: "Sort"),
                              value: view.sortSummary(in: config), page: .sort)
            FieldChoiceLine(base: base, view: view, choice: group, title: group.title)
            InspectorActionLine(symbol: "trash", title: String(localized: "Delete View"), isDestructive: true) {
                // Back to the views: in Options, their page; in the views'
                // menu, the menu's list.
                if window.optionsPath.last == .view, window.optionsPath.count > 1 {
                    window.optionsPath.removeLast()
                } else {
                    window.optionsPath = []
                }
                model.deleteView(view)
            }
            .disabled(views.count < 2)
        }
    }
}

/// The Options' first page, the base's: its name and icon, its views,
/// fields, templates and collection, Favorite, Lock, Show in Finder and
/// Delete Base.
private struct SettingsRoot: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let config = base.config
        let fields = config?.fields.count ?? 0
        let templates = config?.templates ?? []
        let views = config?.views ?? [.defaultList]
        VStack(alignment: .leading, spacing: 0) {
            NameLine(name: base.name, save: { name in
                if name != base.name { model.renameFolder(base, to: name) }
            }) {
                BaseIcon(base: base, size: 16)
            } picker: {
                BaseIconPicker(baseID: base.id)
            }
            InspectorPageLine(symbol: "square.stack", title: String(localized: "Views"),
                              value: "\(views.count)", page: .views)
            InspectorPageLine(symbol: "list.bullet.rectangle", title: String(localized: "Fields"),
                              value: fields == 0 ? nil : "\(fields)", page: .baseFields)
            InspectorPageLine(symbol: "doc.text", title: String(localized: "Note Templates"),
                              value: templates.count == 1 ? templates[0].name : (templates.isEmpty ? nil : "\(templates.count)"),
                              page: .template)
            collection
            InspectorToggleLine(symbol: "star", title: String(localized: "Favorite"), isOn: model.isFavorite(base)) {
                model.toggleFavorite(base)
            }
            InspectorToggleLine(symbol: "lock", title: String(localized: "Lock Base"), isOn: base.kind == .lockedBase) {
                // Asks for Touch ID or the password, over the window.
                window.optionsPath = []
                if base.kind == .lockedBase {
                    model.removeLock(base)
                } else {
                    model.lock(base)
                }
            }
            InspectorActionLine(symbol: "folder", title: String(localized: "Show in Finder")) {
                model.revealInFinder(base.url)
            }
            InspectorActionLine(symbol: "trash", title: String(localized: "Delete Base"), isDestructive: true) {
                window.optionsPath = []
                model.trash(base)
            }
        }
    }

    /// The base's collection, None, or a new one named.
    private var collection: some View {
        let current = model.category(of: base)
        var choices = [LineChoice(id: "", title: String(localized: "None"), isOn: current == nil) { put(nil) }]
        choices += model.categoryNames.map { name in
            LineChoice(id: name, title: name, symbol: "rectangle.stack", isOn: current == name) { put(name) }
        }
        choices.append(LineChoice(id: "\u{0}new", title: String(localized: "New Collection…"), symbol: "plus", isOn: false) {
            window.optionsPath = []
            model.sheet = .name(.newCategory)
        })
        return InspectorChoiceLine(symbol: "rectangle.stack", title: String(localized: "Collection"),
                                value: current ?? String(localized: "None"), choices: choices)
    }

    private func put(_ category: String?) {
        if let base = model.base(id: base.id) { model.move(base, to: category, before: nil) }
    }
}

/// One of the view's settings that is a field of the base, its choices
/// the fields it can be.
private struct FieldChoiceLine: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig
    let choice: ViewChoice
    let title: String

    var body: some View {
        let candidates = ViewEngine.allFields(base.config).filter { field in
            field.id != "title" && (choice.types.map { $0.contains(field.type) } ?? true)
        }
        let current = view[keyPath: choice.keyPath]
        let none = choice.noFieldTitle ?? String(localized: "None")
        var choices = [LineChoice(id: "", title: none, isOn: current == nil) { set(nil) }]
        choices += candidates.map { field in
            LineChoice(id: field.id, title: field.name, symbol: field.symbol, isOn: current == field.id) { set(field.id) }
        }
        return InspectorChoiceLine(symbol: choice.symbol, title: title,
                                value: current.map { ViewEngine.field($0, in: base.config).name } ?? none, choices: choices)
    }

    private func set(_ id: String?) {
        let keyPath = choice.keyPath
        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply { $0[keyPath: keyPath] = id }
    }
}

// MARK: Pages

/// A page's header: back on the left, then the page's name.
struct InspectorBackHeader: View {
    let title: String
    let goBack: () -> Void

    var body: some View {
        Button(action: goBack) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .font(Theme.glyph)
                    .foregroundStyle(Inspector.secondary)
                Text(title)
                    .font(Theme.bodySemibold)
                    .foregroundStyle(Inspector.text)
                    .lineLimit(1)
            }
            .padding(.horizontal, Inspector.textInset)
            .frame(height: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: .command)
        .help("Back")
        .accessibilityLabel("Back")
        .padding(.horizontal, Inspector.inset)
    }
}

/// A page opened from the first: Inspector's header, back on the left, then
/// the page.
private struct SettingsPage: View {
    @Environment(WindowModel.self) private var window
    @Environment(InspectorPicks.self) private var picks
    let page: OptionsPage
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InspectorBackHeader(title: page == .view ? view.name : page.title(in: base)) {
                window.optionsPath.removeLast()
            }
            switch page {
            case .layout:
                LayoutSettings(base: base, view: view)
            case .view:
                ViewSettings(base: base, view: view)
            case .views:
                ViewList(base: base, views: base.config?.views ?? [.defaultList], current: view.id)
            case .openNotes:
                OpenNotesSettings(base: base, view: view)
            case .pick:
                if let request = picks.current {
                    PickPage(request: request)
                }
            default:
                PageContent(page: page, base: base)
            }
        }
    }
}

/// The layouts, each drawn small and said in a few words, the chosen one
/// checked; then what that layout has and where notes open.
private struct LayoutSettings: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    private var change: ViewChanger {
        ViewChanger(model: model, baseID: base.id, viewID: view.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ForEach(ViewType.layouts, id: \.self) { type in
                    LayoutTile(type: type, isOn: view.type == type) {
                        withAnimation(Theme.motion) { model.setLayout(type, of: view) }
                    }
                }
            }
            .padding(.horizontal, Inspector.inset)
            .padding(.top, 2)
            .padding(.bottom, 6)
            InspectorDivider()
            layoutLines
        }
    }

    @ViewBuilder
    private var layoutLines: some View {
        switch view.layout {
        case .cards, .board:
            FieldChoiceLine(base: base, view: view, choice: .cover, title: String(localized: "Card Preview"))
            if view.cover != nil { coverFormat }
            fieldStyle
            cardSize
        case .table:
            InspectorToggleLine(symbol: "sum", title: String(localized: "Show Totals"), isOn: view.showsTotals == true) {
                change.apply { $0.showsTotals = $0.showsTotals == true ? nil : true }
            }
        case .list, .checklist:
            FieldChoiceLine(base: base, view: view, choice: .checkbox, title: ViewChoice.checkbox.title)
            if view.layout == .checklist {
                InspectorToggleLine(symbol: "eye.slash", title: String(localized: "Hide Checked"), isOn: view.hideChecked == true) {
                    change.apply { $0.hideChecked = $0.hideChecked == true ? nil : true }
                }
            }
        }
    }

    /// The covers' shape, each choice with its proportions.
    private var coverFormat: some View {
        let format = view.coverFormat ?? CoverFormat.landscape
        return InspectorChoiceLine(symbol: "aspectratio", title: String(localized: "Cover Format"), value: format.title,
                                choices: CoverFormat.allCases.map { candidate in
                                    LineChoice(id: candidate.rawValue, title: candidate.title,
                                               detail: candidate == .original ? nil : candidate.ratioLabel, symbol: candidate.symbol,
                                               isOn: format == candidate) {
                                        change.apply { view in
                                            view.coverFormat = candidate
                                            view.coverRatio = nil
                                            view.coverSize = nil
                                        }
                                    }
                                })
    }

    /// How cards show their fields, each choice saying what it looks like.
    private var fieldStyle: some View {
        let style = view.shownFieldStyle
        return InspectorChoiceLine(symbol: "list.bullet.rectangle", title: String(localized: "Field Style"), value: style.title,
                                choices: FieldStyle.allCases.map { candidate in
                                    LineChoice(id: candidate.rawValue, title: candidate.title, detail: candidate.example,
                                               isOn: style == candidate) {
                                        change.apply { $0.fieldStyle = candidate == $0.defaultFieldStyle ? nil : candidate }
                                    }
                                })
    }

    /// The cards' width on a board, on a slider of notches; on Cards,
    /// the number of columns they fill the view's width in, as Home's
    /// Columns.
    @ViewBuilder
    private var cardSize: some View {
        if view.isBoard {
            boardCardSize
        } else {
            columns
        }
    }

    private var boardCardSize: some View {
        let widths = BoardController.cardWidths
        let width = view.cardWidth(default: BoardController.defaultCardWidth)
        let notch = widths.indices.min { abs(widths[$0] - width) < abs(widths[$1] - width) } ?? 0
        return InspectorLine(symbol: "arrow.up.left.and.arrow.down.right", title: String(localized: "Card Size")) {
            AgateSlider(value: Double(notch), range: 0...Double(widths.count - 1), step: 1, width: 120) { picked in
                change.apply { $0.cardWidth = widths[Int(picked)] }
            }
            // As Text Size's in Settings and Home's sliders: always there,
            // dimmed at the default.
            resetButton(isDisabled: view.cardWidth == nil) {
                change.apply { $0.cardWidth = nil }
            }
        }
        .padding(.horizontal, Inspector.inset)
    }

    /// A pick replaces the card size of earlier builds, which only stood
    /// for a number of columns until then.
    private var columns: some View {
        let range = ViewConfig.columnCounts
        let count = view.columnCount
        let save: (Int) -> Void = { picked in
            change.apply { view in
                view.cardsPerRow = picked == ViewConfig.defaultColumnCount ? nil : picked
                view.cardWidth = nil
            }
        }
        return InspectorLine(symbol: "square.grid.3x2", title: String(localized: "Columns")) {
            AgateSlider(value: Double(min(max(count, range.lowerBound), range.upperBound)),
                        range: Double(range.lowerBound)...Double(range.upperBound), step: 1, width: 120) { picked in
                let picked = Int(picked.rounded())
                if picked != count { save(picked) }
            }
            .accessibilityValue(Text(verbatim: "\(count)"))
            resetButton(isDisabled: count == ViewConfig.defaultColumnCount) {
                save(ViewConfig.defaultColumnCount)
            }
        }
        .padding(.horizontal, Inspector.inset)
    }

    private func resetButton(isDisabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "arrow.counterclockwise")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.secondaryText)
        .help(String(localized: "Reset"))
        .accessibilityLabel(String(localized: "Reset"))
        .disabled(isDisabled)
    }
}

/// A layout as a tile: the view drawn in small, as a window of the page,
/// over its name; outlined in the accent and its marks in the accent
/// when chosen, a darker gray under the pointer.
private struct LayoutTile: View {
    let type: ViewType
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                LayoutPreview(type: type, isOn: isOn)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Theme.page, in: .rect(cornerRadius: Theme.cellRadius, style: .continuous))
                Text(type.defaultName)
                    .font(Theme.smallMedium)
                    .foregroundStyle(isOn ? Inspector.text : Inspector.secondary)
                    .lineLimit(1)
            }
            .padding(6)
            .modifier(TileFill())
            .choiceOutline(isOn, cornerRadius: Theme.controlRadius, lineWidth: 1.5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuItem(pick)
        .accessibilityLabel(type.defaultName)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A tile's fill: the card's gray, darker when lit by the pointer or the
/// keys.
private struct TileFill: ViewModifier {
    @Environment(\.menuItemLit) private var lit

    func body(content: Content) -> some View {
        content
            .background(lit == true ? Theme.hover : Theme.card, in: Inspector.rowShape)
            .animation(Theme.quick, value: lit)
    }
}

/// Where a note opens: beside the view or over it, each drawn small as
/// the layouts are.
private struct OpenNotesSettings: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        HStack(spacing: 8) {
            ForEach([false, true], id: \.self) { full in
                PreviewTile(
                    title: full ? String(localized: "Full Page") : String(localized: "Beside the View"),
                    isOn: (view.open == .full) == full
                ) {
                    withAnimation(Theme.motion) {
                        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply { $0.open = full ? .full : nil }
                    }
                } preview: { isOn in
                    OpenNotesPreview(full: full, isOn: isOn)
                }
            }
        }
        .padding(.horizontal, Inspector.inset)
        .padding(.top, 2)
        .padding(.bottom, 6)
    }
}

/// A tile of a choice drawn small, its name under it, outlined once chosen.
private struct PreviewTile<Preview: View>: View {
    let title: String
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let preview: (Bool) -> Preview

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                preview(isOn)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Theme.page, in: .rect(cornerRadius: Theme.cellRadius, style: .continuous))
                Text(title)
                    .font(Theme.smallMedium)
                    .foregroundStyle(isOn ? Inspector.text : Inspector.secondary)
                    .lineLimit(1)
            }
            .padding(6)
            .modifier(TileFill())
            .choiceOutline(isOn, cornerRadius: Theme.controlRadius, lineWidth: 1.5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuItem(pick)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A window in miniature, in the layouts' fine lines: the view's lines
/// with the note beside them, or the note over the whole window.
private struct OpenNotesPreview: View {
    let full: Bool
    let isOn: Bool

    var body: some View {
        Canvas { context, size in
            let x0 = (size.width - 72) / 2
            let y0 = (size.height - 44) / 2
            let mark = GraphicsContext.Shading.color(isOn ? Theme.accent : Color.primary.opacity(0.4))
            let line = GraphicsContext.Shading.color(Color.primary.opacity(0.22))
            let ink = GraphicsContext.Shading.color(Color.primary.opacity(0.3))
            let faint = GraphicsContext.Shading.color(Color.primary.opacity(0.14))
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: x0 + x, y: y0 + y, width: w, height: h)
            }
            func bar(_ x: Double, _ y: Double, _ w: Double, _ shading: GraphicsContext.Shading) {
                context.fill(Path(roundedRect: rect(x, y, w, 2.4), cornerRadius: 1.2), with: shading)
            }
            context.stroke(Path(roundedRect: rect(2, 2, 68, 40), cornerRadius: 3), with: line, lineWidth: 1)
            if full {
                // The note over the whole window: its title, its text.
                bar(8, 8, 26, mark)
                for (row, width) in [52.0, 46, 50, 34].enumerated() {
                    bar(8, 16 + Double(row) * 6, width, row == 0 ? ink : faint)
                }
            } else {
                // The view's lines, and the note on the right.
                for row in 0..<4 {
                    bar(6, 8 + Double(row) * 8, [22, 16, 20, 14][row], row == 0 ? ink : faint)
                }
                context.fill(Path(roundedRect: rect(38, 5, 29, 34), cornerRadius: 2.5), with: faint)
                bar(42, 10, 16, mark)
                for (row, width) in [20.0, 17, 19].enumerated() {
                    bar(42, 17 + Double(row) * 6, width, ink)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A layout in miniature, in fine gray lines: lines with their box, a
/// grid of cards with their covers, or a table with its header; what
/// marks it in the accent once chosen.
private struct LayoutPreview: View {
    let type: ViewType
    let isOn: Bool

    var body: some View {
        Canvas { context, size in
            let x0 = (size.width - 72) / 2
            let y0 = (size.height - 44) / 2
            let mark = GraphicsContext.Shading.color(isOn ? Theme.accent : Color.primary.opacity(0.4))
            let line = GraphicsContext.Shading.color(Color.primary.opacity(0.22))
            let ink = GraphicsContext.Shading.color(Color.primary.opacity(0.3))
            let faint = GraphicsContext.Shading.color(Color.primary.opacity(0.14))
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: x0 + x, y: y0 + y, width: w, height: h)
            }
            func bar(_ x: Double, _ y: Double, _ w: Double, _ shading: GraphicsContext.Shading) {
                context.fill(Path(roundedRect: rect(x, y, w, 2.4), cornerRadius: 1.2), with: shading)
            }
            switch type {
            case .list:
                for row in 0..<4 {
                    let y = 4 + Double(row) * 11
                    context.stroke(Path(roundedRect: rect(2, y, 5, 5), cornerRadius: 1.3),
                                   with: row == 0 ? mark : line, lineWidth: 1)
                    bar(11, y + 1.3, [34, 26, 30, 22][row], row == 0 && isOn ? mark : ink)
                    bar(58, y + 1.3, 12, faint)
                }
            case .cards:
                // Two wide cards side by side: a cover, a title and a line.
                for column in 0..<2 {
                    let x = 2 + Double(column) * 36
                    context.stroke(Path(roundedRect: rect(x, 2, 32, 40), cornerRadius: 3), with: line, lineWidth: 1)
                    context.fill(Path(roundedRect: rect(x + 2.5, 4.5, 27, 15), cornerRadius: 2),
                                 with: column == 0 ? mark : faint)
                    bar(x + 3, 24, 20, ink)
                    bar(x + 3, 29.5, 14, faint)
                    bar(x + 3, 35, 17, faint)
                }
            case .table:
                context.stroke(Path(roundedRect: rect(2, 2, 68, 40), cornerRadius: 2.5), with: line, lineWidth: 1)
                var grid = Path()
                for y in [12.0, 22, 32] {
                    grid.move(to: CGPoint(x: x0 + 2, y: y0 + y))
                    grid.addLine(to: CGPoint(x: x0 + 70, y: y0 + y))
                }
                for x in [25.0, 48] {
                    grid.move(to: CGPoint(x: x0 + x, y: y0 + 2))
                    grid.addLine(to: CGPoint(x: x0 + x, y: y0 + 42))
                }
                context.stroke(grid, with: faint, lineWidth: 1)
                bar(6, 5.8, 12, mark)
                bar(29, 5.8, 10, ink)
                bar(52, 5.8, 12, ink)
                for row in 0..<3 {
                    let y = 15.8 + Double(row) * 10
                    bar(6, y, [14, 10, 12][row], faint)
                    bar(29, y, [8, 12, 9][row], faint)
                    bar(52, y, [11, 7, 13][row], faint)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension CoverFormat {
    /// The shape, as a symbol before its name.
    var symbol: String {
        switch self {
        case .landscape: "rectangle"
        case .square: "square"
        case .portrait: "rectangle.portrait"
        case .original: "photo"
        }
    }
}

extension FieldStyle {
    /// What the style looks like, under its name in the menu.
    var example: String {
        switch self {
        case .detailed: String(localized: "Each field's name above its value")
        case .inline: String(localized: "Each value after its field's icon")
        case .compact: String(localized: "The values one after another")
        }
    }
}
