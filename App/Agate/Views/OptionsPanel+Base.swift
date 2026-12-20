import AppKit
import SwiftUI
import VaultKit

// MARK: Root

/// The base: its icon and name, then its views and its settings. The
/// open view's are on its page, from Views.
struct RootPage: View {
    let base: SidebarNode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            BaseHeader(base: base)
            BaseRows(base: base)
        }
    }
}

/// The base's icon, which opens Icon & Color, and its name, which a
/// click lets you type over to rename the base.
struct BaseHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode
    @State private var isNameHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                window.optionsPath.append(.icon)
            } label: {
                BaseIcon(base: base, size: 22)
                    .frame(width: 36, height: 36)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!base.isOpen)
            .help("Icon & Color")
            .accessibilityLabel("Icon & Color")
            if base.isOpen {
                InlineTextField(text: base.name, placeholder: String(localized: "Base Name"), font: Theme.title) { name in
                    guard !name.isEmpty, let base = model.base(id: base.id) else { return }
                    model.renameFolder(base, to: name)
                }
                .padding(.horizontal, 6)
                .frame(height: 30)
                .background(isNameHovered ? Theme.fill : .clear, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
                .onHover { isNameHovered = $0 }
                .help("Rename the base")
            } else {
                Text(base.name)
                    .font(Theme.title)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

/// The view's icon: an emoji or a symbol, saved at each pick. The
/// layout's own symbol, or Remove, lets the icon follow the layout again.
struct ViewIconPage: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let view: ViewConfig

    var body: some View {
        let change = ViewChanger(model: model, baseID: base.id, viewID: view.id)
        IconPicker(current: view.iconChoice.text, color: view.color.map { BaseColor(name: $0) }, choose: { icon in
            change.apply { $0.icon = icon == $0.type.symbol ? nil : icon }
        }, pickColor: { color in
            change.apply { $0.color = $0.color == color.rawValue ? nil : color.rawValue }
        }, remove: view.icon == nil && view.color == nil ? nil : {
            change.apply { view in
                view.icon = nil
                view.color = nil
            }
        })
    }
}

/// What can be done with the base. One behind a padlock can only be
/// unlocked or thrown away.
struct BaseRows: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let base: SidebarNode

    /// How many fields the base has.
    private var fieldsSummary: String {
        let count = base.config?.fields.count ?? 0
        return count == 0 ? String(localized: "None") : "\(count)"
    }

    /// The default template's name, or how many there are.
    private var templatesSummary: String? {
        let templates = base.config?.templates ?? []
        guard let first = templates.first else { return nil }
        return templates.count == 1 ? first.name : "\(templates.count)"
    }

    var body: some View {
        if base.isOpen {
            PanelGroup {
                PanelRow(title: String(localized: "Views"), symbol: "square.stack", value: window.currentView?.name, opensPage: true) {
                    window.optionsPath.append(.views)
                }
                PanelRow(title: String(localized: "Fields"), symbol: "list.bullet.rectangle", value: fieldsSummary, opensPage: true) {
                    window.optionsPath.append(.baseFields)
                }
                PanelRow(title: String(localized: "Note Templates"), symbol: "doc.text", value: templatesSummary, opensPage: true) {
                    window.optionsPath.append(.template)
                }
                PanelRow(title: String(localized: "Collection"), symbol: "rectangle.stack", value: model.category(of: base) ?? String(localized: "None"), opensPage: true) {
                    window.optionsPath.append(.category)
                }
            }
            PanelGroup {
                PanelToggle(title: String(localized: "Favorite"), symbol: "star", isOn: model.isFavorite(base)) {
                    model.toggleFavorite(base)
                }
                PanelToggle(title: String(localized: "Lock Base"), symbol: "lock", isOn: base.kind == .lockedBase) {
                    // Asks for Touch ID or the password, over the window.
                    window.optionsPath = []
                    if base.kind == .lockedBase {
                        model.removeLock(base)
                    } else {
                        model.lock(base)
                    }
                }
                PanelRow(title: String(localized: "Show in Finder"), symbol: "folder") {
                    window.optionsPath = []
                    model.revealInFinder(base.url)
                }
            }
        } else {
            PanelGroup {
                PanelRow(title: String(localized: "Unlock"), symbol: "lock.open") {
                    window.optionsPath = []
                    model.unlock(base)
                }
            }
        }
        PanelGroup {
            PanelRow(title: String(localized: "Move to Trash"), isDestructive: true) {
                window.optionsPath = []
                model.trash(base)
            }
        }
    }
}
