import SwiftUI
import VaultKit

// A right click on a view in the toolbar: renaming, duplicating, moving
// and deleting it. Everything else about a view is set in the Options
// panel.

extension AppModel {
    /// What can be done with a view of the open base, from a right click
    /// on the view. `views` is every view of the base, in order.
    func viewMenu(for view: ViewConfig, views: [ViewConfig]) -> [MenuEntry] {
        guard let base = selectedBase, base.isOpen else { return [] }
        let viewID = view.id
        let baseID = base.id
        let index = views.firstIndex { $0.id == viewID } ?? 0
        return [
            .action(String(localized: "Rename View…"), "pencil") { [weak self] in
                self?.selectView(viewID)
                self?.activeWindow?.renamingViewID = viewID
            },
            .action(String(localized: "Duplicate View"), "plus.square.on.square") { [weak self] in self?.duplicateView(view) },
            .divider,
            .action(String(localized: "Move Left"), "arrow.left", isEnabled: index > 0) { [weak self] in
                self?.moveView(viewID, before: views[index - 1].id)
            },
            .action(String(localized: "Move Right"), "arrow.right", isEnabled: index < views.count - 1) { [weak self] in
                self?.moveView(viewID, before: index + 2 < views.count ? views[index + 2].id : nil)
            },
            .divider,
            .action(String(localized: "View Options…"), "slider.horizontal.3") { [weak self] in
                guard let self, let base = self.base(id: baseID) else { return }
                self.selectView(viewID)
                self.showOptions(.view, of: base)
            },
            .divider,
            .action(String(localized: "Delete View"), "trash", isEnabled: views.count > 1, isDestructive: true) { [weak self] in
                self?.deleteView(view)
            },
        ]
    }
}

/// Changes one view of one base as the view is when the change runs, so
/// a panel left open never saves the copy it was drawn from.
struct ViewChanger {
    weak var model: AppModel?
    let baseID: String
    let viewID: String

    @MainActor
    func apply(_ change: (inout ViewConfig) -> Void) {
        guard let model, let base = model.base(id: baseID),
              let saved = base.config?.views.first(where: { $0.id == viewID })
        else { return }
        var view = model.shownView(saved, in: baseID)
        let before = view
        change(&view)
        if view != before { model.updateView(view, in: base) }
    }
}
