import Foundation
import SwiftUI
import VaultKit

// A base's settings, changed from the Options panel: its views, its
// fields, the template of new notes and the colors of choice values.
// They are shown at once and written to `base.json`, sealed for a locked
// base.
extension MobileModel {
    /// Changes a base's settings and saves them. The screens show the new
    /// settings at once; the change is then applied to the file as it is,
    /// on the write queue in the order changed, and the settings written
    /// are shown (`VaultSession.updateBaseSettings`): neither a value set
    /// meanwhile nor an earlier change is lost.
    func updateConfig(of node: SidebarNode, _ change: @escaping @Sendable (inout BaseConfig) -> Void) async {
        guard let store, let node = self.node(id: node.id), canOpen(node) else { return }
        let before = config(of: node) ?? BaseConfig()
        var config = before
        change(&config)
        guard config != before else { return }
        let url = node.url
        let isLocked = node.kind == .lockedBase
        let name = node.name
        let key = keyring.key(for: node.lock?.key.id)
        if isLocked, key == nil { return show(LockError.locked) }
        replaceConfig(config, of: node)
        do {
            let written = try await VaultSession.updateBaseSettings(at: url, store: store, lock: key.map { ($0, name) }, change)
            if let node = self.node(id: node.id) { replaceConfig(written, of: node) }
        } catch {
            show(error)
            // What is on disk is shown again.
            let stored = try? await runInBackground { () throws -> BaseConfig in
                if isLocked, let key { return try Locker(store: store, key: key).header(ofLockedBase: url).config }
                return try store.baseConfig(at: url)
            }
            if let stored, let node = self.node(id: node.id) { replaceConfig(stored, of: node) }
        }
    }

    private func replaceConfig(_ config: BaseConfig, of node: SidebarNode) {
        if node.kind == .lockedBase {
            if unlockedBases[node.id] != nil { unlockedBases[node.id] = config }
        } else {
            sidebar = sidebar.map { $0.replacingConfig(config, ofBase: node.id) }
        }
    }

    // MARK: Views

    /// Changes one view as it is when the change runs.
    func updateView(_ id: String, of node: SidebarNode, _ change: @escaping @Sendable (inout ViewConfig) -> Void) async {
        await updateConfig(of: node) { config in
            guard let index = config.views.firstIndex(where: { $0.id == id }) else { return }
            change(&config.views[index])
        }
    }

    /// How many cards a row of a Cards view holds on this iPhone: two
    /// unless set.
    func cardsPerRow(_ viewID: String, in node: SidebarNode) -> Int {
        phoneCardsPerRow[node.id + "/" + viewID] ?? 2
    }

    func setCardsPerRow(_ count: Int, of viewID: String, in node: SidebarNode) {
        phoneCardsPerRow[node.id + "/" + viewID] = count == 2 ? nil : count
    }

    /// One column at a time unless Options says otherwise, the next
    /// showing at the edge.
    func columnsPerScreen(_ viewID: String, in node: SidebarNode) -> Int {
        phoneColumnsPerScreen[node.id + "/" + viewID] ?? 1
    }

    func setColumnsPerScreen(_ count: Int, of viewID: String, in node: SidebarNode) {
        phoneColumnsPerScreen[node.id + "/" + viewID] = count == 1 ? nil : count
    }

    /// Puts the base's views in the order of `ids`; one not among them, as
    /// one made meanwhile, stays last.
    func orderViews(_ ids: [String], of node: SidebarNode) async {
        await updateConfig(of: node) { config in
            let views = config.views
            config.views = ids.compactMap { id in views.first { $0.id == id } } + views.filter { !ids.contains($0.id) }
        }
    }

    func renameView(_ id: String, of node: SidebarNode, to name: String) async {
        await updateConfig(of: node) { $0.renameView(id, to: name) }
    }

    /// Shows a view with another layout, keeping its filters and sorts.
    func setLayout(_ type: ViewType, of id: String, in node: SidebarNode) async {
        await updateConfig(of: node) { $0.setLayout(type, ofView: id) }
    }

    /// Copies a view next to it and shows the copy.
    func duplicateView(_ id: String, of node: SidebarNode) async {
        guard let view = config(of: node)?.views.first(where: { $0.id == id }) else { return }
        // The copy's id follows from the views it joins, the same here and
        // on disk.
        var shown = config(of: node) ?? BaseConfig()
        let copy = shown.insertCopy(of: view)
        await updateConfig(of: node) { $0.insertCopy(of: view) }
        selectView(copy.id, in: node)
    }

    /// Deletes a view, with Undo, and shows its neighbor. A base keeps at
    /// least one view.
    func deleteView(_ id: String, of node: SidebarNode) async {
        guard let views = config(of: node)?.views, views.count > 1,
              let index = views.firstIndex(where: { $0.id == id })
        else { return }
        let view = views[index]
        let neighbor = views[index == 0 ? 1 : index - 1].id
        await updateConfig(of: node) { $0.views.removeAll { $0.id == id } }
        selectView(neighbor, in: node)
        offerUndo(String(localized: "Deleted the view “\(view.name)”")) { [weak self] in
            guard let self, let node = self.node(id: node.id) else { return }
            await updateConfig(of: node) { $0.views.insert(view, at: min(index, $0.views.count)) }
            selectView(id, in: node)
        }
    }

    // MARK: Fields shown by a view

    /// Shows a field in a view, or hides it.
    func toggleShown(_ field: String, in id: String, of node: SidebarNode) async {
        let settings = config(of: node)
        await updateView(id, of: node) { view in view.toggleShown(field, config: settings) }
    }

    // MARK: Fields of a base

    @discardableResult
    func addField(named name: String, to node: SidebarNode) async -> FieldDefinition? {
        guard let field = config(of: node)?.newField(named: name, type: .text) else { return nil }
        await updateConfig(of: node) { $0.fields.append(field) }
        return field
    }

    func updateField(_ field: FieldDefinition, in node: SidebarNode) async {
        await updateConfig(of: node) { $0.replaceField(field) }
    }

    /// Changes how the notes of the base holding the item at `path` show
    /// their properties: their order, and which hide under the others.
    func updateNoteProperties(forItemAt path: String, _ change: @escaping @Sendable (inout BaseConfig) -> Void) async {
        guard let node = node(id: (path as NSString).deletingLastPathComponent) else { return }
        await updateConfig(of: node, change)
    }

    /// Removes a field from the base and from its views, with Undo. The
    /// values stay in the notes, so nothing is lost if the field comes back.
    func deleteField(_ field: FieldDefinition, from node: SidebarNode) async {
        guard let before = config(of: node) else { return }
        await updateConfig(of: node) { $0.removeField(field.id) }
        offerUndo(String(localized: "Deleted the field “\(field.name)”")) { [weak self] in
            guard let self, let node = self.node(id: node.id) else { return }
            await updateConfig(of: node) { config in
                config.fields = before.fields
                config.views = before.views
            }
        }
    }

    /// The color of a choice value, or nil for the one its text gives it.
    func setTagColor(_ color: BaseColor?, for tag: String) async {
        await updateVaultConfig { $0.tagColors[tag] = color?.rawValue }
    }

    // MARK: Templates

    /// Saves the text of one of a base's templates, the default one when
    /// `id` is nil. Values it gives properties the base does not define
    /// yet become new fields.
    func saveTemplate(_ text: String, id: String? = nil, for node: SidebarNode) async {
        await updateConfig(of: node) { $0.setTemplateText(text, id: id) }
    }

    /// Adds a template to a base and returns its id. A base's first
    /// template is its default.
    func addTemplate(to node: SidebarNode) async -> String {
        let template = NamedTemplate(name: (config(of: node) ?? BaseConfig()).freeTemplateName)
        await updateConfig(of: node) { $0.appendTemplate(template) }
        return template.id
    }

    func renameTemplate(_ id: String, to name: String, in node: SidebarNode) async {
        await updateConfig(of: node) { $0.renameTemplate(id, to: name) }
    }

    /// What new notes made from a template are named; empty for
    /// "Untitled".
    func setTemplateTitle(_ id: String, to pattern: String, in node: SidebarNode) async {
        await updateConfig(of: node) { $0.setTemplateTitle(id, to: pattern) }
    }

    /// Puts a template first, which makes it the one "+" uses.
    func makeDefaultTemplate(_ id: String, in node: SidebarNode) async {
        await updateConfig(of: node) { $0.makeDefaultTemplate(id) }
    }

    /// Deletes a template, with Undo.
    func deleteTemplate(_ template: NamedTemplate, in node: SidebarNode) async {
        guard let index = config(of: node)?.templates.firstIndex(where: { $0.id == template.id }) else { return }
        await updateConfig(of: node) { $0.templates.removeAll { $0.id == template.id } }
        offerUndo(String(localized: "Deleted the template “\(template.name)”")) { [weak self] in
            guard let self, let node = self.node(id: node.id) else { return }
            await updateConfig(of: node) { $0.templates.insert(template, at: min(index, $0.templates.count)) }
        }
    }
}

private extension SidebarNode {
    /// The tree with one base's settings replaced.
    func replacingConfig(_ config: BaseConfig, ofBase id: String) -> SidebarNode {
        var node = self
        if node.id == id, node.kind != .category { node.config = config }
        node.children = children.map { $0.replacingConfig(config, ofBase: id) }
        return node
    }
}
