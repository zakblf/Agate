import Foundation

// One value of a note, PDF or image set from a view (a table cell, a
// Kanban drop, a checklist box), the same way on the Mac and the iPhone.
extension VaultSession {
    /// Sets `field` of `item` to `value`: shown at once in its base's notes
    /// in memory, then written on the write queue, after the open note's
    /// pending edits, so neither change overwrites the other. A built-in
    /// field, or an item that takes no values, is left as it is, as is a
    /// note of a locked base whose key is closed.
    public func setValue(_ value: PropertyValue?, field: String, of item: BaseItem) async throws {
        guard !ViewEngine.isBuiltIn(field) else { return }
        let key = keyring.key(for: item.lockID)
        guard item.takesValues, !item.isInLockedBase || key != nil else { return }
        // Queued before the value's own write below, so it lands first.
        document(at: item.url)?.save()
        let content = content(of: (item.id as NSString).deletingLastPathComponent)
        let change = Self.change(setting: value, field: field)
        // Shown at once; the file is read back just after.
        if var updated = content.items.first(where: { $0.id == item.id }) {
            change(&updated.properties)
            if field == "tags" { updated.tags = value?.listValue ?? [] }
            content.replace(updated)
        }
        let (store, index) = (store, index)
        let url = item.url
        let isInLockedBase = item.isInLockedBase
        let isFile = item.kind != .note
        try await Self.queuedWrite {
            if isInLockedBase, let key {
                try Locker(store: store, key: key).updateProperties(at: url, change)
            } else {
                // A note or file locked on its own keeps its values in clear.
                try store.updateProperties(at: url, change)
                // A PDF's or image's values live in `base.json`, which the
                // index does not watch.
                if isFile { try index.invalidate(file: url, in: store) }
            }
        }
        await refresh(file: url)
    }

    /// What setting a value does to a note's properties. Tags are stored
    /// like any other field, but the index keeps them apart.
    nonisolated static func change(setting value: PropertyValue?, field: String) -> @Sendable (inout Frontmatter) -> Void {
        { frontmatter in
            if field == "tags" {
                frontmatter.tags = value?.listValue ?? []
            } else {
                frontmatter[field] = value
            }
        }
    }
}

