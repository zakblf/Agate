import SwiftUI
import VaultKit

// MARK: Fields shown by the view

/// The fields the view shows, in its order, then those it hides, each with
/// its switch: holding a shown one moves it.
struct FieldsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = model.config(of: node)
        let shown = ShownFields.fields(for: view, config: config)
        let hidden = ShownFields.hidden(for: view, config: config)
        OptionsForm {
            OptionsSection(
                title: String(localized: "Shown"),
                hint: shown.count > 1 ? String(localized: "Hold a field to move it.") : nil
            ) {
                LabeledContent {
                    Text("Always")
                } label: {
                    Label("Title", systemImage: "textformat")
                }
                ForEach(shown) { line($0, isShown: true) }
                    .movable { ids in
                        Task { await model.updateView(view.id, of: node) { $0.setShown(ids) } }
                    }
            }
            if !hidden.isEmpty {
                OptionsSection(title: String(localized: "Hidden")) {
                    ForEach(hidden) { line($0, isShown: false) }
                }
            }
        }
        // A field goes from one group to the other.
        .animation(Theme.motion, value: shown.map(\.id))
    }

    private func line(_ field: FieldDefinition, isShown: Bool) -> some View {
        Toggle(field.name, systemImage: field.symbol, isOn: Binding(
            get: { isShown },
            set: { _ in Task { await model.toggleShown(field.id, in: view.id, of: node) } }))
    }
}

// MARK: Fields of the base

/// The base's fields: a tap opens one, to rename it, change its type or
/// options, or delete it; New Field makes one, its name typed in place,
/// and opens it to pick its type.
struct BaseFieldsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let fields = model.config(of: node)?.fields ?? []
        OptionsForm {
            OptionsSection(hint: fields.isEmpty
                ? String(localized: "The base has no fields yet. Each one is a property of every note, such as a status or a date.")
                : nil
            ) {
                ForEach(fields) { field in
                    PageLine(field.name, symbol: field.symbol, value: field.type.label, page: .field(field.id))
                }
                NewLine(title: String(localized: "New Field"), placeholder: String(localized: "Field Name")) { name in
                    Task {
                        if let field = await model.addField(named: name, to: node) { model.options.push(.field(field.id)) }
                    }
                }
            }
        }
    }
}

/// A field of the base: its name, its type, its options with their
/// colors, and deleting it.
struct FieldPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let field: FieldDefinition
    @State private var name = ""
    @State private var newOption = ""
    @FocusState private var isNameFocused: Bool

    /// An option as a line that moves.
    private struct Option: Identifiable {
        let id: String
    }

    var body: some View {
        OptionsForm {
            OptionsSection {
                LabeledContent {
                    TextField("Name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .submitLabel(.done)
                        .focused($isNameFocused)
                        .onSubmit(rename)
                } label: {
                    Label("Name", systemImage: "textformat")
                }
                PageLine(String(localized: "Type"), symbol: field.type.symbol, value: field.type.label, page: .fieldType(field.id))
                if field.type == .rating {
                    // A tap on a star sets how many the field has.
                    let stars = field.starCount
                    LabeledContent {
                        StarsView(value: stars, max: FieldDefinition.starCounts.upperBound, size: 18) { count in
                            update { $0.max = count ?? stars }
                        }
                    } label: {
                        Label("Stars", systemImage: "star")
                    }
                }
            }
            if field.type.hasOptions {
                let options = field.options ?? []
                OptionsSection(
                    title: String(localized: "Options"),
                    hint: options.count > 1 ? String(localized: "Hold an option to move it.") : nil
                ) {
                    ForEach(options.map(Option.init)) { option in
                        OptionLine(option: option.id) {
                            update { $0.options?.removeAll { $0 == option.id } }
                        }
                    }
                    .movable { options in
                        update { $0.options = options }
                    }
                    TypeLine(placeholder: String(localized: "Add Option"), text: $newOption, submit: addOption)
                }
            }
            OptionsSection {
                // The page goes back on its own once the field is gone.
                DeleteLine(String(localized: "Delete Field")) { Task { await model.deleteField(field, from: node) } }
            }
        }
        .onAppear { name = field.name }
        .onChange(of: isNameFocused) { _, isFocused in
            if !isFocused { rename() }
        }
        .onDisappear(perform: rename)
    }

    private func rename() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Gone, or renamed already.
        guard model.config(of: node)?.field(field.id) != nil else { return }
        guard !trimmed.isEmpty else {
            name = field.name
            return
        }
        update { $0.name = trimmed }
    }

    private func addOption() {
        let option = newOption.trimmingCharacters(in: .whitespaces)
        newOption = ""
        guard !option.isEmpty, !(field.options ?? []).contains(option) else { return }
        update { $0.options = ($0.options ?? []) + [option] }
    }

    /// Changes the field as the base has it then.
    private func update(_ change: (inout FieldDefinition) -> Void) {
        let current = model.config(of: node)?.field(field.id) ?? field
        var changed = current
        change(&changed)
        guard changed != current else { return }
        let updated = changed
        Task { await model.updateField(updated, in: node) }
    }
}

/// The types a field can be, the one it is checked. A pick goes back to
/// the field.
struct FieldTypePage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let field: FieldDefinition

    var body: some View {
        let types = FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type]
        OptionsForm {
            OptionsSection {
                ForEach(types, id: \.self) { type in
                    CheckLine(title: type.label, symbol: type.symbol, isOn: field.type == type) {
                        var changed = field
                        changed.type = type
                        let updated = changed
                        if updated != field { Task { await model.updateField(updated, in: node) } }
                        model.options.back()
                    }
                }
            }
        }
    }
}

/// An option of a choice field, as notes show it, and its color, picked
/// from the dot with Delete.
private struct OptionLine: View {
    @Environment(MobileModel.self) private var model
    let option: String
    let delete: () -> Void

    var body: some View {
        LabeledContent {
            Menu {
                ColorChoices(option: option)
                Divider()
                Button("Delete Option", systemImage: "trash", role: .destructive, action: delete)
            } label: {
                Circle()
                    .fill(model.tagColor(option))
                    .frame(width: 16, height: 16)
                    .frame(width: Theme.buttonSize, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .padding(.trailing, -14)
            .accessibilityLabel("Color of \(option)")
        } label: {
            TagChip(tag: option, color: model.tagColor(option))
        }
    }
}

extension BaseColor {
    /// The color as a picture: a menu draws symbols in one color unless the
    /// image carries its own.
    var dot: UIImage {
        UIImage(systemName: "circle.fill")?.withTintColor(platformColor, renderingMode: .alwaysOriginal) ?? UIImage()
    }
}

/// The colors an option can have, the one it has checked: in its line of
/// Options, and above the notes grouped under it.
struct ColorChoices: View {
    @Environment(MobileModel.self) private var model
    let option: String

    var body: some View {
        Picker("Color", selection: Binding {
            model.vaultConfig.tagColors[option] ?? ""
        } set: { name in
            Task { await model.setTagColor(BaseColor(rawValue: name), for: option) }
        }) {
            Text("Automatic").tag("")
            ForEach(BaseColor.ofLabels) { color in
                Label {
                    Text(color.label)
                } icon: {
                    Image(uiImage: color.dot)
                }
                .tag(color.rawValue)
            }
        }
    }
}
