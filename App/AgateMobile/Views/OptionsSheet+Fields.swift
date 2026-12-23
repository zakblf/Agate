import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// MARK: Fields

/// The fields the view shows, in its order, then those it hides. The eye
/// shows or hides one in this view only; Edit reorders the shown ones; a
/// field of the base opens its page.
struct FieldsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @Binding var path: [OptionsPage]

    var body: some View {
        let config = model.config(of: node)
        let shown = ShownFields.fields(for: view, config: config)
        let hidden = ViewEngine.allFields(config).filter { field in
            field.id != "title" && !shown.contains { $0.id == field.id }
        }
        List {
            Section {
                Label("Title", systemImage: "textformat")
                    .badge("Always")
                if view.canShowContent {
                    contentRow
                }
                ForEach(shown) { field in
                    row(field, isShown: true, config: config)
                }
                .onMove { source, destination in
                    Task { await model.moveShown(from: source, to: destination, in: view.id, of: node) }
                }
            } header: {
                Text("Shown in \(view.name)")
            }
            .listRowBackground(Color.clear)
            if !hidden.isEmpty {
                Section("Hidden") {
                    ForEach(hidden) { field in
                        row(field, isShown: false, config: config)
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
            } footer: {
                Text("The eye shows or hides a field in this view only. Edit reorders them. New fields are made in the base's Fields.")
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Fields")
        .toolbar { EditButton() }
    }

    /// Content, the start of a note's text, under the title: its eye, and
    /// no page.
    private var contentRow: some View {
        let isShown = view.isContentShown
        return HStack {
            Label("Content", systemImage: "text.alignleft")
                .foregroundStyle(isShown ? Color.primary : Theme.secondaryText)
            Spacer(minLength: 8)
            Button {
                Task { await model.toggleContent(in: view.id, of: node) }
            } label: {
                Image(systemName: isShown ? "eye" : "eye.slash")
                    .foregroundStyle(isShown ? Theme.secondaryText : Theme.tertiaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isShown ? String(localized: "Hide Content") : String(localized: "Show Content"))
        }
        .padding(.trailing, 22)
        .moveDisabled(true)
    }

    /// A field: its symbol and name, its eye, and its page when it is one
    /// of the base's own.
    @ViewBuilder
    private func row(_ field: FieldDefinition, isShown: Bool, config: BaseConfig?) -> some View {
        let line = HStack {
            Label(field.name, systemImage: field.type.symbol)
                .foregroundStyle(isShown ? Color.primary : Theme.secondaryText)
            Spacer(minLength: 8)
            Button {
                Task { await model.toggleShown(field.id, in: view.id, of: node) }
            } label: {
                Image(systemName: isShown ? "eye" : "eye.slash")
                    .foregroundStyle(isShown ? Theme.secondaryText : Theme.tertiaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isShown ? String(localized: "Hide \(field.name)") : String(localized: "Show \(field.name)"))
        }
        if config?.field(field.id) != nil {
            NavigationLink(value: OptionsPage.field(field.id)) { line }
        } else {
            // Kept clear of where the others' chevron is, so every eye
            // lines up.
            line.padding(.trailing, 22)
        }
    }
}

/// The base's fields, from its options: each opens its page, to rename
/// it, change its type or options, or delete it; New Field makes one and
/// opens it to pick its type.
struct BaseFieldsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @Binding var path: [OptionsPage]
    @State private var addsField = false
    @State private var newName = ""

    var body: some View {
        let fields = model.config(of: node)?.fields ?? []
        List {
            if !fields.isEmpty {
                Section {
                    ForEach(fields) { field in
                        NavigationLink(value: OptionsPage.field(field.id)) {
                            LabeledContent {
                                Text(field.type.label)
                            } label: {
                                Label(field.name, systemImage: field.type.symbol)
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Button {
                    newName = ""
                    addsField = true
                } label: {
                    Label("New Field", systemImage: "plus")
                }
                .foregroundStyle(Color.primary)
            } footer: {
                if fields.isEmpty {
                    Text("Each field is a property of every note of the base, such as a status or a date.")
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Fields")
        .nameCapsule(
            String(localized: "New Field"), isPresented: $addsField, name: $newName, placeholder: String(localized: "Field Name"), action: String(localized: "Add"),
            message: String(localized: "A text field. Pick its type next."), submit: add)
    }

    private func add() {
        let name = newName
        Task {
            if let field = await model.addField(named: name, to: node) {
                path.append(.field(field.id))
            }
        }
    }
}

/// The three layouts, the view's checked, as a choice in a list.
struct LayoutPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig
    @Binding var path: [OptionsPage]

    var body: some View {
        Form {
            Section {
                ForEach(ViewType.layouts, id: \.self) { type in
                    Button {
                        Task { await model.setLayout(type, of: view.id, in: node) }
                        if !path.isEmpty { path.removeLast() }
                    } label: {
                        HStack {
                            Label(type.defaultName, systemImage: type.symbol)
                            Spacer()
                            if view.type == type {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(Color.primary)
                    .accessibilityAddTraits(view.type == type ? .isSelected : [])
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Layout")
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
        IconPicker(current: view.iconChoice.text, color: nil) { icon in
            Task { await model.updateView(view.id, of: node) { $0.icon = icon == $0.type.symbol ? nil : icon } }
        }
        .navigationTitle("Icon")
        .toolbar {
            if view.icon != nil {
                ToolbarItem(placement: .bottomBar) {
                    Button("Use Layout Icon") {
                        Task { await model.updateView(view.id, of: node) { $0.icon = nil } }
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
    @Binding var path: [OptionsPage]
    @State private var name = ""
    @State private var newOption = ""
    @State private var confirmsDelete = false
    @FocusState private var isNameFocused: Bool

    var body: some View {
        Form {
            Section("Name") {
                TextField("Name", text: $name)
                    .submitLabel(.done)
                    .focused($isNameFocused)
                    .onSubmit(rename)
            }
            .listRowBackground(Color.clear)
            Section {
                // The type's icon once, gray on the left; its name alone on
                // the right.
                LabeledContent {
                    Menu {
                        Picker("Type", selection: Binding(get: { field.type }, set: { type in update { $0.type = type } })) {
                            ForEach(FieldType.choosable.contains(field.type) ? FieldType.choosable : FieldType.choosable + [field.type], id: \.self) { type in
                                Label(type.label, systemImage: type.symbol)
                                    .tag(type)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(field.type.label)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote.weight(.medium))
                        }
                        .foregroundStyle(Theme.secondaryText)
                    }
                } label: {
                    Label("Type", systemImage: field.type.symbol)
                        .labelStyle(.row)
                }
            }
            .listRowBackground(Color.clear)
            if field.type == .rating {
                Section {
                    // A tap on a star sets how many the field has.
                    let stars = field.starCount
                    LabeledContent("Stars") {
                        StarsView(value: stars, max: FieldDefinition.starCounts.upperBound, size: 16) { count in
                            update { $0.max = count ?? stars }
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            if field.type.hasOptions {
                Section("Options") {
                    ForEach(field.options ?? [], id: \.self) { option in
                        OptionRow(option: option)
                    }
                    .onMove { source, destination in
                        update { field in
                            var options = field.options ?? []
                            options.move(fromOffsets: source, toOffset: destination)
                            field.options = options
                        }
                    }
                    .onDelete { offsets in
                        update { field in
                            var options = field.options ?? []
                            options.remove(atOffsets: offsets)
                            field.options = options
                        }
                    }
                    TextField("Add Option", text: $newOption)
                        .submitLabel(.done)
                        .onSubmit(addOption)
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Button(role: .destructive) {
                    confirmsDelete = true
                } label: {
                    DestructiveLabel(String(localized: "Delete Field"))
                }
            } footer: {
                Text("Notes keep their values, so nothing is lost if the field comes back.")
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle(field.name)
        .toolbar {
            if field.type.hasOptions { EditButton() }
        }
        .onAppear { name = field.name }
        .onChange(of: isNameFocused) { _, isFocused in
            if !isFocused { rename() }
        }
        .alert("Delete the field “\(field.name)”?", isPresented: $confirmsDelete) {
            Button("Delete Field", role: .destructive) {
                // The page goes back on its own once the field is gone;
                // going back here as well would leave Fields too.
                let id = field.id
                Task { await model.deleteField(id, from: node) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func rename() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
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

    private func update(_ change: (inout FieldDefinition) -> Void) {
        var changed = field
        change(&changed)
        guard changed != field else { return }
        let updated = changed
        Task { await model.updateField(updated, in: node) }
    }
}

/// An option of a choice field, as notes show it, and its color.
struct OptionRow: View {
    @Environment(MobileModel.self) private var model
    let option: String

    var body: some View {
        let selected = model.vaultConfig.tagColors[option]
        HStack {
            TagChip(tag: option, color: model.tagColor(option))
            Spacer(minLength: 8)
            Menu {
                Picker("Color", selection: Binding(
                    get: { selected ?? "" },
                    set: { name in Task { await model.setTagColor(BaseColor(rawValue: name), for: option) } })) {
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
            } label: {
                Circle()
                    .fill(model.tagColor(option))
                    .frame(width: 16, height: 16)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Color of \(option)")
        }
    }
}
