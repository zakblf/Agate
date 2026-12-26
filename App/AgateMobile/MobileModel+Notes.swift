import Foundation
import SwiftUI
import VaultKit

// Creating bases, categories and notes, writing open notes, renaming,
// setting one value from a view, and moving to the Trash.
extension MobileModel {
    /// Makes a base and opens it, as on the Mac: in the list, it could be
    /// far from what is on screen.
    func createBase(named name: String) async {
        guard let store else { return }
        do {
            let url = try await runInBackground { try store.createBase(named: name) }
            await reloadSidebar()
            open(.base(store.relativePath(of: url)))
        } catch {
            show(error)
        }
    }

    // MARK: Categories

    func createCategory(named name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard !vaultConfig.hasCategory(name) else {
            errorMessage = String(localized: "There is already a collection named “\(name)”.")
            return
        }
        await updateVaultConfig { _ = $0.addCategory(name) }
        await reloadSidebar()
    }

    /// Takes a category away; its bases stay, in no category.
    func deleteCategory(_ name: String) async {
        await updateVaultConfig { $0.removeCategory(name) }
        await reloadSidebar()
    }

    func renameCategory(_ name: String, to newName: String) async {
        let newName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != name else { return }
        if newName.lowercased() != name.lowercased(), vaultConfig.hasCategory(newName) {
            errorMessage = String(localized: "There is already a collection named “\(newName)”.")
            return
        }
        await updateVaultConfig { $0.renameCategory(name, to: newName) }
        await reloadSidebar()
    }

    /// Puts a dragged collection before another, or last.
    func moveCategory(_ name: String, before other: String?) async {
        await updateVaultConfig { $0.moveCategory(name, before: other) }
        await reloadSidebar()
    }

    /// Puts a dragged base before another, in that one's collection, or
    /// last in `collection` (nil for the bases in none).
    func placeBase(_ id: String, before target: SidebarNode?, in collection: String?) async {
        guard id != target?.id else { return }
        let group = target.map { category(of: $0) } ?? collection
        let shown = group.flatMap { name in sidebar.first { $0.kind == .category && $0.name == name }?.children }
            ?? sidebar.filter { $0.kind != .category }
        var ids = shown.map(\.id).filter { $0 != id }
        let index = target.flatMap { target in ids.firstIndex(of: target.id) } ?? ids.count
        ids.insert(id, at: index)
        let order = ids
        await updateVaultConfig { $0.setBases(order, in: group) }
        await reloadSidebar()
    }

    /// Puts a base at the end of a category, or in none. Only `vault.json`
    /// changes: the base's folder stays where it is.
    func setCategory(_ category: String?, of node: SidebarNode) async {
        await updateVaultConfig { $0.add(base: node.id, to: category) }
        await reloadSidebar()
    }

    /// The base a note made from Home goes to: the one opened last, or that
    /// of the note changed last, or the first one. A locked base only when
    /// there is no other, since its notes can't be moved out of it.
    var newNoteBase: SidebarNode? {
        let bases = allBases
        if let store, let lastOpened, lastOpened.vault == currentVaultID,
           let base = bases.first(where: { $0.kind == .base && WebSaveImporter.path(ofBase: $0.url, in: store) == lastOpened.base }) {
            return base
        }
        let last = recentItems.lazy.compactMap { self.homeBase(of: $0) }.first { $0.kind == .base }
        return last ?? bases.first { $0.kind == .base } ?? bases.first(where: canOpen)
    }

    /// Makes a note in `node` and opens it, the keyboard on its title. Made
    /// from the base's page, it takes the values that keep it in the view
    /// shown.
    func newNote(in node: SidebarNode, templateID: String? = nil) async {
        rememberOpenedBase(node)
        let config = config(of: node) ?? BaseConfig()
        let isShown = router?.path.contains { route in
            if case .base(let id) = route { self.node(id: id)?.id == node.id } else { false }
        } == true
        let view = isShown ? currentView(of: node) : nil
        let properties = view.map { ViewEngine.newItemProperties(for: $0, config: config) } ?? []
        let title = unusedTitle(config.newNoteTitle(templateID: templateID), in: node)
        if let path = await createNote(in: node, title: title, properties: properties, templateID: templateID, listsLater: true) {
            var document: NoteDocument?
            if let store { document = try? await session?.openDocument(at: store.url(forRelativePath: path)) }
            madeNote = (path, document)
            open(.note(path))
        }
    }

    /// A new note's name until it is given one, never the one an earlier
    /// new note had: the page under this one may still go by it.
    private func unusedTitle(_ title: String, in node: SidebarNode) -> String {
        guard let store else { return title }
        let folder = node.url
        let left = Set(moves.map(\.old))
        guard left.contains(store.relativePath(of: folder.appendingPathComponent(title + ".md"))) else { return title }
        return (2...).lazy.map { "\(title) \($0)" }.first { name in
            let url = folder.appendingPathComponent(name + ".md")
            return !left.contains(store.relativePath(of: url)) && !FileManager.default.fileExists(atPath: url.path)
        } ?? title
    }

    /// Creates a note in `node` and returns its path. `body` replaces the
    /// template's text when not empty. With `listsLater`, its base lists it
    /// once its page has slid in: a line added to a long list held the page
    /// back half a second, and moved the list under it.
    func createNote(
        in node: SidebarNode, title: String, body: String = "", properties: [Property] = [], templateID: String? = nil,
        listsLater: Bool = false
    ) async -> String? {
        guard let store else { return nil }
        let key = keyring.key(for: node.lock?.key.id)
        let kind = node.kind
        let url = node.url
        let template = config(of: node)?.template(id: templateID)?.text
        do {
            let created: URL = try await runInBackground { () throws -> URL in
                switch kind {
                case .lockedBase:
                    guard let key else { throw LockError.locked }
                    let locker = Locker(store: store, key: key)
                    let noteURL = try locker.createNote(inFolder: url, title: title, properties: properties, template: template)
                    if !body.isEmpty {
                        let read = try locker.readNote(at: noteURL)
                        var note = read.note
                        note.body = body
                        try locker.writeNote(note, title: read.title, at: noteURL)
                    }
                    return noteURL
                case .base, .category:
                    let noteURL = try store.createNote(inBase: url, title: title, properties: properties, templateID: templateID)
                    if !body.isEmpty {
                        var note = try store.readNote(at: noteURL)
                        note.body = body
                        try store.writeNote(note, at: noteURL)
                    }
                    return noteURL
                }
            }
            // Only the new note is read, so it opens at once: its base, the
            // other bases' settings and the vault's images did not change.
            if !listsLater { await session?.refresh(file: created) }
            Task {
                if listsLater {
                    try? await Task.sleep(for: .milliseconds(450))
                    await session?.refresh(file: created)
                }
                if content(of: node)?.isLoaded != true { await loadItems(node) }
                // Home is drawn anew: not while the note's page slides in.
                try? await Task.sleep(for: .milliseconds(700))
                await session?.refreshRecent()
            }
            return store.relativePath(of: created)
        } catch {
            show(error)
            return nil
        }
    }

    // MARK: Notes

    /// Writes every open note's pending edits now, before a file moves or
    /// the app leaves the screen.
    func flushDocuments() {
        session?.flushDocuments()
    }

    /// The same, without holding the main thread while iCloud or another
    /// app holds a file: for the steps that run in a task anyway.
    func saveDocuments() async {
        await session?.saveDocuments()
    }

    /// Runs file moves after the open notes' edits, off the main thread,
    /// with no note written until `update` has followed them
    /// (`VaultSession.moveFiles`).
    func moveFiles<T: Sendable>(_ work: @escaping @Sendable () throws -> T, then update: (T) -> Void = { _ in }) async throws -> T {
        guard let session else { return try await runInBackground(work) }
        return try await session.moveFiles(work, then: update)
    }

    /// Renames a note or file in clear and returns its new URL.
    func rename(at url: URL, to title: String) async -> URL? {
        guard let store else { return nil }
        do {
            // After the pending saves, and none of them while the links to
            // the note are rewritten.
            let renamed = try await moveFiles({ try store.renameNote(at: url, to: title) }) { renamed in
                self.session?.moveDocument(from: url, to: renamed, title: store.title(of: renamed))
                self.pathMoved(from: store.relativePath(of: url), to: store.relativePath(of: renamed))
            }
            await reloadBase(containing: url)
            await reloadBase(containing: renamed)
            return renamed
        } catch {
            show(error)
            return nil
        }
    }

    /// Sets one value of an item from a view (a checklist box, a board
    /// column).
    func setValue(_ value: PropertyValue?, field: String, for item: BaseItem) async {
        guard let session else { return }
        do {
            // Reads the note back, and its open page, once written.
            try await session.setValue(value, field: field, of: item)
        } catch {
            show(error)
            // Shown before it was written: what is on disk shows again.
            await session.refresh(file: item.url)
        }
        await session.refreshRecent()
    }

    /// Copies PDFs, images and Markdown files picked in the Files browser
    /// into a base; the originals stay where they are.
    func addFiles(_ urls: [URL], to node: SidebarNode) async {
        guard let store, node.kind == .base else { return }
        let base = node.url
        do {
            try await runInBackground {
                for url in urls {
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    _ = try store.copyItem(from: url, toBase: base)
                }
            }
        } catch {
            show(error)
        }
        await loadItems(node)
        await reloadSidebar()
    }

    /// What converting the folders of this vault into bases would make.
    func importCandidates() async -> [ImportCandidate] {
        guard let store else { return [] }
        return (try? await runInBackground { try VaultImporter.plan(for: store) }) ?? []
    }

    /// Turns the chosen folders of this vault into bases, where they are.
    func applyImport(_ candidates: [ImportCandidate]) async {
        guard let store, !candidates.isEmpty else { return }
        do {
            try await runInBackground { try VaultImporter.apply(candidates, in: store) }
        } catch {
            show(error)
        }
        await reloadSidebar()
        await refreshAll()
    }

    /// The item under the title just typed on its page, whose menu may be
    /// used before it is its name, and once the files on their way have
    /// moved.
    private func settled(_ item: BaseItem) async -> BaseItem {
        if let typed = typedTitle, typed.url == item.url {
            typedTitle = nil
            let title = typed.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != item.title { _ = await rename(at: item.url, to: title) }
        } else {
            _ = try? await moveFiles({})
        }
        let path = movedPath(item.id)
        guard let store, path != item.id else { return item }
        var moved = item
        moved.id = path
        moved.url = store.url(forRelativePath: path)
        moved.title = store.title(of: moved.url)
        return moved
    }

    /// Moves a note to the Trash, with Undo.
    func trash(_ item: BaseItem) async {
        let item = await settled(item)
        guard let store else { return }
        let url = item.url
        do {
            let trashed = try await moveFiles { try store.moveToTrash(url) }
            offerUndo(String(localized: "Moved “\(item.title)” to the Trash")) { [weak self] in
                guard let self, let store = self.store else { return }
                do {
                    _ = try await runInBackground { try store.putBack(trashed, at: url) }
                } catch {
                    self.show(error)
                }
                await self.reloadBase(containing: url)
                await self.reloadSidebar()
            }
        } catch {
            show(error)
        }
        await reloadBase(containing: url)
        await reloadSidebar()
    }

    /// The bases a note can move to: every other unlocked base, any for a
    /// note in none.
    func moveTargets(for item: BaseItem) -> [SidebarNode] {
        let baseID = (item.id as NSString).deletingLastPathComponent
        guard baseID.isEmpty || node(id: baseID)?.kind == .base else { return [] }
        return allBases.filter { $0.kind == .base && $0.id != baseID }
    }

    /// Moves a note or file to another base, with Undo.
    func move(_ item: BaseItem, to node: SidebarNode) async {
        let item = await settled(item)
        guard let store, node.kind == .base, moveTargets(for: item).contains(where: { $0.id == node.id }) else { return }
        let from = item.url
        let fromBase = from.deletingLastPathComponent()
        let base = node.url
        do {
            let moved = try await moveFiles({ try store.moveItem(from, toBase: base) }) { moved in
                self.session?.moveDocument(from: from, to: moved.url, title: store.title(of: moved.url))
                self.pathMoved(from: store.relativePath(of: from), to: store.relativePath(of: moved.url))
            }
            let url = moved.url
            // Its images' paths may have changed with it.
            await session?.reloadOpenDocuments(at: [url.path])
            await reloadBase(containing: from)
            await reloadBase(containing: url)
            if !moved.imagesLeft.isEmpty { show(VaultError.imagesNotCarried(moved.imagesLeft)) }
            offerUndo(String(localized: "Moved “\(item.title)” to \(displayName(node))")) { [weak self] in
                guard let self, let store = self.store else { return }
                do {
                    let moved = try await self.moveFiles({ try store.moveItem(url, toBase: fromBase) }) { moved in
                        self.session?.moveDocument(from: url, to: moved.url, title: store.title(of: moved.url))
                        self.pathMoved(from: store.relativePath(of: url), to: store.relativePath(of: moved.url))
                    }
                    let back = moved.url
                    await self.session?.reloadOpenDocuments(at: [back.path])
                    if !moved.imagesLeft.isEmpty { self.show(VaultError.imagesNotCarried(moved.imagesLeft)) }
                    await self.reloadBase(containing: url)
                    await self.reloadBase(containing: back)
                } catch {
                    self.show(error)
                }
            }
        } catch {
            show(error)
        }
    }

    /// Adds a note's text to its base's templates, named after it, with
    /// Undo.
    func useAsTemplate(_ item: BaseItem) async {
        guard let store, let node = node(id: (item.id as NSString).deletingLastPathComponent), canOpen(node) else { return }
        await saveDocuments()
        let url = item.url
        let keyring = keyring
        do {
            let text = try await runInBackground { () throws -> String in
                var note = try VaultSession.readNote(at: url, store: store, keyring: keyring)
                // Each new note gets its own creation date.
                note.frontmatter["created"] = nil
                return try NoteCodec.encode(note)
            }
            let before = config(of: node)
            let template = NamedTemplate(name: item.title)
            await updateConfig(of: node) { config in
                // A default left empty and unnamed gives way to the new one.
                if config.templates.count == 1, config.templates[0].id == NamedTemplate.defaultID,
                   config.templates[0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    config.templates = []
                }
                config.templates.append(template)
            }
            await saveTemplate(text, id: template.id, for: node)
            offerUndo(String(localized: "“\(item.title)” is now a template of \(displayName(node))")) { [weak self] in
                guard let self, let before, let node = self.node(id: node.id) else { return }
                await self.updateConfig(of: node) { config in
                    config.templates = before.templates
                    config.fields = before.fields
                }
            }
        } catch {
            show(error)
        }
    }

    func trash(_ node: SidebarNode) async {
        guard let store else { return }
        let url = node.url
        do {
            _ = try await moveFiles { try store.moveToTrash(url) }
            await reloadSidebar()
            await refreshAll()
        } catch {
            show(error)
        }
    }
}

// MARK: Links

extension MobileModel {
    /// The note a `[[link]]` written in the note at `path` names: the one
    /// with that title, or a new one in its base when there is none yet.
    func linkedNote(_ inner: String, from path: String) async -> String? {
        guard let store, let index = session?.index else { return nil }
        let title = WikiLinks.target(of: inner)
        guard !title.isEmpty else { return nil }
        let baseID = (path as NSString).deletingLastPathComponent
        let found = (try? await runInBackground { try index.item(titled: title, preferredBase: baseID, in: store) }) ?? nil
        if let found { return found.id }
        guard let node = baseID.isEmpty ? newNoteBase : node(id: baseID) else { return nil }
        return await createNote(in: node, title: title)
    }

    /// Titles of notes starting with `prefix`, for `[[` completion, from
    /// the notes in memory.
    func linkCompletions(for prefix: String) -> [String] {
        session?.titles(matching: prefix) ?? []
    }

    /// Notes that link to the note at `path` with `[[its title]]`.
    func backlinks(toNoteAt path: String, titled title: String) async -> [BaseItem] {
        guard let store, let index = session?.index, !title.isEmpty else { return [] }
        let links = (try? await runInBackground { try index.backlinks(to: title, in: store) }) ?? []
        return links.filter { $0.id != path }
    }
}
