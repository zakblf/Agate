import SwiftUI
import VaultKit

// MARK: Templates

/// A base's templates, the default one first with a star, each with the
/// start of what it holds; a tap opens one.
struct TemplatesPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    @State private var deleting: NamedTemplate?

    var body: some View {
        let templates = model.config(of: node)?.templates ?? []
        PanelHint(text: templates.isEmpty
            ? String(localized: "New notes in \(model.displayName(node)) start empty. A template gives them properties and text to start from.")
            : String(localized: "+ starts new notes from the starred template. Hold it to pick another."))
        ForEach(Array(templates.enumerated()), id: \.element.id) { index, template in
            Button {
                model.options.push(.templateEditor(template.id))
            } label: {
                TemplateLine(template: template, isDefault: index == 0)
            }
            .buttonStyle(PanelButtonStyle())
            .contextMenu {
                if index > 0 {
                    Button("Use by Default", systemImage: "star") {
                        Task { await model.makeDefaultTemplate(template.id, in: node) }
                    }
                }
                Button("Delete Template", systemImage: "trash", role: .destructive) { deleting = template }
            }
        }
        PanelActionLine(symbol: "plus", title: String(localized: "New Template")) {
            Task {
                let id = await model.addTemplate(to: node)
                model.options.push(.templateEditor(id))
            }
        }
        .confirmsDeleting($deleting) { template in
            Task { await model.deleteTemplate(template.id, in: node) }
        }
    }
}

/// A template's name, a star on the default one, and the start of what it
/// holds.
private struct TemplateLine: View {
    let template: NamedTemplate
    let isDefault: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text")
                .foregroundStyle(Theme.secondaryText)
                .frame(width: PanelLook.symbolWidth)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(template.name)
                        .foregroundStyle(Color.primary)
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
            Spacer(minLength: 8)
            PanelValue()
        }
        .padding(.horizontal, PanelLook.textInset)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: PanelLook.lineHeight, alignment: .leading)
        .contentShape(.rect)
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
    @State private var deleting: NamedTemplate?
    @FocusState private var focused: Field?

    private enum Field { case name, title }

    private var template: NamedTemplate? { model.config(of: node)?.templates.first { $0.id == id } }

    var body: some View {
        let fields = model.config(of: node)?.fields ?? []
        VStack(alignment: .leading, spacing: 0) {
            names
            if !fields.isEmpty {
                PanelSection(title: String(localized: "Properties"))
                ForEach(fields) { field in
                    PanelLine(symbol: field.type.symbol, title: field.name) {
                        TemplateValue(field: field, value: Binding {
                            note.frontmatter[field.id]
                        } set: { value in
                            note.frontmatter[field.id] = value
                            save()
                        })
                    }
                    .padding(.horizontal, PanelLook.inset)
                }
            }
            textEditor
            PanelDivider()
            if model.config(of: node)?.templates.first?.id != id {
                PanelActionLine(symbol: "star", title: String(localized: "Use by Default")) {
                    Task { await model.makeDefaultTemplate(id, in: node) }
                }
            }
            PanelActionLine(symbol: "trash", title: String(localized: "Delete Template"), isDestructive: true) { deleting = template }
        }
        .confirmsDeleting($deleting) { _ in
            saveTask?.cancel()
            isLoaded = false
            model.options.back()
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

    /// Its name, and what new notes made from it are called.
    @ViewBuilder
    private var names: some View {
        PanelLine(symbol: "doc.text", title: String(localized: "Name")) {
            TextField("Template Name", text: $name)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Theme.secondaryText)
                .focused($focused, equals: .name)
                .submitLabel(.done)
                .onSubmit(saveName)
        }
        .padding(.horizontal, PanelLook.inset)
        PanelLine(symbol: "textformat", title: String(localized: "Note Title")) {
            TextField("Untitled", text: $title)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(Theme.secondaryText)
                .focused($focused, equals: .title)
                .submitLabel(.done)
                .onSubmit(saveTitle)
            Menu {
                Button("Date") { appendToTitle(NoteTemplate.dateToken) }
                Button("Time") { appendToTitle(NoteTemplate.timeToken) }
            } label: {
                Image(systemName: "plus.circle")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(minHeight: PanelLook.lineHeight)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Add the day or the time")
        }
        .padding(.horizontal, PanelLook.inset)
    }

    @ViewBuilder
    private var textEditor: some View {
        HStack {
            PanelSection(title: String(localized: "Text"))
            Spacer()
            Menu {
                Button("Title") { insert(NoteTemplate.titleToken) }
                Button("Date") { insert(NoteTemplate.dateToken) }
                Button("Time") { insert(NoteTemplate.timeToken) }
            } label: {
                Label("Insert", systemImage: "plus")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .panelMargins()
                    .padding(.top, 6)
                    .contentShape(.rect)
            }
        }
        TextEditor(text: $text, selection: $selection)
            .scrollContentBackground(.hidden)
            .frame(height: 150)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            .padding(.horizontal, PanelLook.textInset)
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

/// A property's value in a template, on the right of its line as the panel
/// shows values: a menu for a choice, a switch for a box, a menu of stars,
/// or text typed in place.
private struct TemplateValue: View {
    let field: FieldDefinition
    @Binding var value: PropertyValue?

    private static let today = NoteTemplate.dateToken

    var body: some View {
        switch field.type {
        case .select:
            let current = value?.textValue ?? ""
            let options = field.options ?? []
            menu(current.isEmpty ? nil : current) {
                Picker(field.name, selection: Binding { current } set: { value = $0.isEmpty ? nil : .text($0) }) {
                    Text("Empty").tag("")
                    ForEach(current.isEmpty || options.contains(current) ? options : options + [current], id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
            }
        case .multiSelect:
            let chosen = value?.listValue ?? []
            let options = field.options ?? []
            menu(chosen.isEmpty ? nil : chosen.joined(separator: ", ")) {
                ForEach(options + chosen.filter { !options.contains($0) }, id: \.self) { option in
                    Toggle(option, isOn: Binding {
                        chosen.contains(option)
                    } set: { isOn in
                        let values = isOn ? chosen + [option] : chosen.filter { $0 != option }
                        value = values.isEmpty ? nil : .list(values)
                    })
                    .toggleStyle(.automatic)
                }
            }
        case .checkbox:
            Toggle(field.name, isOn: Binding { value?.boolValue == true } set: { value = $0 ? .bool(true) : nil })
                .labelsHidden()
        case .date:
            let current = value?.textValue ?? ""
            menu(current.isEmpty ? nil : current == Self.today ? String(localized: "Day of Creation") : current) {
                Button("Empty") { value = nil }
                Button("Day of Creation") { value = .text(Self.today) }
            }
        case .rating:
            let current = value?.stars ?? 0
            menu(current == 0 ? nil : String(repeating: "★", count: current)) {
                Button("Empty") { value = nil }
                ForEach(1...field.starCount, id: \.self) { stars in
                    Button(String(repeating: "★", count: stars)) { value = .number(Double(stars)) }
                }
            }
        case .number:
            typed { Double($0.replacingOccurrences(of: ",", with: ".")).map(PropertyValue.number) }
                .keyboardType(.decimalPad)
        default:
            typed { $0.isEmpty ? nil : .text($0) }
        }
    }

    private func typed(_ read: @escaping (String) -> PropertyValue?) -> some View {
        TextField("Empty", text: Binding { value?.textValue ?? "" } set: { value = read($0) })
            .multilineTextAlignment(.trailing)
            .foregroundStyle(Theme.secondaryText)
    }

    /// The value, or "Empty", with the small arrows of a menu after it.
    private func menu<Items: View>(_ shown: String?, @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 5) {
                Text(shown ?? String(localized: "Empty"))
                    .foregroundStyle(shown == nil ? Theme.tertiaryText : Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .frame(minHeight: PanelLook.lineHeight)
            .contentShape(.rect)
        }
    }
}
