import Foundation
import VaultKit

// The views of the open base: which one is shown, what it shows, and
// adding, changing, ordering and deleting them.
extension AppModel {
    /// Saves a changed view of the open base.
    func updateView(_ view: ViewConfig) {
        guard let base = selectedBase else { return }
        updateView(view, in: base)
    }

    /// Saves a changed view of a base, from the window that shows it. A
    /// sort only tried in the table stays tried: a view handed back with
    /// it keeps its saved sort, and any other sort is saved.
    func updateView(_ view: ViewConfig, in base: SidebarNode) {
        var view = view
        let key = UnsavedSortKey(baseID: base.id, viewID: view.id)
        if let saved = base.config?.views.first(where: { $0.id == view.id }), let tried = unsavedSorts[key] {
            if view.sort == tried {
                view.sort = saved.sort
            } else {
                unsavedSorts[key] = nil
            }
            guard view != saved else { return }
        }
        updateConfig(of: base) { config in
            if let index = config.views.firstIndex(where: { $0.id == view.id }) {
                config.views[index] = view
            }
        }
    }

    /// Tries a sort picked in a table's column: the view shows it, and
    /// Update View saves it.
    func trySort(_ sort: [SortRule]?, of viewID: String, in base: SidebarNode) {
        guard let saved = base.config?.views.first(where: { $0.id == viewID }) else { return }
        unsavedSorts[UnsavedSortKey(baseID: base.id, viewID: viewID)] = sort == saved.sort ? nil : .some(sort)
    }

    /// A view as it shows, with the sort tried on it.
    func shownView(_ view: ViewConfig, in baseID: String) -> ViewConfig {
        guard let sort = unsavedSorts[UnsavedSortKey(baseID: baseID, viewID: view.id)] else { return view }
        var shown = view
        shown.sort = sort
        return shown
    }

    /// Whether the view shows a sort not saved to it.
    func hasUnsavedSort(_ viewID: String, in baseID: String) -> Bool {
        unsavedSorts[UnsavedSortKey(baseID: baseID, viewID: viewID)] != nil
    }

    /// Writes the sort tried on a view to it.
    func saveSort(of viewID: String, in base: SidebarNode) {
        let key = UnsavedSortKey(baseID: base.id, viewID: viewID)
        guard let sort = unsavedSorts[key] else { return }
        unsavedSorts[key] = nil
        updateConfig(of: base) { config in
            if let index = config.views.firstIndex(where: { $0.id == viewID }) {
                config.views[index].sort = sort
            }
        }
    }

    /// Puts back the sort saved to a view.
    func revertSort(of viewID: String, in baseID: String) {
        unsavedSorts[UnsavedSortKey(baseID: baseID, viewID: viewID)] = nil
    }

    func renameView(_ view: ViewConfig, to name: String) {
        guard let base = selectedBase else { return }
        updateConfig(of: base) { $0.renameView(view.id, to: name) }
    }

    /// Adds a view of the open base and opens it: with its name given, or
    /// with the layout's name, typed over at once in the views' menu.
    func addView(_ type: ViewType, named name: String? = nil) {
        guard let base = selectedBase else { return }
        let config = base.config ?? BaseConfig()
        let id = config.freeViewID(for: type)
        let typed = name?.trimmingCharacters(in: .whitespaces) ?? ""
        let view = config.withLayoutDefaults(ViewConfig(id: id, name: typed.isEmpty ? type.defaultName : typed, type: type))
        updateConfig(of: base) { $0.views.append(view) }
        selectView(id)
        if name == nil { activeWindow?.renamingViewID = id }
    }

    /// Shows a view with another layout, keeping its filters and sorts.
    func setLayout(_ type: ViewType, of view: ViewConfig) {
        guard view.type != type, let base = selectedBase else { return }
        updateConfig(of: base) { $0.setLayout(type, ofView: view.id) }
    }

    /// Moves a view's tab before another one, or to the end.
    func moveView(_ id: String, before target: String?) {
        guard let base = selectedBase else { return }
        moveView(id, before: target, in: base)
    }

    /// Moves a view of any base, as the sidebar's list moves it.
    func moveView(_ id: String, before target: String?, in base: SidebarNode) {
        guard id != target else { return }
        updateConfig(of: base) { config in
            guard let from = config.views.firstIndex(where: { $0.id == id }) else { return }
            let view = config.views.remove(at: from)
            let to = target.flatMap { target in config.views.firstIndex { $0.id == target } } ?? config.views.count
            config.views.insert(view, at: to)
        }
    }

    func duplicateView(_ view: ViewConfig) {
        guard let base = selectedBase else { return }
        var copy: ViewConfig?
        updateConfig(of: base) { copy = $0.insertCopy(of: view) }
        if let copy { selectView(copy.id) }
    }

    /// Deletes a view once the user confirms it, with Undo. A base keeps at
    /// least one view.
    func deleteView(_ view: ViewConfig) {
        guard let views = selectedBase?.config?.views, views.count > 1 else { return }
        confirm(
            String(localized: "Delete the view “\(view.name)”?"), message: String(localized: "Its notes stay in the base. You can undo this right after."),
            action: String(localized: "Delete View")
        ) { [weak self] in self?.deleteViewNow(view) }
    }

    func deleteViewNow(_ view: ViewConfig) {
        guard let base = selectedBase, let views = base.config?.views, views.count > 1,
              let index = views.firstIndex(where: { $0.id == view.id })
        else { return }
        updateConfig(of: base) { $0.views.removeAll { $0.id == view.id } }
        offerUndo(String(localized: "Deleted the view “\(view.name)”"), action: String(localized: "Delete View")) { model in
            guard let base = model.base(id: base.id) else { return }
            model.updateConfig(of: base) { config in
                config.views.insert(view, at: min(index, config.views.count))
            }
        }
    }
}

/// A view of a base, for the sorts tried on it.
struct UnsavedSortKey: Hashable {
    let baseID: String
    let viewID: String
}
