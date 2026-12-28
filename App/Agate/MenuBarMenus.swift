import AppKit
import SwiftUI
import VaultKit

/// The menu bar's Base and Note menus, made by AppKit as they open. As
/// SwiftUI menus, their items were made again on each click that opened a
/// base or a note, while the menu bar was out of sight: a third of the
/// time a note took to open.
@MainActor
final class MenuBarMenus: NSObject, NSMenuDelegate {
    /// The vault of the window in front.
    private var model: AppModel? { Vaults.shared.front }
    private let baseItem = NSMenuItem(title: String(localized: "Base"), action: nil, keyEquivalent: "")
    private let noteItem = NSMenuItem(title: String(localized: "Note"), action: nil, keyEquivalent: "")

    override init() {
        super.init()
        for item in [baseItem, noteItem] {
            let menu = NSMenu(title: item.title)
            menu.autoenablesItems = false
            menu.delegate = self
            item.submenu = menu
        }
        install()
        // SwiftUI may make the menu bar again, without the menus it does
        // not know.
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidUpdate), name: NSApplication.didUpdateNotification, object: nil)
    }

    @objc private func applicationDidUpdate(_ notification: Notification) {
        install()
    }

    /// Puts the menus after the View menu, where they were as SwiftUI's,
    /// unless they are there: just before the Window menu, found as the
    /// app's windows menu, since its title and View's are in the Mac's
    /// language.
    private func install() {
        guard let mainMenu = NSApp.mainMenu else { return }
        // In place, as nearly always: this runs at every event.
        let items = mainMenu.items
        if let window = items.firstIndex(where: { $0.submenu != nil && $0.submenu === NSApp.windowsMenu }), window >= 2,
           items[window - 2] === baseItem, items[window - 1] === noteItem { return }
        let others = items.filter { $0 !== baseItem && $0 !== noteItem }
        let index = others.firstIndex { $0.submenu != nil && $0.submenu === NSApp.windowsMenu } ?? others.count
        guard mainMenu.index(of: baseItem) != index || mainMenu.index(of: noteItem) != index + 1 else { return }
        for item in [baseItem, noteItem] {
            item.menu?.removeItem(item)
        }
        mainMenu.insertItem(baseItem, at: index)
        mainMenu.insertItem(noteItem, at: index + 1)
    }

    /// What the menu lists, for the window in front as it is now.
    private func entries(of menu: NSMenu) -> [MenuEntry] {
        guard let model else { return [] }
        if menu === baseItem.submenu {
            guard let base = model.selectedBase else {
                return [.action(String(localized: "No Base Open"), isEnabled: false) {}]
            }
            return model.baseMenu(for: base, isMenuBar: true)
        }
        guard let item = model.selectedItem else {
            return [.action(String(localized: "No Note Open"), isEnabled: false) {}]
        }
        return model.noteMenu(for: item)
    }

    private func fill(_ menu: NSMenu, with entries: [MenuEntry]) {
        let made = MenuBuilder.menu(entries)
        let items = made.items
        made.removeAllItems()
        menu.items = items
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        fill(menu, with: entries(of: menu))
    }

    /// Answers a menu's shortcuts without making its items, unless one is
    /// pressed.
    func menuHasKeyEquivalent(
        _ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool {
        // Asked at every ⌘ pressed, and only Base › Fields… has one: the
        // Note menu looks on disk for the note's copies.
        let key = event.charactersIgnoringModifiers?.lowercased()
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        guard menu === baseItem.submenu, key == ",", modifiers == [.command, .option] else { return false }
        let entries = entries(of: menu)
        guard let index = entries.firstIndex(where: { entry in
            guard entry.isEnabled, let shortcut = entry.shortcut else { return false }
            return String(shortcut.key.character) == key && MenuBuilder.modifiers(shortcut.modifiers) == modifiers
        }) else { return false }
        // One item an entry, so the item pressed is at the entry's place.
        fill(menu, with: entries)
        let item = menu.items[index]
        target.pointee = item.target
        action.pointee = item.action
        return true
    }
}
