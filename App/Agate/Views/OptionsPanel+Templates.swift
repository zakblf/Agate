import SwiftUI
import VaultKit

// MARK: Templates

/// A base's templates, what a new note of it can start from: the default
/// one first with a star, each with the start of its text. A click opens
/// one on its own page.
struct TemplatesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let templates = base.config?.templates ?? []
        OptionsForm {
            OptionsSection(hint: templates.isEmpty
                ? String(localized: "New notes in \(base.name) start empty. A template gives them properties and text to start from.")
                : String(localized: "New Note starts from the starred template. Its menu offers the others.")
            ) {
                ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
                    TemplateRow(template: template, isDefault: index == 0)
                        .contextMenu {
                            if index > 0 {
                                Button("Use by Default", systemImage: "star") { model.makeDefaultTemplate(template.id, in: base) }
                            }
                            Button("Delete Template", systemImage: "trash", role: .destructive) {
                                model.deleteTemplate(template.id, in: base)
                            }
                        }
                }
                ActionLine(String(localized: "New Template"), symbol: "plus") {
                    window.optionsPath.append(.templateEditor(model.addTemplate(to: base)))
                }
            }
        }
    }
}

/// A template's name, a star on the default one, and the start of what
/// it holds.
private struct TemplateRow: View {
    @Environment(WindowModel.self) private var window
    let template: NamedTemplate
    let isDefault: Bool

    var body: some View {
        Button {
            window.optionsPath.append(.templateEditor(template.id))
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.text")
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(template.name)
                        if isDefault {
                            Image(systemName: "star.fill")
                                .font(Theme.glyph)
                                .foregroundStyle(Theme.star)
                                .accessibilityLabel("Default")
                        }
                    }
                    Text(preview)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.tertiaryText)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// The values it sets, then its first lines, on one line.
    private var preview: String {
        let note = NoteCodec.decode(NoteTemplate.normalize(template.text))
        let values = note.frontmatter.properties.compactMap { property -> String? in
            let value = property.value.textValue ?? property.value.listValue.joined(separator: ", ")
            guard !value.isEmpty else { return nil }
            return "\(property.key): \(value)"
        }
        let lines = note.body.split(separator: "\n").map { Excerpt.plain($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
        let text = (values + lines).prefix(3).joined(separator: " · ")
        return text.isEmpty ? String(localized: "Empty") : text
    }
}

/// One template: its name and what new notes are called, the value it
/// gives each property, then its text, with the title, the day or the time
/// to insert where the cursor is. Saved as it changes, as note text with
/// its frontmatter.
struct TemplateEditorPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    let id: String
    @State private var note = Note()
    @State private var text = ""
    @State private var isLoaded = false
    @State private var saveTask: Task<Void, Never>?
    @State private var inserter = PlainTextEditor.TextInserter()

    private var template: NamedTemplate? { base.config?.templates.first { $0.id == id } }

    var body: some View {
        let fields = base.config?.fields ?? []
        OptionsForm {
            OptionsSection {
                LabeledContent {
                    InlineTextField(text: template?.name ?? "", placeholder: String(localized: "Template Name"), alignment: .trailing) { name in
                        model.renameTemplate(id, to: name, in: base)
                    }
                } label: {
                    Label("Name", systemImage: "doc.text")
                }
                LabeledContent {
                    HStack(spacing: 6) {
                        InlineTextField(text: template?.title ?? "", placeholder: String(localized: "Untitled"), alignment: .trailing) { pattern in
                            model.setTemplateTitle(id, to: pattern, in: base)
                        }
                        insertMenu(String(localized: "Add the day or the time to the title")) {
                            Button("Date") { appendToTitle(NoteTemplate.dateToken) }
                            Button("Time") { appendToTitle(NoteTemplate.timeToken) }
                        }
                    }
                } label: {
                    Label("Note Title", systemImage: "textformat")
                }
            }
            if !fields.isEmpty {
                OptionsSection(title: String(localized: "Properties")) {
                    ForEach(fields) { field in
                        LabeledContent {
                            TemplateValue(field: field, value: Binding(
                                get: { note.frontmatter[field.id] },
                                set: { value in
                                    note.frontmatter[field.id] = value
                                    save()
                                }))
                        } label: {
                            Label(field.name, systemImage: field.symbol)
                        }
                    }
                }
            }
            OptionsSection(title: String(localized: "Text")) {
                PlainTextEditor(text: $text, inserter: inserter)
                    .frame(height: 140)
                HStack {
                    Text("Insert")
                    Spacer()
                    insertMenu(String(localized: "Insert the new note's title, day or time")) {
                        Button("Title") { inserter.insert(NoteTemplate.titleToken) }
                        Button("Date") { inserter.insert(NoteTemplate.dateToken) }
                        Button("Time") { inserter.insert(NoteTemplate.timeToken) }
                    }
                }
            }
            OptionsSection {
                if base.config?.templates.first?.id != id {
                    ActionLine(String(localized: "Use by Default"), symbol: "star") { model.makeDefaultTemplate(id, in: base) }
                }
                ActionLine(String(localized: "Delete Template"), symbol: "trash", isDestructive: true) {
                    saveTask?.cancel()
                    isLoaded = false
                    window.optionsPath = OptionsPage.template.path
                    model.deleteTemplate(id, in: base)
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: text) { _, _ in scheduleSave() }
        .onDisappear(perform: save)
    }

    /// A small + with what it can insert.
    private func insertMenu<Items: View>(_ help: String, @ViewBuilder items: () -> Items) -> some View {
        Menu("Insert", systemImage: "plus.circle", content: items)
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(help)
    }

    private func appendToTitle(_ token: String) {
        let current = template?.title ?? ""
        let separator = current.isEmpty || current.hasSuffix(" ") ? "" : " "
        model.setTemplateTitle(id, to: current + separator + token, in: base)
    }

    private func load() {
        note = NoteCodec.decode(NoteTemplate.normalize(template?.text ?? ""))
        text = note.body
        isLoaded = true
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
        guard isLoaded, let base = model.base(id: self.base.id),
              let saved = base.config?.templates.first(where: { $0.id == id })
        else { return }
        var changed = note
        changed.body = text
        guard let encoded = try? NoteCodec.encode(changed), encoded != saved.text else { return }
        model.saveTemplate(encoded, id: id, for: base)
    }
}
