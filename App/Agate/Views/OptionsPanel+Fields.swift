import AppKit
import SwiftUI
import VaultKit

// MARK: Fields

/// The fields the view shows, in its order, then those it hides; a drag
/// reorders them, the eye shows or hides one, a click opens a field of
/// the base. Content, the start of a note's text, keeps its place under
/// the title, on the layouts that can show it.
struct FieldsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let view: ViewConfig
    @State private var drag = PanelReorder()
    /// How tall a shown field's line is, as laid out, so a dragged line
    /// takes the next one's place past half of it, whatever the text size.
    @State private var lineStep = Theme.panelLineHeight

    private var change: ViewChanger {
        ViewChanger(model: model, baseID: base.id, viewID: view.id)
    }

    var body: some View {
        let config = base.config
        let shown = ShownFields.ids(for: view, config: config)
        let hidden = ShownFields.candidates(config: config).filter { !shown.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            PanelScroll(isLong: shown.count + hidden.count > 11, height: 340) {
                PanelLine(symbol: "textformat") {
                    Text("Title")
                    Spacer(minLength: 8)
                    Text("Always")
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                if view.canShowContent {
                    FieldLine(base: base, field: Self.content, isShown: view.isContentShown, isOwn: false, symbol: "text.alignleft", toggleContent)
                }
                ForEach(drag.id == nil ? shown : drag.order, id: \.self) { id in
                    FieldLine(base: base, field: ViewEngine.field(id, in: config), isShown: true) { toggle(id) }
                        .background {
                            if drag.id == id {
                                Theme.rowShape.fill(Theme.chosen)
                                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { lineStep = max($0, 1) }
                        .panelReorderPosition(id, drag: drag)
                        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                            .onChanged { value in
                                guard shown.count > 1 else { return }
                                if drag.id == nil { drag.begin(id, in: shown) }
                                if drag.id == id {
                                    drag.update(translation: value.translation.height, step: lineStep)
                                }
                            }
                            .onEnded { _ in
                                guard drag.id == id else { return }
                                endDrag()
                            })
                }
                ForEach(hidden) { field in
                    FieldLine(base: base, field: field, isShown: false) { toggle(field.id) }
                }
            }
            PanelDivider()
            PanelHint(text: String(localized: "Drag to reorder. The eye shows or hides a field in this view only. New fields are made in the base's Fields."))
        }
    }

    /// Content as a line of the page: not one of the base's fields.
    private static let content = FieldDefinition(id: "content", name: String(localized: "Content"), type: .text)

    /// Shows the start of each note's text in the view, or hides it.
    private func toggleContent() {
        change.apply { view in view.showsContent = !view.isContentShown }
    }

    /// Shows a field in the view, or hides it.
    private func toggle(_ id: String) {
        let config = model.base(id: base.id)?.config
        change.apply { view in view.toggleShown(id, config: config) }
    }

    private func endDrag() {
        let order = drag.order
        if drag.didMove {
            change.apply { view in
                let current = ShownFields.ids(for: view, config: model.base(id: base.id)?.config)
                if Set(order) == Set(current) { view.show = order }
            }
        }
        withAnimation(Theme.motion) { drag = PanelReorder() }
    }
}

/// The base's fields, from its options: a click opens one, to rename it,
/// change its type or options, or delete it; New Field makes one, its
/// name typed in place, and opens it to pick its type.
struct BaseFieldsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        let fields = base.config?.fields ?? []
        VStack(alignment: .leading, spacing: 0) {
            if fields.isEmpty {
                PanelHint(text: String(localized: "The base has no fields yet. Each one is a property of every note, such as a status or a date."))
                    .padding(.top, 4)
            } else {
                PanelScroll(isLong: fields.count > 11, height: 340) {
                    ForEach(fields) { field in
                        PanelRow(title: field.name, symbol: field.symbol, value: field.type.label, opensPage: true) {
                            window.optionsPath.append(.baseField(field.id))
                        }
                    }
                }
            }
            PanelDivider()
            if isAdding {
                PanelLine(symbol: "plus") {
                    TextField("Field Name", text: $newName, prompt: Text("Field Name"))
                        .textFieldStyle(.plain)
                        .labelsHidden()
                        .focused($isNameFocused)
                        .onSubmit(add)
                        .onExitCommand { isAdding = false }
                }
                .padding(.horizontal, 8)
                .onAppear { isNameFocused = true }
            } else {
                PanelRow(title: String(localized: "New Field"), symbol: "plus") { isAdding = true }
            }
        }
    }

    /// Adds a field of text to the base and opens it to pick its type.
    private func add() {
        let name = newName
        newName = ""
        isAdding = false
        guard let field = model.addField(named: name, type: .text, to: base) else { return }
        window.optionsPath.append(.baseField(field.id))
    }
}

/// A field on the Fields page: its symbol and name, its eye, and a
/// chevron to open it when it is one of the base's own.
struct FieldLine: View {
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let field: FieldDefinition
    let isShown: Bool
    /// Whether it is one of the base's fields, opened by a click; nil
    /// looks it up.
    var isOwn: Bool?
    var symbol: String?
    let toggle: () -> Void

    init(
        base: SidebarNode, field: FieldDefinition, isShown: Bool, isOwn: Bool? = nil, symbol: String? = nil,
        _ toggle: @escaping () -> Void
    ) {
        self.base = base
        self.field = field
        self.isShown = isShown
        self.isOwn = isOwn
        self.symbol = symbol
        self.toggle = toggle
    }

    var body: some View {
        let isOwn = isOwn ?? (base.config?.field(field.id) != nil)
        PanelLine(symbol: symbol ?? field.symbol) {
            Text(field.name)
                .foregroundStyle(isShown ? .primary : .secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(action: toggle) {
                Image(systemName: isShown ? "eye" : "eye.slash")
                    .foregroundStyle(isShown ? .secondary : .tertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(isShown ? String(localized: "Hide in This View") : String(localized: "Show in This View"))
            .accessibilityLabel(isShown ? String(localized: "Hide \(field.name)") : String(localized: "Show \(field.name)"))
            Image(systemName: "chevron.right")
                .font(Theme.glyph)
                .foregroundStyle(.tertiary)
                .opacity(isOwn ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .contentShape(.rect)
        .modifier(FieldLineFill(isOwn: isOwn))
        .onTapGesture {
            if isOwn { window.optionsPath.append(.field(field.id)) }
        }
        // Return and → open it, as a click; the keys go past the base's
        // others too, which a click does not open.
        .menuItem(opensPage: true) {
            if isOwn { window.optionsPath.append(.field(field.id)) }
        }
    }
}

/// A field's line lit by the pointer or the keys, when it opens.
private struct FieldLineFill: ViewModifier {
    let isOwn: Bool
    @Environment(\.menuItemLit) private var lit

    func body(content: Content) -> some View {
        content.background(lit == true && isOwn ? Theme.fill : .clear, in: Theme.rowShape)
    }
}

/// A field of the base: its name, its type, its options with their
/// colors, and deleting it.
struct FieldPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let field: FieldDefinition
    @State private var newOption = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelField(label: String(localized: "Name")) {
                InlineTextField(text: field.name, placeholder: String(localized: "Name")) { name in
                    guard !name.isEmpty else { return }
                    update { $0.name = name }
                }
                .panelBox()
            }
            PanelRow(title: String(localized: "Type"), symbol: field.type.symbol, value: field.type.label, opensPage: true) {
                window.optionsPath.append(.fieldType(field.id))
            }
            if field.type == .rating {
                PanelField(label: String(localized: "Stars")) {
                    StarCountPicker(count: field.starCount) { count in update { $0.max = count } }
                }
                .padding(.top, 8)
            }
            if field.type.hasOptions {
                PanelSection(title: String(localized: "Options"))
                let options = field.options ?? []
                PanelScroll(isLong: options.count > 8, height: 240) {
                    ForEach(options, id: \.self) { option in
                        OptionLine(option: option) {
                            update { $0.options?.removeAll { $0 == option } }
                        }
                        .draggable(option) { TagChip(tag: option, color: model.tagColor(option)) }
                        .dropDestination(for: String.self) { values, location in
                            moveOption(values.first, to: option, after: location.y > 14)
                        }
                    }
                }
                PanelLine(symbol: "plus") {
                    TextField("Add Option", text: $newOption, prompt: Text("Add Option"))
                        .textFieldStyle(.plain)
                        .labelsHidden()
                        .onSubmit(addOption)
                }
                .padding(.horizontal, 8)
            }
            PanelDivider()
            PanelRow(title: String(localized: "Delete Field"), isDestructive: true) {
                // Back to the page it was opened from: the view's fields
                // or the base's.
                if window.optionsPath.count > 1 { window.optionsPath.removeLast() }
                model.deleteField(field, from: base)
            }
        }
    }

    private func addOption() {
        let option = newOption.trimmingCharacters(in: .whitespaces)
        newOption = ""
        guard !option.isEmpty, !(field.options ?? []).contains(option) else { return }
        update { $0.options = ($0.options ?? []) + [option] }
    }

    private func moveOption(_ option: String?, to target: String, after: Bool) -> Bool {
        guard let option, option != target, var options = field.options, options.contains(option) else { return false }
        options.removeAll { $0 == option }
        guard let index = options.firstIndex(of: target) else { return false }
        options.insert(option, at: after ? index + 1 : index)
        update { $0.options = options }
        return true
    }

    private func update(_ change: (inout FieldDefinition) -> Void) {
        var changed = field
        change(&changed)
        if changed != field { model.updateField(changed, in: base) }
    }
}

/// The types a field can be, the one it is checked. A pick goes back to
/// the field.
struct FieldTypePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let field: FieldDefinition

    var body: some View {
        let types = FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type]
        VStack(alignment: .leading, spacing: 0) {
            ForEach(types, id: \.self) { type in
                CheckRow(title: type.label, symbol: type.symbol, isOn: field.type == type) {
                    var changed = field
                    changed.type = type
                    if changed != field { model.updateField(changed, in: base) }
                    window.optionsPath.removeLast()
                }
            }
        }
    }
}

/// The number of stars of a Rating field, as a row of ten: a click on one
/// sets it, and the pointer shows what a click would.
struct StarCountPicker: View {
    let count: Int
    let set: (Int) -> Void
    @State private var hovered: Int?

    var body: some View {
        let shown = hovered ?? count
        HStack(spacing: 0) {
            ForEach(FieldDefinition.starCounts, id: \.self) { star in
                Image(systemName: "star.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(star <= shown ? Theme.star : Theme.emptyStar)
                    .padding(.horizontal, 1.5)
                    .contentShape(.rect)
                    .onHover { inside in
                        if inside {
                            hovered = star
                        } else if hovered == star {
                            hovered = nil
                        }
                    }
                    .onTapGesture { set(star) }
            }
            Text("\(shown)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.leading, 8)
        }
        .accessibilityElement()
        .accessibilityLabel("Stars")
        .accessibilityValue("\(count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment where count < FieldDefinition.starCounts.upperBound: set(count + 1)
            case .decrement where count > FieldDefinition.starCounts.lowerBound: set(count - 1)
            default: break
            }
        }
    }
}

/// An option of a choice field, as notes show it, and its color, picked
/// from the dot with Delete.
struct OptionLine: View {
    @Environment(AppModel.self) private var model
    let option: String
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 18)
            TagChip(tag: option, color: model.tagColor(option))
            Spacer(minLength: 8)
            Menu {
                menuItems
            } label: {
                Image(nsImage: MenuIcon.dot(model.tagColor(option), size: 14))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Color")
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .contentShape(.rect)
        .contextMenu { menuItems }
    }

    @ViewBuilder
    private var menuItems: some View {
        let selected = model.vaultConfig.tagColors[option]
        Toggle("Automatic", isOn: Binding(get: { selected == nil }, set: { _ in model.setTagColor(nil, for: option) }))
        Divider()
        ForEach(BaseColor.allCases) { color in
            Toggle(isOn: Binding(get: { selected == color.rawValue }, set: { _ in model.setTagColor(color, for: option) })) {
                Label {
                    Text(color.label)
                } icon: {
                    Image(nsImage: MenuIcon.dot(color.color))
                }
            }
        }
        Divider()
        Button("Delete Option", systemImage: "trash", role: .destructive, action: delete)
    }
}
