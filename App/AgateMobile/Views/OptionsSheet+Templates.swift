import SwiftUI
import UniformTypeIdentifiers
import VaultKit

// MARK: Template

/// A base's templates, the default one first with a star, each with the
/// start of what it holds; a tap opens one.
struct TemplatesPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @Binding var path: [OptionsPage]
    @State private var deleting: NamedTemplate?

    var body: some View {
        let templates = model.config(of: node)?.templates ?? []
        Form {
            if !templates.isEmpty {
                Section {
                    ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
                        NavigationLink(value: OptionsPage.templateEditor(template.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(template.name)
                                    if index == 0 {
                                        Image(systemName: "star.fill")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.star)
                                            .accessibilityLabel("Default")
                                    }
                                }
                                Text(Self.preview(of: template))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .swipeActions {
                            // Not a destructive role: the row would leave
                            // before the answer.
                            Button("Delete") { deleting = template }
                                .tint(.red)
                            if index > 0 {
                                Button("Default") {
                                    Task { await model.makeDefaultTemplate(template.id, in: node) }
                                }
                                .tint(.gray)
                            }
                        }
                    }
                } footer: {
                    Text("+ starts new notes from the starred template. Hold it to pick another.")
                }
                .listRowBackground(Color.clear)
            }
            Section {
                Button {
                    Task {
                        let id = await model.addTemplate(to: node)
                        path.append(.templateEditor(id))
                    }
                } label: {
                    Label("New Template", systemImage: "plus")
                }
                .foregroundStyle(Color.primary)
            } footer: {
                if templates.isEmpty {
                    Text("New notes in \(model.displayName(node)) start empty. A template gives them properties and text to start from.")
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle("Templates")
        .confirmsDeleting($deleting) { template in
            Task { await model.deleteTemplate(template.id, in: node) }
        }
    }

    /// The values it sets, then its first lines, on one line.
    static func preview(of template: NamedTemplate) -> String {
        let note = NoteCodec.decode(NoteTemplate.normalize(template.text))
        let values = note.frontmatter.properties.compactMap { property -> String? in
            let value = property.value.textValue ?? property.value.listValue.joined(separator: ", ")
            return value.isEmpty ? nil : "\(property.key): \(value)"
        }
        let lines = note.body.split(separator: "\n").map { Excerpt.plain($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
        let text = (values + lines).prefix(3).joined(separator: " · ")
        return text.isEmpty ? String(localized: "Empty") : text
    }
}

private extension View {
    /// Asks before a template goes: its text goes with it.
    func confirmsDeleting(_ template: Binding<NamedTemplate?>, perform: @escaping (NamedTemplate) -> Void) -> some View {
        alert(
            "Delete the template “\(template.wrappedValue?.name ?? "")”?",
            isPresented: Binding { template.wrappedValue != nil } set: { if !$0 { template.wrappedValue = nil } },
            presenting: template.wrappedValue
        ) { template in
            Button("Delete Template", role: .destructive) { perform(template) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The notes made from it stay as they are.")
        }
    }
}

/// One template, in rows: its name and what new notes are called, the
/// value it gives each property, then its text, with the title, the day
/// or the time to insert where the cursor is. Saved as it changes.
struct TemplateEditorPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let id: String
    @Binding var path: [OptionsPage]
    @State private var note = Note()
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var name = ""
    @State private var title = ""
    @State private var isLoaded = false
    @State private var saveTask: Task<Void, Never>?
    @State private var deleting: NamedTemplate?
    @FocusState private var focused: Field?

    private enum Field { case name, title }

    private var template: NamedTemplate? { model.config(of: node)?.templates.first { $0.id == id } }

    var body: some View {
        let fields = model.config(of: node)?.fields ?? []
        let isDefault = model.config(of: node)?.templates.first?.id == id
        Form {
            Section {
                LabeledContent("Name") {
                    TextField("Template Name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .name)
                        .submitLabel(.done)
                        .onSubmit(saveName)
                }
                LabeledContent("Note Title") {
                    HStack(spacing: 8) {
                        TextField("Untitled", text: $title)
                            .multilineTextAlignment(.trailing)
                            .focused($focused, equals: .title)
                            .submitLabel(.done)
                            .onSubmit(saveTitle)
                        Menu {
                            Button("Date") { appendToTitle(NoteTemplate.dateToken) }
                            Button("Time") { appendToTitle(NoteTemplate.timeToken) }
                        } label: {
                            Image(systemName: "plus.circle")
                        }
                        .accessibilityLabel("Add the day or the time")
                    }
                }
            } header: {
                Text("Template")
            } footer: {
                Text("Left empty, new notes are called “Untitled”.")
            }
            .listRowBackground(Color.clear)
            if !fields.isEmpty {
                Section("Properties") {
                    ForEach(fields) { field in
                        TemplateValue(field: field, value: Binding(
                            get: { note.frontmatter[field.id] },
                            set: { value in
                                note.frontmatter[field.id] = value
                                save()
                            }))
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                TextEditor(text: $text, selection: $selection)
                    .frame(minHeight: 180)
            } header: {
                HStack {
                    Text("Text")
                    Spacer()
                    Menu {
                        Button("Title") { insert(NoteTemplate.titleToken) }
                        Button("Date") { insert(NoteTemplate.dateToken) }
                        Button("Time") { insert(NoteTemplate.timeToken) }
                    } label: {
                        Label("Insert", systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                            .textCase(nil)
                    }
                }
            }
            .listRowBackground(Color.clear)
            Section {
                if !isDefault {
                    Button {
                        Task { await model.makeDefaultTemplate(id, in: node) }
                    } label: {
                        Label("Use by Default", systemImage: "star")
                    }
                    .foregroundStyle(Color.primary)
                }
                Button(role: .destructive) {
                    deleting = template
                } label: {
                    DestructiveLabel(String(localized: "Delete Template"))
                }
            }
            .listRowBackground(Color.clear)
        }
        .panelBackground()
        .labelStyle(.row)
        .navigationTitle(template?.name ?? String(localized: "Template"))
        .confirmsDeleting($deleting) { _ in
            saveTask?.cancel()
            isLoaded = false
            if !path.isEmpty { path.removeLast() }
            Task { await model.deleteTemplate(id, in: node) }
        }
        .onAppear(perform: load)
        .onChange(of: text) { _, _ in scheduleSave() }
        .onChange(of: focused) { old, _ in
            if old == .name { saveName() }
            if old == .title { saveTitle() }
        }
        .onDisappear {
            saveName()
            saveTitle()
            save()
        }
    }

    private func load() {
        guard !isLoaded, let template else { return }
        note = NoteCodec.decode(NoteTemplate.normalize(template.text))
        text = note.body
        name = template.name
        title = template.title ?? ""
        isLoaded = true
    }

    private func saveName() {
        guard isLoaded, name.trimmingCharacters(in: .whitespaces) != template?.name else { return }
        let name = name
        Task { await model.renameTemplate(id, to: name, in: node) }
    }

    private func saveTitle() {
        guard isLoaded, title.trimmingCharacters(in: .whitespaces) != (template?.title ?? "") else { return }
        let title = title
        Task { await model.setTemplateTitle(id, to: title, in: node) }
    }

    private func appendToTitle(_ token: String) {
        let separator = title.isEmpty || title.hasSuffix(" ") ? "" : " "
        title += separator + token
        saveTitle()
    }

    /// Puts a placeholder where the cursor is, or at the end.
    private func insert(_ token: String) {
        if let selection, case .selection(let range) = selection.indices {
            let offset = text.distance(from: text.startIndex, to: range.lowerBound)
            text.replaceSubrange(range, with: token)
            self.selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: offset + token.count))
        } else {
            text += token
        }
    }

    /// Typing saves after a pause, not on every key.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func save() {
        saveTask?.cancel()
        guard isLoaded, let saved = template else { return }
        var changed = note
        changed.body = text
        guard let encoded = try? NoteCodec.encode(changed), encoded != saved.text else { return }
        Task { await model.saveTemplate(encoded, id: id, for: node) }
    }
}

/// A field's value in the template, picked as its type is: an option, a
/// box, a day, a number of stars, or typed.
struct TemplateValue: View {
    let field: FieldDefinition
    @Binding var value: PropertyValue?

    private static let today = NoteTemplate.dateToken

    var body: some View {
        switch field.type {
        case .select:
            let current = value?.textValue ?? ""
            let options = field.options ?? []
            Picker(field.name, selection: Binding(get: { current }, set: { value = $0.isEmpty ? nil : .text($0) })) {
                Text("Empty").tag("")
                ForEach(current.isEmpty || options.contains(current) ? options : options + [current], id: \.self) { option in
                    Text(option).tag(option)
                }
            }
        case .multiSelect:
            let chosen = value?.listValue ?? []
            let options = field.options ?? []
            LabeledContent(field.name) {
                Menu {
                    ForEach(options + chosen.filter { !options.contains($0) }, id: \.self) { option in
                        Toggle(option, isOn: Binding(
                            get: { chosen.contains(option) },
                            set: { isOn in
                                let values = isOn ? chosen + [option] : chosen.filter { $0 != option }
                                value = values.isEmpty ? nil : .list(values)
                            }))
                    }
                } label: {
                    Text(chosen.isEmpty ? String(localized: "Empty") : chosen.joined(separator: ", "))
                        .lineLimit(1)
                }
            }
        case .checkbox:
            Toggle(field.name, isOn: Binding(get: { value?.boolValue == true }, set: { value = $0 ? .bool(true) : nil }))
                .toggleStyle(.box)
        case .date:
            let current = value?.textValue ?? ""
            Picker(field.name, selection: Binding(get: { current }, set: { value = $0.isEmpty ? nil : .text($0) })) {
                Text("Empty").tag("")
                Text("Day of Creation").tag(Self.today)
                if !current.isEmpty, current != Self.today {
                    Text(current).tag(current)
                }
            }
        case .rating:
            let current = value?.numberValue.map { Int($0) } ?? 0
            Picker(field.name, selection: Binding(get: { current }, set: { value = $0 == 0 ? nil : .number(Double($0)) })) {
                Text("Empty").tag(0)
                ForEach(1...max(field.max ?? 5, 1), id: \.self) { stars in
                    Text(String(repeating: "★", count: stars)).tag(stars)
                }
            }
        case .number:
            LabeledContent(field.name) {
                TextField("Empty", text: Binding(
                    get: { value?.textValue ?? "" },
                    set: { text in value = Double(text.replacingOccurrences(of: ",", with: ".")).map(PropertyValue.number) }))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
        default:
            LabeledContent(field.name) {
                TextField("Empty", text: Binding(
                    get: { value?.textValue ?? "" },
                    set: { value = $0.isEmpty ? nil : .text($0) }))
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

// MARK: Names
