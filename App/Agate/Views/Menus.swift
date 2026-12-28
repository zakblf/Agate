import AppKit
import SwiftUI
import VaultKit

// Each thing in Agate has one menu, the same wherever it is reached: a right
// click, its "…" button and the menu bar. Items are grouped as in macOS:
// open, then change, then where it is, then Move to Trash last.

/// What can be done with a base, from a right click on it where
/// `anchor` says, which is where its icon picker then shows.
struct BaseMenu: View {
    @Environment(AppModel.self) private var model
    let base: SidebarNode
    let anchor: IconPicking.Anchor

    var body: some View {
        MenuEntriesView(entries: model.baseMenu(for: base, iconAnchor: anchor))
    }
}

/// What can be done with a category. Deleting it keeps its bases.
struct CategoryMenu: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        MenuEntriesView(entries: model.collectionMenu(for: name))
    }
}

extension AppModel {
    /// What can be done with a collection, in the sidebar and in the
    /// toolbar on Home.
    func collectionMenu(for name: String) -> [MenuEntry] {
        [
            .action(String(localized: "New Base in Collection…"), "square.stack") { [weak self] in
                self?.sheet = .name(.newBase(in: name))
            },
            .divider,
            .action(String(localized: "Rename Collection…"), "pencil") { [weak self] in self?.sheet = .name(.renameCategory(name)) },
            .divider,
            .action(String(localized: "Delete Collection"), "trash", isDestructive: true) { [weak self] in
                self?.deleteCategory(name)
            },
        ]
    }
}

/// New Base and New Category, from a right click in the sidebar.
struct NewInSidebarMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("New Base…", systemImage: "square.stack") { model.sheet = .name(.newBase(in: nil)) }
        Button("New Collection…", systemImage: "rectangle.stack.badge.plus") { model.sheet = .name(.newCategory()) }
    }
}

/// What can be done with a note, a PDF or an image; the same entries
/// make the AppKit table's and list's menus.
struct NoteMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isNoteWindow) private var isNoteWindow
    let item: BaseItem

    var body: some View {
        MenuEntriesView(entries: model.noteMenu(for: item, inNoteWindow: isNoteWindow))
    }
}

/// The menu bar's Vault menu, the one place where a vault is picked, with
/// ⌃1 to ⌃9 and ⌘K: no button of the window's says which one is open.
struct VaultMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        MenuEntriesView(entries: model.vaultMenu())
    }
}

extension AppModel {
    /// The vaults with their icons, the open one checked; making or opening
    /// another; then what is done with the open one.
    fileprivate func vaultMenu() -> [MenuEntry] {
        var entries: [MenuEntry] = spaces.enumerated().map { index, space in
            var entry = MenuEntry.action(
                space.name, isOn: space.id == currentSpaceID,
                shortcut: index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control) : nil
            ) { [weak self] in
                self?.openSpace(space)
            }
            entry.icon = MenuEntry.Icon(space.iconChoice)
            return entry
        }
        let others = spaces.filter { $0.id != currentSpaceID }
        if !others.isEmpty {
            entries.append(.submenu(String(localized: "Open in New Window"), "macwindow.badge.plus", others.map { space in
                var entry = MenuEntry.action(space.name) { Vaults.shared.openInNewWindow(space) }
                entry.icon = MenuEntry.Icon(space.iconChoice)
                return entry
            }))
        }
        if !entries.isEmpty { entries.append(.divider) }
        entries.append(.action(
            String(localized: "New Vault…"), "plus", shortcut: KeyboardShortcut("n", modifiers: [.command, .option])
        ) { [weak self] in
            if let self { VaultPanels.create(self) }
        })
        entries.append(.action(String(localized: "Open Vault…"), "folder", shortcut: KeyboardShortcut("o")) { [weak self] in
            if let self { VaultPanels.open(self) }
        })
        guard let store else { return entries }
        entries.append(.action(String(localized: "Show Vault in Finder"), "arrow.up.forward.square") { [weak self] in
            self?.revealInFinder(store.root)
        })
        entries.append(.divider)
        if isEncryptionSetUp {
            entries.append(.action(
                String(localized: "Lock Everything"), "lock.square.stack", isEnabled: !keyring.isEmpty,
                shortcut: KeyboardShortcut("l", modifiers: [.command, .control])
            ) { [weak self] in
                self?.lockNow()
            })
            entries.append(.action(
                String(localized: "Unlock Everything"), "lock.open", isEnabled: hasClosedLocks,
                shortcut: KeyboardShortcut("u", modifiers: [.command, .control])
            ) { [weak self] in
                self?.unlockAll()
            })
        } else {
            entries.append(.action(String(localized: "Turn On Encryption…"), "lock.shield") { [weak self] in
                self?.sheet = .encryptionSetUp
            })
        }
        return entries
    }
}

/// Small pictures for menus: a color's dot, an emoji, a base's icon.
@MainActor
enum MenuIcon {
    private struct DotKey: Hashable {
        let color: Color
        let size: CGFloat
    }

    /// One picture a color, so a menu built again finds the same images
    /// and SwiftUI leaves its items as they are.
    private static var dots: [DotKey: NSImage] = [:]

    static func dot(_ color: Color, size: CGFloat = 12) -> NSImage {
        let key = DotKey(color: color, size: size)
        if let image = dots[key] { return image }
        let fill = NSColor(color)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            fill.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        if dots.count > 64 { dots = [:] }
        dots[key] = image
        return image
    }

    private struct NameKey: Hashable {
        let name: String
        let size: CGFloat
    }

    /// The emojis and the symbols, each drawn once.
    private static var pictures: [NameKey: NSImage] = [:]

    private static func picture(_ name: String, size: CGFloat, isTemplate: Bool, draw: @escaping (NSRect) -> Bool) -> NSImage {
        let key = NameKey(name: name, size: size)
        if let image = pictures[key] { return image }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false, drawingHandler: draw)
        image.isTemplate = isTemplate
        if pictures.count > 64 { pictures = [:] }
        pictures[key] = image
        return image
    }

    /// A base's emoji, or its symbol, in the menu's color.
    static func base(_ base: SidebarNode, size: CGFloat = 14) -> NSImage {
        switch base.config?.iconChoice ?? .baseDefault {
        case .emoji(let text): emoji(text, size: size)
        case .symbol(let name): symbol(name, size: size)
        }
    }

    /// An emoji as a picture, which a menu draws as is.
    static func emoji(_ emoji: String, size: CGFloat = 14) -> NSImage {
        picture(emoji, size: size, isTemplate: false) { rect in
            let text = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: size * 0.8)])
            let textSize = text.size()
            text.draw(at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
            return true
        }
    }

    /// A symbol, which a menu draws in its own color, as the others.
    private static func symbol(_ name: String, size: CGFloat) -> NSImage {
        picture(name, size: size, isTemplate: true) { rect in
            guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size * 0.8, weight: .regular))
            else { return false }
            let symbolSize = symbol.size
            symbol.draw(in: NSRect(
                x: rect.midX - symbolSize.width / 2, y: rect.midY - symbolSize.height / 2,
                width: symbolSize.width, height: symbolSize.height))
            return true
        }
    }
}
