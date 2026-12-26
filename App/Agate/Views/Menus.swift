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
            .action(String(localized: "Rename…"), "pencil") { [weak self] in self?.sheet = .name(.renameCategory(name)) },
            .divider,
            .action(String(localized: "Delete Collection"), "minus.circle", isDestructive: true) { [weak self] in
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
        Button("New Collection…", systemImage: "rectangle.stack.badge.plus") { model.sheet = .name(.newCategory) }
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

/// The menu bar's Vault menu: the open vault, without what the File menu
/// already has, then the vaults. The toolbar's vault button has its own
/// menu, `AppModel.vaultMenu`.
struct VaultMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let store = model.store {
            if model.isEncryptionSetUp {
                Button("Lock Everything Now", systemImage: "lock.square.stack") { model.lockNow() }
                    .keyboardShortcut("l", modifiers: [.command, .control])
                    .disabled(model.keyring.isEmpty)
                Button("Unlock Everything", systemImage: "lock.open") { model.unlockAll() }
                    .keyboardShortcut("u", modifiers: [.command, .control])
                    .disabled(!model.hasClosedLocks)
            } else {
                Button("Turn On Encryption…", systemImage: "lock.shield") { model.sheet = .encryptionSetUp }
            }
            Divider()
            Button("Show Vault in Finder", systemImage: "folder") { model.revealInFinder(store.root) }
        }
        if !model.spaces.isEmpty {
            Divider()
            SpaceCommands()
        }
    }
}

/// Small pictures for menus, which otherwise draw symbols in one color.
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

    private struct SymbolKey: Hashable {
        let name: String
        let color: Color
        let size: CGFloat
    }

    private static var symbols: [SymbolKey: NSImage] = [:]

    /// A base's emoji, or its symbol in gray.
    static func base(_ base: SidebarNode, size: CGFloat = 14) -> NSImage {
        switch base.config?.iconChoice ?? .baseDefault {
        case .emoji(let text): emoji(text, size: size)
        case .symbol(let name): symbol(name, color: Theme.secondaryText, size: size)
        }
    }

    /// An emoji as a picture, which a menu draws as is.
    static func emoji(_ emoji: String, size: CGFloat = 14) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let text = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: size * 0.8)])
            let textSize = text.size()
            text.draw(at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
            return true
        }
        image.isTemplate = false
        return image
    }

    /// A symbol in a color, which a menu draws as is.
    static func symbol(_ name: String, color: Color, size: CGFloat = 14) -> NSImage {
        let key = SymbolKey(name: name, color: color, size: size)
        if let image = symbols[key] { return image }
        let configuration = NSImage.SymbolConfiguration(pointSize: size * 0.8, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(color)]))
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let symbol else { return false }
            let symbolSize = symbol.size
            symbol.draw(in: NSRect(
                x: rect.midX - symbolSize.width / 2, y: rect.midY - symbolSize.height / 2,
                width: symbolSize.width, height: symbolSize.height))
            return true
        }
        image.isTemplate = false
        if symbols.count > 64 { symbols = [:] }
        symbols[key] = image
        return image
    }
}
