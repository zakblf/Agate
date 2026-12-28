import AppKit
import VaultKit

/// The open base's views, Recent's kinds of notes or Home's collections in
/// the toolbar: all of them on their bar (`ViewsToolbarView`) while they fit
/// beside the tabs (or always, scrolling within a capped width, under
/// Scroll), a pull-down button of the system's with the open one's
/// icon and name otherwise, or when the options ask for one. Two items of the
/// toolbar, one of them hidden.
@MainActor
final class ViewsItems: NSObject {
    let bar: ViewsToolbarView
    let barItem: NSToolbarItem
    let popUpItem: NSToolbarItem
    /// Whether the page has views to show.
    var isShown = false { didSet { if isShown != oldValue { place() } } }
    private let popUp = NSPopUpButton(frame: .zero, pullsDown: true)
    /// What the bar leaves to the toolbar's other buttons, and to each of the
    /// first tabs for its name.
    private static let otherItems: CGFloat = 450
    private static let tabRoom: CGFloat = 120
    /// The narrowest and widest the bar gets when its views scroll sideways.
    private static let minScrollWidth: CGFloat = 200
    private static let maxScrollWidth: CGFloat = 480

    private let windowModel: WindowModel
    private var content = ViewsToolbarView.Content()
    private var resizeObserver: NSObjectProtocol?

    init(window: WindowModel, bar barID: NSToolbarItem.Identifier, popUp popUpID: NSToolbarItem.Identifier) {
        windowModel = window
        bar = ViewsToolbarView(window: window)
        barItem = NSToolbarItem(itemIdentifier: barID)
        popUpItem = NSToolbarItem(itemIdentifier: popUpID)
        super.init()
        popUp.controlSize = .large
        // The checks are the menu's own.
        (popUp.cell as? NSPopUpButtonCell)?.altersStateOfSelectedItem = false
        for (item, view) in [(barItem, bar as NSView), (popUpItem, popUp)] {
            item.label = String(localized: "Views")
            item.view = view
            item.visibilityPriority = .high
        }
        bar.changed = { [weak self] in self?.show($0) }
        show(bar.content)
    }

    func update() {
        bar.update()
        place()
    }

    func uninstall() {
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        resizeObserver = nil
    }

    private func show(_ state: ViewsToolbarView.Content) {
        if state != content {
            content = state
            popUp.setAccessibilityLabel(state.isHome ? String(localized: "Collections") : String(localized: "Views"))
            var entries = state.views.map { view in
                var entry = MenuEntry.action(view.name, isOn: view.id == state.open) { [weak self] in self?.bar.pick(view.id) }
                entry.icon = view.icon.map { MenuEntry.Icon($0) }
                return entry
            }
            // A right click on a collection does it in the bar.
            if case .collection(let name) = windowModel.app.homeFilters.first(where: { $0.id == state.open }), state.isHome {
                entries.append(.divider)
                entries += windowModel.app.collectionMenu(for: name).filter {
                    if case .divider = $0.kind { false } else { true }
                }
            }
            if state.isBase { entries += [.divider, .submenu(String(localized: "New View"), "plus", bar.newViews)] }
            // The button shows its menu's first item, which the menu leaves
            // out: the open view.
            let menu = MenuBuilder.menu(entries)
            let open = state.views.first { $0.id == state.open }
            let shown = NSMenuItem(title: open?.name ?? "", action: nil, keyEquivalent: "")
            shown.image = open?.icon.flatMap(BarIcon.image)
            menu.insertItem(shown, at: 0)
            popUp.menu = menu
            popUp.sizeToFit()
        }
        place()
    }

    /// The one that fits, alone in the toolbar.
    private func place() {
        let width = windowModel.window?.frame.width ?? 1200
        let room = width - Self.otherItems - CGFloat(min(content.tabs, 4)) * Self.tabRoom
        let isMenu = !content.scrolls && (content.isMenu || bar.fullWidth > room)
        let limit = content.scrolls ? max(Self.minScrollWidth, min(room, Self.maxScrollWidth)) : nil
        bar.setWidthLimit(limit)
        if barItem.isHidden != (!isShown || isMenu) { barItem.isHidden = !isShown || isMenu }
        if popUpItem.isHidden != (!isShown || !isMenu) { popUpItem.isHidden = !isShown || !isMenu }
        if resizeObserver == nil, let window = windowModel.window {
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            }
        }
    }
}
