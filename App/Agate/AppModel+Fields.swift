import SwiftUI
import VaultKit

// The fields of a base, the values notes give them, the colors of choice
// values, and the template new notes start from.
extension AppModel {
    // MARK: Fields

    @discardableResult
    func addField(named name: String, type: FieldType, options: [String] = [], to base: SidebarNode) -> FieldDefinition? {
        guard let field = (base.config ?? BaseConfig()).newField(named: name, type: type, options: options) else { return nil }
        updateConfig(of: base) { $0.fields.append(field) }
        return field
    }

    func updateField(_ field: FieldDefinition, in base: SidebarNode) {
        updateConfig(of: base) { $0.replaceField(field) }
    }

    /// Removes a field from the base, with Undo. The values stay in the
    /// notes, so nothing is lost if the field comes back.
    func deleteField(_ field: FieldDefinition, from base: SidebarNode) {
        guard let before = base.config else { return }
        updateConfig(of: base) { $0.removeField(field.id) }
        offerUndo(String(localized: "Deleted the field “\(field.name)”"), action: String(localized: "Delete Field")) { model in
            guard let base = model.base(id: base.id) else { return }
            model.updateConfig(of: base) { config in
                config.fields = before.fields
                config.views = before.views
            }
        }
    }

    // MARK: Values

    /// Sets one value of an item from a view (a table cell, a Kanban drop,
    /// a checklist box). The open note is saved first and reloaded after,
    /// so neither change overwrites the other.
    func setValue(_ value: PropertyValue?, field: String, for item: BaseItem) {
        guard let session, item.takesValues, !ViewEngine.isBuiltIn(field) else { return }
        let current = session.content(of: baseID(of: item)).items.first { $0.id == item.id } ?? item
        let old = ViewEngine.value(of: current, field: field)
        if old != value {
            registerUndo(String(localized: "Change Value")) { model in
                guard let item = model.currentItem(id: current.id) else { return }
                model.setValue(old, field: field, for: item)
            }
        }
        ownWrites[item.url.path] = Date()
        Task {
            do {
                try await session.setValue(value, field: field, of: item)
                NotificationCenter.default.post(name: .vaultFilesChanged, object: nil, userInfo: ["paths": [item.url.path]])
            } catch {
                show(error)
            }
        }
    }

    /// The values a field can take in the open base: its options, then the
    /// ones its notes already use.
    func suggestions(for field: FieldDefinition) -> [String] {
        let used = Set(items.flatMap { ViewEngine.value(of: $0, field: field.id)?.listValue ?? [] })
        let options = field.options ?? []
        return options + used.subtracting(options).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    // MARK: Colors of values

    func tagColor(_ tag: String) -> Color {
        tagBaseColor(tag).color
    }

    /// The color picked for a value, or the one its text gives it.
    func tagBaseColor(_ tag: String) -> BaseColor {
        if let name = vaultConfig.tagColors[tag], let color = BaseColor(rawValue: name) {
            return color
        }
        return BaseColor.stable(for: tag)
    }

    func setTagColor(_ color: BaseColor?, for tag: String) {
        updateVaultConfig { $0.tagColors[tag] = color?.rawValue }
    }

    // MARK: Templates

    /// Saves the text of one of a base's templates, the default one when
    /// `id` is nil. Default values it sets for properties the base does
    /// not define yet become new fields, so they show up on every note and
    /// in the views.
    func saveTemplate(_ text: String, id: String? = nil, for base: SidebarNode) {
        updateConfig(of: base) { $0.setTemplateText(text, id: id) }
    }

    /// Adds a template to a base and returns its id. A base's first
    /// template is its default.
    @discardableResult
    func addTemplate(to base: SidebarNode, named name: String? = nil, text: String = "") -> String {
        let template = NamedTemplate(name: name ?? (base.config ?? BaseConfig()).freeTemplateName, text: text)
        updateConfig(of: base) { $0.appendTemplate(template) }
        if !text.isEmpty { saveTemplate(text, id: template.id, for: base) }
        return template.id
    }

    func renameTemplate(_ id: String, to name: String, in base: SidebarNode) {
        updateConfig(of: base) { $0.renameTemplate(id, to: name) }
    }

    /// What new notes made from a template are named; empty for
    /// "Untitled".
    func setTemplateTitle(_ id: String, to pattern: String, in base: SidebarNode) {
        updateConfig(of: base) { $0.setTemplateTitle(id, to: pattern) }
    }

    /// Puts a template first, which makes it the one New Note uses.
    func makeDefaultTemplate(_ id: String, in base: SidebarNode) {
        updateConfig(of: base) { $0.makeDefaultTemplate(id) }
    }

    /// Deletes a template, with Undo.
    func deleteTemplate(_ id: String, in base: SidebarNode) {
        guard let templates = base.config?.templates, let index = templates.firstIndex(where: { $0.id == id }) else { return }
        let template = templates[index]
        updateConfig(of: base) { $0.templates.removeAll { $0.id == id } }
        offerUndo(String(localized: "Deleted the template “\(template.name)”"), action: String(localized: "Delete Template")) { model in
            guard let base = model.base(id: base.id) else { return }
            model.updateConfig(of: base) { config in
                config.templates.insert(template, at: min(index, config.templates.count))
            }
        }
    }

    /// Adds a note's text to its base's templates, named after it, with
    /// Undo, and shows the template in the Options panel.
    func useAsTemplate(_ item: BaseItem) {
        guard let store, let base = base(of: item) else { return }
        flush(item)
        do {
            var note = try VaultSession.readNote(at: item.url, store: store, keyring: keyring)
            // Each new note gets its own creation date.
            note.frontmatter["created"] = nil
            let before = base.config
            let id = addTemplate(to: base, named: item.title, text: try NoteCodec.encode(note))
            offerUndo(String(localized: "“\(item.title)” is now a template of \(base.name)"), action: String(localized: "Use as Template")) { model in
                guard let before, let base = model.base(id: base.id) else { return }
                model.updateConfig(of: base) { config in
                    config.templates = before.templates
                    config.fields = before.fields
                }
            }
            if let base = self.base(id: base.id) { showOptions(.templateEditor(id), of: base) }
        } catch {
            show(error)
        }
    }
}
