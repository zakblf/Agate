import AppKit
import SwiftUI
import VaultKit

// MARK: Template

/// What each new note of the base starts with: a value for each field,
/// then the text. Saved as it changes, as note text with its frontmatter.
/// A base's templates, the default one first with a star, each with the
/// start of its text. A click opens one on its own page.
struct TemplatesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    var body: some View {
        let templates = base.config?.templates ?? []
        VStack(alignment: .leading, spacing: 0) {
            PanelHint(text: templates.isEmpty
                ? String(localized: "New notes in \(base.name) start empty. A template gives them properties and text to start from.")
                : String(localized: "New Note starts from the starred template. Its menu offers the others."))
                .padding(.top, 4)
                .padding(.bottom, 6)
            ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
                TemplateRow(template: template, isDefault: index == 0) {
                    window.optionsPath.append(.templateEditor(template.id))
                }
                .contextMenu {
                    if index > 0 {
                        Button("Use by Default") { model.makeDefaultTemplate(template.id, in: base) }
                    }
                    Button("Delete Template", role: .destructive) { model.deleteTemplate(template.id, in: base) }
                }
            }
            PanelRow(title: String(localized: "New Template"), symbol: "plus") {
                let id = model.addTemplate(to: base)
                window.optionsPath.append(.templateEditor(id))
            }
        }
    }
}

/// A template's name, a star on the default one, and the start of what
/// it holds.
struct TemplateRow: View {
    let template: NamedTemplate
    let isDefault: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            PanelLine(symbol: "doc.text") {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(template.name)
                            .lineLimit(1)
                        if isDefault {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.star)
                                .accessibilityLabel("Default")
                        }
                    }
                    Text(preview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 4)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(Theme.glyph)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(PanelButtonStyle())
        .help("Edit \(template.name)")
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

/// One template, in lines as the rest of the panel: its name and what new
/// notes are called, the value it gives each property, then its text,
/// with the title, the day or the time to insert where the cursor is.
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
        let isDefault = base.config?.templates.first?.id == id
        VStack(alignment: .leading, spacing: 0) {
            PanelSection(title: String(localized: "Template"))
            PanelLine(symbol: "doc.text") {
                Text("Name")
                    .lineLimit(1)
                Spacer(minLength: 8)
                InlineTextField(text: template?.name ?? "", placeholder: String(localized: "Template Name"), alignment: .trailing) { name in
                    model.renameTemplate(id, to: name, in: base)
                }
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            PanelLine(symbol: "textformat") {
                Text("Note Title")
                    .lineLimit(1)
                Spacer(minLength: 8)
                InlineTextField(text: template?.title ?? "", placeholder: String(localized: "Untitled"), alignment: .trailing) { pattern in
                    model.setTemplateTitle(id, to: pattern, in: base)
                }
                .foregroundStyle(.secondary)
                Menu {
                    Button("Date") { appendToTitle(NoteTemplate.dateToken) }
                    Button("Time") { appendToTitle(NoteTemplate.timeToken) }
                } label: {
                    Image(systemName: "plus.circle")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .foregroundStyle(.secondary)
                .fixedSize()
                .help("Add the day or the time to the title")
            }
            .padding(.horizontal, 8)
            if !fields.isEmpty {
                PanelSection(title: String(localized: "Properties"))
                PanelScroll(isLong: fields.count > 8, height: 260) {
                    ForEach(fields) { field in
                        PanelLine(symbol: field.symbol) {
                            Text(field.name)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            TemplateValue(field: field, value: Binding(
                                get: { note.frontmatter[field.id] },
                                set: { value in
                                    note.frontmatter[field.id] = value
                                    save()
                                }))
                        }
                        .padding(.horizontal, 8)
                    }
                }
            }
            HStack {
                PanelSection(title: String(localized: "Text"))
                Spacer()
                Menu {
                    Button("Title") { inserter.insert(NoteTemplate.titleToken) }
                    Button("Date") { inserter.insert(NoteTemplate.dateToken) }
                    Button("Time") { inserter.insert(NoteTemplate.timeToken) }
                } label: {
                    Label("Insert", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .foregroundStyle(.secondary)
                .fixedSize()
                .padding(.trailing, 10)
                .padding(.top, 6)
                .help("Insert the new note's title, day or time")
            }
            PlainTextEditor(text: $text, inserter: inserter)
                .frame(height: 140)
                .padding(2)
                .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                .padding(.horizontal, 8)
            PanelDivider()
            if !isDefault {
                PanelRow(title: String(localized: "Use by Default"), symbol: "star") {
                    model.makeDefaultTemplate(id, in: base)
                }
            }
            PanelRow(title: String(localized: "Delete Template"), isDestructive: true) {
                saveTask?.cancel()
                isLoaded = false
                window.optionsPath = OptionsPage.template.path
                model.deleteTemplate(id, in: base)
            }
        }
        .onAppear(perform: load)
        .onChange(of: text) { _, _ in scheduleSave() }
        .onDisappear(perform: save)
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

/// A property's value in a template, on the right of its line as the
/// panel shows values: a menu for a choice, a switch for a box, a menu of
/// stars, or text typed in place.
struct TemplateValue: View {
    let field: FieldDefinition
    @Binding var value: PropertyValue?

    private static let today = NoteTemplate.dateToken

    var body: some View {
        switch field.type {
        case .select:
            let current = value?.textValue ?? ""
            let options = field.options ?? []
            menu(current.isEmpty ? nil : current) {
                Button("Empty") { value = nil }
                Divider()
                ForEach(current.isEmpty || options.contains(current) ? options : options + [current], id: \.self) { option in
                    Toggle(option, isOn: Binding(get: { option == current }, set: { _ in value = .text(option) }))
                }
            }
        case .multiSelect:
            let chosen = value?.listValue ?? []
            let options = field.options ?? []
            menu(chosen.isEmpty ? nil : chosen.joined(separator: ", ")) {
                ForEach(options + chosen.filter { !options.contains($0) }, id: \.self) { option in
                    Toggle(option, isOn: Binding(
                        get: { chosen.contains(option) },
                        set: { isOn in
                            let values = isOn ? chosen + [option] : chosen.filter { $0 != option }
                            value = values.isEmpty ? nil : .list(values)
                        }))
                }
                if options.isEmpty, chosen.isEmpty {
                    Text("No options yet")
                }
            }
        case .checkbox:
            Toggle(field.name, isOn: Binding(get: { value?.boolValue == true }, set: { value = $0 ? .bool(true) : nil }))
                .toggleStyle(.switch)
                .switchTint()
                .controlSize(.mini)
                .labelsHidden()
        case .date:
            let current = value?.textValue ?? ""
            menu(current.isEmpty ? nil : current == Self.today ? String(localized: "Day of Creation") : current) {
                Button("Empty") { value = nil }
                Button("Day of Creation") { value = .text(Self.today) }
            }
        case .rating:
            let current = value?.numberValue.map { Int($0) } ?? 0
            let most = max(field.max ?? 5, 1)
            menu(current == 0 ? nil : String(repeating: "★", count: current) + String(repeating: "☆", count: max(0, most - current))) {
                Button("Empty") { value = nil }
                ForEach(1...most, id: \.self) { stars in
                    Button(String(repeating: "★", count: stars)) { value = .number(Double(stars)) }
                }
            }
        case .number:
            InlineTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), alignment: .trailing) { text in
                value = Double(text.replacingOccurrences(of: ",", with: ".")).map(PropertyValue.number)
            }
            .foregroundStyle(.secondary)
        default:
            InlineTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), alignment: .trailing) { text in
                value = text.isEmpty ? nil : .text(text)
            }
            .foregroundStyle(.secondary)
        }
    }

    /// The value, or "Empty", with the small arrows of a menu after it.
    private func menu<Items: View>(_ shown: String?, @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 4) {
                Text(shown ?? String(localized: "Empty"))
                    .foregroundStyle(shown == nil ? .tertiary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
