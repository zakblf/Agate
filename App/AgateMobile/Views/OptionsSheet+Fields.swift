import SwiftUI
import VaultKit

// MARK: Fields shown by the view

/// The fields the view shows, in its order, then those it hides: holding
/// a shown one moves it, the eye shows or hides one, a tap opens a field
/// of the base. Content, the start of a note's text, keeps its place under
/// the title, on the layouts that can show it.
struct FieldsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        let config = model.config(of: node)
        let shown = ShownFields.fields(for: view, config: config)
        let hidden = ViewEngine.allFields(config).filter { field in
            field.id != "title" && !shown.contains { $0.id == field.id }
        }
        PanelLine(symbol: "textformat", title: String(localized: "Title")) {
            PanelValue(value: String(localized: "Always"), opensPage: false)
        }
        .padding(.horizontal, PanelLook.inset)
        if view.canShowContent {
            ShownLine(symbol: "text.alignleft", name: String(localized: "Content"), isShown: view.isContentShown) {
                Task { await model.toggleContent(in: view.id, of: node) }
            }
        }
        PanelReorderList(items: shown) { ids in
            Task { await model.updateView(view.id, of: node) { $0.show = ids } }
        } line: { field in
            line(field, isShown: true, config: config)
        }
        ForEach(hidden) { field in
            line(field, isShown: false, config: config)
        }
        PanelDivider()
        PanelHint(text: String(localized: "Hold a field to move it. The eye shows or hides it in this view only. New fields are made in the base's Fields."))
    }

    private func line(_ field: FieldDefinition, isShown: Bool, config: BaseConfig?) -> some View {
        ShownLine(symbol: field.type.symbol, name: field.name, isShown: isShown,
                  page: config?.field(field.id) == nil ? nil : .field(field.id)) {
            Task { await model.toggleShown(field.id, in: view.id, of: node) }
        }
    }
}

/// A field on the Visible Fields page: its symbol and name, its eye, and a
/// chevron when it is one of the base's own, which a tap opens.
private struct ShownLine: View {
    @Environment(MobileModel.self) private var model
    let symbol: String
    let name: String
    let isShown: Bool
    var page: OptionsPage?
    let toggle: () -> Void

    var body: some View {
        Button {
            if let page { model.options.push(page) } else { toggle() }
        } label: {
            PanelLine(title: name) {
                Image(systemName: symbol)
            } trailing: {
                // The eyes line up, with a chevron after them or not.
                PanelValue()
                    .opacity(page == nil ? 0 : 1)
                    .padding(.leading, 34)
            }
            .opacity(isShown ? 1 : 0.55)
        }
        .buttonStyle(PanelButtonStyle())
        .overlay(alignment: .trailing) {
            Button(action: toggle) {
                Image(systemName: isShown ? "eye" : "eye.slash")
                    .font(.subheadline)
                    .foregroundStyle(isShown ? Theme.secondaryText : Theme.tertiaryText)
                    .frame(width: Theme.buttonSize, height: PanelLook.lineHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.trailing, PanelLook.inset + PanelLook.textInset + 12)
            .accessibilityLabel(isShown ? String(localized: "Hide \(name)") : String(localized: "Show \(name)"))
        }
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
        if fields.isEmpty {
            PanelHint(text: String(localized: "The base has no fields yet. Each one is a property of every note, such as a status or a date."))
        }
        ForEach(fields) { field in
            PanelPageLine(symbol: field.type.symbol, title: field.name, value: field.type.label, page: .field(field.id))
        }
        PanelNewLine(title: String(localized: "New Field"), placeholder: String(localized: "Field Name")) { name in
            Task {
                if let field = await model.addField(named: name, to: node) { model.options.push(.field(field.id)) }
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
    @State private var confirmsDelete = false
    @FocusState private var isNameFocused: Bool

    /// An option as a line that moves.
    private struct Option: Identifiable {
        let id: String
    }

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.gray)
            .submitLabel(.done)
            .focused($isNameFocused)
            .onSubmit(rename)
            .padding(.horizontal, PanelLook.textInset)
            .padding(.bottom, 4)
            .onAppear { name = field.name }
            .onChange(of: isNameFocused) { _, isFocused in
                if !isFocused { rename() }
            }
            .onDisappear(perform: rename)
        PanelPageLine(symbol: field.type.symbol, title: String(localized: "Type"), value: field.type.label, page: .fieldType(field.id))
        if field.type == .rating {
            // A tap on a star sets how many the field has.
            let stars = field.starCount
            PanelSection(title: String(localized: "Stars"))
            StarsView(value: stars, max: FieldDefinition.starCounts.upperBound, size: 18) { count in
                update { $0.max = count ?? stars }
            }
            .frame(minHeight: PanelLook.lineHeight)
            .panelMargins()
        }
        if field.type.hasOptions {
            PanelSection(title: String(localized: "Options"))
            PanelReorderList(items: (field.options ?? []).map(Option.init)) { options in
                update { $0.options = options }
            } line: { option in
                OptionLine(option: option.id) {
                    update { $0.options?.removeAll { $0 == option.id } }
                }
            }
            PanelTypeLine(placeholder: String(localized: "Add Option"), text: $newOption, submit: addOption)
        }
        PanelDivider()
        PanelActionLine(symbol: "trash", title: String(localized: "Delete Field"), isDestructive: true) { confirmsDelete = true }
            .alert("Delete the field “\(field.name)”?", isPresented: $confirmsDelete) {
                Button("Delete Field", role: .destructive) {
                    // The page goes back on its own once the field is gone.
                    let id = field.id
                    Task { await model.deleteField(id, from: node) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Notes keep their values, so nothing is lost if the field comes back.")
            }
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
        ForEach(types, id: \.self) { type in
            PanelCheckLine(title: type.label, symbol: type.symbol, isOn: field.type == type) {
                var changed = field
                changed.type = type
                let updated = changed
                if updated != field { Task { await model.updateField(updated, in: node) } }
                model.options.back()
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
        let selected = model.vaultConfig.tagColors[option]
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.footnote)
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: PanelLook.symbolWidth)
            TagChip(tag: option, color: model.tagColor(option))
            Spacer(minLength: 8)
            Menu {
                Picker("Color", selection: Binding {
                    selected ?? ""
                } set: { name in
                    Task { await model.setTagColor(BaseColor(rawValue: name), for: option) }
                }) {
                    Text("Automatic").tag("")
                    ForEach(BaseColor.allCases) { color in
                        Label {
                            Text(color.label)
                        } icon: {
                            // Menus draw symbols in one color unless the
                            // image carries its own.
                            Image(uiImage: UIImage(systemName: "circle.fill")?
                                .withTintColor(UIColor(color.color), renderingMode: .alwaysOriginal) ?? UIImage())
                        }
                        .tag(color.rawValue)
                    }
                }
                Divider()
                Button("Delete Option", systemImage: "trash", role: .destructive, action: delete)
            } label: {
                Circle()
                    .fill(model.tagColor(option))
                    .frame(width: 16, height: 16)
                    .frame(width: Theme.buttonSize, height: PanelLook.lineHeight)
                    .contentShape(.rect)
            }
            .padding(.trailing, -14)
            .accessibilityLabel("Color of \(option)")
        }
        .panelMargins()
        .frame(minHeight: PanelLook.lineHeight)
        .contentShape(.rect)
    }
}
