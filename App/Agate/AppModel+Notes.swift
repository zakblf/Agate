import Foundation
import VaultKit

// Notes and files: creating, renaming, moving, saving, reading, links
// between notes and images pasted into them.
extension AppModel {
    // MARK: Creating

    /// Creates a note in `base` (by default the open base, or on Home the
    /// base New Note proposes) with the values the open view's filters
    /// ask for, plus `properties` (a Kanban column's value).
    func createNote(
        in base: SidebarNode? = nil, title: String? = nil, properties: [Property] = [], templateID: String? = nil,
        select: Bool = true
    ) {
        guard let store, let base = base ?? newNoteBase, base.isOpen else { return }
        // Named as its template says, or "Untitled".
        let title = title ?? (base.config ?? BaseConfig()).newNoteTitle(templateID: templateID)
        let window = activeWindow
        let isOpenBase = base.id == window?.selectedBaseID
        var values = isOpenBase ? currentView.map { ViewEngine.newItemProperties(for: $0, config: base.config) } ?? [] : []
        for property in properties {
            values.removeAll { $0.key == property.key }
            values.append(property)
        }
        do {
            let url: URL
            if base.kind == .lockedBase {
                guard let key = keyring.key(for: base.lock?.key.id) else { return }
                url = try Locker(store: store, key: key).createNote(
                    inFolder: base.url, title: title, properties: values, template: base.config?.template(id: templateID)?.text)
            } else {
                url = try store.createNote(inBase: base.url, title: title, properties: values, templateID: templateID)
            }
            let id = store.relativePath(of: url)
            if select, !isOpenBase { window?.selectedBaseID = base.id }
            Task {
                // Only the new file is read; the base is already in memory.
                await session?.refresh(file: url)
                reloadSidebar()
                if select, let window, window.selectedBaseID == base.id {
                    window.titleFocusID = id
                    window.selectedItemID = id
                }
            }
        } catch {
            show(error)
        }
    }

    // MARK: Changing

    /// Writes the pending edits of `item` now, if it is open.
    func flush(_ item: BaseItem) {
        session?.document(at: item.url)?.flush()
    }

    /// Renames, moves or seals files off the main thread, after the open
    /// notes' edits, with no note written until `update` has followed them
    /// (`VaultSession.moveFiles`). An error is shown, from either.
    func moveFiles<T: Sendable>(_ work: @escaping @Sendable () throws -> T, then update: @escaping (T) throws -> Void) {
        guard let session else { return }
        Task {
            do {
                var failure: Error?
                _ = try await session.moveFiles(work) { result in
                    do { try update(result) } catch { failure = error }
                }
                if let failure { throw failure }
            } catch {
                show(error)
            }
        }
    }

    func renameItem(_ item: BaseItem, to title: String) {
        guard let store, title != item.title else { return }
        let source = item.url
        if item.isInLockedBase {
            guard let key = keyring.key(for: item.lockID) else { return }
            moveFiles({ try Locker(store: store, key: key).renameItem(at: source, to: title) }) { [weak self] _ in
                guard let self else { return }
                session?.moveDocument(from: source, to: source, title: title)
                session?.moveItem(item, to: source, title: title)
                Task { await self.reloadItems() }
            }
            return
        }
        let oldTitle = store.title(of: source)
        // The file moves first; the links to it, which means reading every
        // note, are rewritten after. A PDF or image locked on its own is
        // `Name.pdf.locked`.
        let isSealedWhole = item.isSealedWhole
        moveFiles({
            isSealedWhole
                ? try Locker.renameLockedFile(at: source, to: title)
                : try store.renameNote(at: source, to: title, rewritingLinks: false)
        }) { [weak self] url in
            guard let self else { return }
            let newTitle = store.title(of: url)
            // Seamless: the note keeps its row and stays open, under its
            // new name, in the same frame; the windows showing it follow it
            // rather than close it and open it again once it is read back.
            session?.moveDocument(from: source, to: url, title: newTitle)
            session?.moveItem(item, to: url, title: newTitle)
            remapPaths(from: item.id, to: store.relativePath(of: url))
            Task {
                if url.pathExtension.lowercased() == "md", newTitle != oldTitle {
                    do {
                        try await VaultSession.queuedWrite { try store.rewriteLinks(from: oldTitle, to: newTitle, renamed: url) }
                    } catch {
                        self.show(error)
                    }
                }
                await self.reloadItems()
                await self.refreshRecent()
            }
        }
    }

    func trash(_ item: BaseItem) {
        guard let store else { return }
        // After the note's last edits, and with none written meanwhile:
        // the copy set aside has everything typed, and no late write
        // brings the note back where it was.
        let url = item.url
        moveFiles({ try store.setAside(url) }) { [weak self] trashed in
            guard let self else { return }
            closeEverywhere(item)
            let title = item.kind == .locked ? String(localized: "Locked Note") : item.title
            offerUndo(String(localized: "Moved “\(title)” to the Trash"), action: String(localized: "Move to Trash")) { model in
                model.putBack(trashed, at: url)
            }
            Task {
                await self.reloadItems()
                self.reloadSidebar()
                await self.refreshRecent()
            }
        }
    }

    /// The bases a note can move to: every other unlocked base, any for a
    /// note in none.
    func moveTargets(for item: BaseItem) -> [SidebarNode] {
        let baseID = baseID(of: item)
        guard baseID.isEmpty || base(id: baseID)?.kind == .base else { return [] }
        return sidebar.flatMap(\.allBases).filter { $0.kind == .base && $0.id != baseID }
    }

    /// Moves a note or file to another base, with Undo. `staysOpen` shows it
    /// again there, when the active window has it open.
    func move(_ item: BaseItem, to base: SidebarNode, staysOpen: Bool = false) {
        guard let store, base.kind == .base else { return }
        let from = item.url.deletingLastPathComponent()
        guard from.standardizedFileURL != base.url.standardizedFileURL, self.base(of: item)?.kind != .lockedBase else { return }
        let source = item.url
        let target = base.url
        let reopens = staysOpen && activeWindow?.selectedItemID == item.id
        moveFiles({ try store.moveItem(source, toBase: target) }) { [weak self] moved in
            guard let self else { return }
            let url = moved.url
            session?.moveDocument(from: source, to: url, title: store.title(of: url))
            closeEverywhere(item)
            remapPaths(from: item.id, to: store.relativePath(of: url))
            reloadSidebar()
            Task {
                // Its images' paths may have changed with it.
                await self.session?.reloadOpenDocuments(at: [url.path])
                await self.reloadItems()
                await self.refreshAll()
                if reopens, let item = self.item(atPath: store.relativePath(of: url)) { self.open(item, inNewTab: false) }
            }
            offerUndo(String(localized: "Moved “\(item.title)” to \(base.name)"), action: String(localized: "Move Note")) { model in
                guard let store = model.store else { return }
                model.moveFiles({ try store.moveItem(url, toBase: from) }) { moved in
                    let back = moved.url
                    model.session?.moveDocument(from: url, to: back, title: store.title(of: back))
                    model.remapPaths(from: store.relativePath(of: url), to: store.relativePath(of: back))
                    model.reloadSidebar()
                    Task {
                        await model.session?.reloadOpenDocuments(at: [back.path])
                        await model.reloadItems()
                        await model.refreshAll()
                    }
                    if !moved.imagesLeft.isEmpty { throw VaultError.imagesNotCarried(moved.imagesLeft) }
                }
            }
            if !moved.imagesLeft.isEmpty { throw VaultError.imagesNotCarried(moved.imagesLeft) }
        }
    }

    /// Saves a pasted image next to a note and returns the Markdown that
    /// shows it. Locked notes get none, so no image leaks in clear (their
    /// editor is shown only while they are open, and an image pasted then
    /// would stay in clear once they close).
    func saveImage(_ data: Data, extension ext: String, for item: BaseItem) -> String? {
        guard let store, !item.isLocked else { return nil }
        do {
            let base = item.url.deletingLastPathComponent()
            let markdown = try store.saveAsset(data, extension: ext, inBase: base)
            // The new image needs no reading of the vault: only the list
            // of images, which covers find files in, takes it.
            // `![](.assets/Pasted….png)`: the file it names, in the base.
            if let path = String(markdown.dropFirst("![](".count).dropLast()).removingPercentEncoding {
                ownWrites[base.appendingPathComponent(path).path] = Date()
            }
            ownWrites[base.appendingPathComponent(VaultLayout.assetsDirectory).path] = Date()
            refreshImageFiles()
            return markdown
        } catch {
            show(error)
            return nil
        }
    }

    // MARK: Reading

    /// Closes a note in every window that shows it.
    func closeEverywhere(_ item: BaseItem) {
        for window in windows where window.selectedItemID == item.id {
            window.selectedItemID = nil
        }
    }

    /// An item by its path, for a note opened in its own window.
    func item(atPath path: String) -> BaseItem? {
        if let item = currentItem(id: path) { return item }
        if let moved = movedNotes[path] { return item(atPath: moved) }
        guard let store, let index, let item = try? index.item(path: path, in: store) else { return nil }
        guard let lockID = item.lockID else { return item }
        var opened = item
        opened.isUnlocked = keyring.contains(lockID)
        return opened
    }

    // MARK: Links

    /// Notes that link to `item` with `[[its title]]`, looked up off the
    /// main thread.
    func backlinks(for item: BaseItem) async -> [BaseItem] {
        guard let store, let index else { return [] }
        let (title, id) = (item.title, item.id)
        return await Task.detached(priority: .userInitiated) {
            ((try? index.backlinks(to: title, in: store)) ?? []).filter { $0.id != id }
        }.value
    }

    /// From the notes in memory: the editor asks on the main thread, where
    /// waiting on the index's readers would stall typing.
    func linkCompletions(for prefix: String) -> [String] {
        session?.titles(matching: prefix) ?? []
    }

    /// Follows a `[[link]]` written in `source`: opens the note with that
    /// title, or creates it in the base of `source` when there is none yet.
    func openLink(_ inner: String, from source: URL) {
        guard let store, let index else { return }
        let title = WikiLinks.target(of: inner)
        guard !title.isEmpty else { return }
        session?.document(at: source)?.flush()
        let base = source.deletingLastPathComponent()
        let baseID = store.relativePath(of: base)
        // Looked up off the main thread, which would otherwise wait on the
        // index's readers.
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                try? index.item(titled: title, preferredBase: baseID, in: store)
            }.value
            if let found {
                open(found)
            } else {
                createLinkedNote(titled: title, in: base)
            }
        }
    }

    /// The note a `[[link]]` names when there is none yet, in the base of
    /// the note it was written in, or New Note's for a file in none.
    private func createLinkedNote(titled title: String, in folder: URL) {
        guard let store else { return }
        let isInNoBase = store.relativePath(of: folder).isEmpty
        guard let base = isInNoBase ? newNoteBase?.url : folder, store.isBase(base) else { return }
        let baseID = store.relativePath(of: base)
        do {
            let url = try store.createNote(inBase: base, title: title)
            let window = activeWindow
            if window?.selectedBaseID != baseID { window?.selectedBaseID = baseID }
            Task {
                await session?.refresh(file: url)
                reloadSidebar()
                if window?.selectedBaseID == baseID { window?.selectedItemID = store.relativePath(of: url) }
            }
        } catch {
            show(error)
        }
    }
}
