import SwiftUI
import VaultKit

// The menus of a base's views: a new one, and a tab held. The options
// themselves are a sheet (`OptionsSheet`).

/// A new view, of one of the layouts.
struct NewViewButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        ForEach(ViewType.layouts, id: \.self) { type in
            Button(type.defaultName, systemImage: type.symbol) {
                Task { await model.addView(type, to: node) }
            }
        }
    }
}

/// A view's menu, under its tab held: its page of Options, and what is done
/// at once.
struct ViewButtons: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        Button("View Options", systemImage: "slider.horizontal.3") { model.options.open(node.id, at: .view(view.id)) }
        Button("Rename View…", systemImage: "pencil") { model.basePrompt = .renameView(view.id, base: node.id) }
        Button("Duplicate View", systemImage: "plus.square.on.square") {
            Task { await model.duplicateView(view.id, of: node) }
        }
        // A base keeps at least one view.
        if (model.config(of: node)?.views.count ?? 1) > 1 {
            Divider()
            Button("Delete View…", systemImage: "trash", role: .destructive) {
                model.basePrompt = .deleteView(view.id, base: node.id)
            }
        }
    }
}
