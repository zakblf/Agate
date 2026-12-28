import SwiftUI
import VaultKit

// MARK: Templates

/// A base's templates, the default one first with a star, each with the
/// start of what it holds; a tap opens one.
struct TemplatesPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let templates = model.config(of: node)?.templates ?? []
        OptionsForm {
            OptionsSection(hint: templates.isEmpty
                ? String(localized: "New notes in \(node.name) start empty. A template gives them properties and text to start from.")
                : String(localized: "+ starts new notes from the starred template. Hold it to pick another.")
            ) {
                ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
                    NavigationLink(value: OptionsPage.templateEditor(template.id)) {
                        TemplateLine(template: template, isDefault: index == 0)
                    }
                    .contextMenu {
                        if index > 0 {
                            Button("Use by Default", systemImage: "star") {
                                Task { await model.makeDefaultTemplate(template.id, in: node) }
                            }
                        }
                        Button("Delete Template", systemImage: "trash", role: .destructive) {
                            Task { await model.deleteTemplate(template, in: node) }
                        }
                    }
                }
                ActionLine(String(localized: "New Template"), symbol: "plus") {
                    Task {
                        let id = await model.addTemplate(to: node)
                        model.options.push(.templateEditor(id))
                    }
                }
            }
        }
    }
}

/// A template's name, a star on the default one, and the start of what it
/// holds.
private struct TemplateLine: View {
    let template: NamedTemplate
    let isDefault: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(template.name)
                    if isDefault {
                        Image(systemName: "star.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.star)
                            .accessibilityLabel("Default")
                    }
                }
                Text(preview)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
            .lineLimit(1)
        } icon: {
            Image(systemName: "doc.text")
        }
    }

    /// The values it sets, then its first lines, on one line.
    private var preview: String {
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

/// One template, in lines: its name and what new notes are called, the
/// value it gives each property, then its text, with the title, the day
/// or the time to insert where the cursor is. Saved as it changes.
struct TemplateEditorPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let id: String
    @State private var note = Note()
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var name = ""
    @State private var title = ""
    @State private var isLoaded = false
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var focused: Field?

    private enum Field { case name, title }

    private var template: NamedTemplate? { model.config(of: node)?.templates.first { $0.id == id } }

    var body: some View {
        let fields = model.config(of: node)?.fields ?? []
        OptionsForm {
            names
            if !fields.isEmpty {
                OptionsSection(title: String(localized: "Properties")) {
                    ForEach(fields) { field in
                        LabeledContent {
                            TemplateValue(field: field, value: Binding {
                                note.frontmatter[field.id]
                            } set: { value in
                                note.frontmatter[field.id] = value
                                save()
                            })
                        } label: {
                            Label(field.name, systemImage: field.symbol)
                        }
                    }
                }
            }
            textEditor
            OptionsSection {
                if model.config(of: node)?.templates.first?.id != id {
                    ActionLine(String(localized: "Use by Default"), symbol: "star") {
                        Task { await model.makeDefaultTemplate(id, in: node) }
                    }
                }
                DeleteLine(String(localized: "Delete Template"), action: delete)
            }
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

    private func delete() {
        guard let template else { return }
        saveTask?.cancel()
        isLoaded = false
        model.options.back()
        Task { await model.deleteTemplate(template, in: node) }
    }

    /// Its name, and what new notes made from it are called.
    private var names: some View {
        OptionsSection {
            LabeledContent {
                TextField("Template Name", text: $name)
                    .multilineTextAlignment(.trailing)
                    .focused($focused, equals: .name)
                    .submitLabel(.done)
                    .onSubmit(saveName)
            } label: {
                Label("Name", systemImage: "doc.text")
            }
            LabeledContent {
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
                            .foregroundStyle(Theme.secondaryText)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Add the day or the time")
                }
            } label: {
                Label("Note Title", systemImage: "textformat")
            }
        }
    }

    private var textEditor: some View {
        Section {
            TextEditor(text: $text, selection: $selection)
                .scrollContentBackground(.hidden)
                .frame(height: 180)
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
                        .labelStyle(.titleAndIcon)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .contentShape(.rect)
                }
            }
        }
        .listRowBackground(Theme.card)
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
