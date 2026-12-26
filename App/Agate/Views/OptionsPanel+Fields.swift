import SwiftUI
import VaultKit

// MARK: Fields shown by the view

/// The fields the view shows, in its order, then those it hides, each with
/// its switch: a drag moves a shown one. Content, the start of a note's
/// text, keeps its place under the title, on the layouts that can show it.
struct FieldsPage: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = base.config
        let shown = ShownFields.fields(for: view, config: config)
        let hidden = ShownFields.candidates(config: config).filter { field in !shown.contains { $0.id == field.id } }
        let canAddContent = view.canShowContent && !view.isContentShown
        OptionsForm {
            OptionsSection(
                title: String(localized: "Shown"),
                hint: shown.count > 1 ? String(localized: "Drag a field to move it.") : nil
            ) {
                LabeledContent {
                    Text("Always")
                } label: {
                    Label("Title", systemImage: "textformat")
                }
                if view.canShowContent, view.isContentShown { content }
                ForEach(shown) { line($0, isShown: true) }
                    .movable { ids in change { $0.show = ids } }
            }
            if canAddContent || !hidden.isEmpty {
                OptionsSection(title: String(localized: "Hidden")) {
                    if canAddContent { content }
                    ForEach(hidden) { line($0, isShown: false) }
                }
            }
        }
        // A field goes from one group to the other.
        .animation(Theme.motion, value: shown.map(\.id))
        .animation(Theme.motion, value: view.isContentShown)
    }

    private var content: some View {
        Toggle("Content", systemImage: "text.alignleft", isOn: Binding(
            get: { view.isContentShown }, set: { isOn in change { $0.showsContent = isOn } }))
    }

    private func line(_ field: FieldDefinition, isShown: Bool) -> some View {
        Toggle(field.name, systemImage: field.symbol, isOn: Binding(
            get: { isShown },
            set: { _ in
                let config = model.base(id: base.id)?.config
                change { $0.toggleShown(field.id, config: config) }
            }))
    }

    private func change(_ apply: (inout ViewConfig) -> Void) {
        ViewChanger(model: model, baseID: base.id, viewID: view.id).apply(apply)
    }
}

// MARK: Fields of the base

/// The base's fields: a click opens one, to rename it, change its type or
/// options, or delete it; New Field makes one, its name typed in place,
/// and opens it to pick its type.
struct BaseFieldsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let fields = base.config?.fields ?? []
        OptionsForm {
            if !fields.isEmpty {
                OptionsSection {
                    ForEach(fields) { field in
                        PageLine(field.name, symbol: field.symbol, value: field.type.label, page: .baseField(field.id))
                    }
                }
            }
            OptionsSection(hint: fields.isEmpty
                ? String(localized: "The base has no fields yet. Each one is a property of every note, such as a status or a date.")
                : nil
            ) {
                NewLine(title: String(localized: "New Field"), placeholder: String(localized: "Field Name")) { name in
                    guard let field = model.addField(named: name, type: .text, to: base) else { return }
                    window.optionsPath.append(.baseField(field.id))
                }
            }
        }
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

    /// An option as a line that moves.
    private struct Option: Identifiable {
        let id: String
    }

    var body: some View {
        OptionsForm {
            OptionsSection {
                LabeledContent {
                    InlineTextField(text: field.name, placeholder: String(localized: "Name"), alignment: .trailing) { name in
                        if !name.isEmpty { update { $0.name = name } }
                    }
                } label: {
                    Label("Name", systemImage: "textformat")
                }
                PickLine(
                    title: String(localized: "Type"), symbol: field.type.symbol,
                    values: FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type],
                    selection: Binding(get: { field.type }, set: { type in update { $0.type = type } })
                ) { $0.label }
                if field.type == .rating {
                    LabeledContent {
                        StarCountPicker(count: field.starCount) { count in update { $0.max = count } }
                    } label: {
                        Label("Stars", systemImage: "star")
                    }
                }
            }
            if field.type.hasOptions {
                let options = field.options ?? []
                OptionsSection(
                    title: String(localized: "Options"),
                    hint: options.count > 1 ? String(localized: "Drag an option to move it.") : nil
                ) {
                    ForEach(options.map(Option.init)) { option in
                        OptionLine(option: option.id) { update { $0.options?.removeAll { $0 == option.id } } }
                    }
                    .movable { options in update { $0.options = options } }
                    TypeLine(placeholder: String(localized: "Add Option"), text: $newOption, submit: addOption)
                }
            }
            OptionsSection {
                ActionLine(String(localized: "Delete Field"), symbol: "trash", isDestructive: true) {
                    window.optionsPath = OptionsPage.baseFields.path
                    model.deleteField(field, from: base)
                }
            }
        }
    }

    private func addOption() {
        let option = newOption.trimmingCharacters(in: .whitespaces)
        newOption = ""
        guard !option.isEmpty, !(field.options ?? []).contains(option) else { return }
        update { $0.options = ($0.options ?? []) + [option] }
    }

    /// Changes the field as the base has it then; one deleted meanwhile
    /// stays so.
    private func update(_ change: (inout FieldDefinition) -> Void) {
        guard let current = model.base(id: base.id)?.config?.field(field.id) else { return }
        var changed = current
        change(&changed)
        if changed != current { model.updateField(changed, in: base) }
    }
}

/// The number of stars of a Rating field, as a row of ten: a click on one
/// sets it, and the pointer shows what a click would.
private struct StarCountPicker: View {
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
private struct OptionLine: View {
    @Environment(AppModel.self) private var model
    let option: String
    let delete: () -> Void

    var body: some View {
        LabeledContent {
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
            .accessibilityLabel("Color of \(option)")
        } label: {
            TagChip(tag: option, color: model.tagColor(option))
        }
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
