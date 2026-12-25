import SwiftUI
import VaultKit

/// The base's views: holding one moves it, a tap opens it.
struct ViewsPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode

    var body: some View {
        let current = model.currentView(of: node).id
        PanelReorderList(items: model.config(of: node)?.views ?? [.defaultList]) { ids in
            Task { await model.orderViews(ids, of: node) }
        } line: { view in
            Button {
                model.selectView(view.id, in: node)
                model.options.close()
            } label: {
                PanelLine(title: view.name) {
                    IconGlyph(icon: view.iconChoice)
                } trailing: {
                    PanelValue(value: view.type.defaultName, opensPage: false)
                }
            }
            .buttonStyle(PanelButtonStyle())
            .accessibilityAddTraits(view.id == current ? .isSelected : [])
        }
        PanelDivider()
        PanelHint(text: String(localized: "Hold a view to move it."))
    }
}

/// The view's icon: an emoji or a symbol, saved at each pick. The
/// layout's own symbol, or Use Layout Icon, lets it follow the layout
/// again.
struct ViewIconPage: View {
    @Environment(MobileModel.self) private var model
    let node: SidebarNode
    let view: ViewConfig

    var body: some View {
        VStack(spacing: 0) {
            IconPicker(current: view.iconChoice.text) { icon in
                Task { await model.updateView(view.id, of: node) { $0.icon = icon == $0.type.symbol ? nil : icon } }
            }
            if view.icon != nil {
                PanelActionLine(symbol: "arrow.counterclockwise", title: String(localized: "Use Layout Icon")) {
                    Task { await model.updateView(view.id, of: node) { $0.icon = nil } }
                }
                .padding(.bottom, PanelLook.inset)
            }
        }
    }
}
