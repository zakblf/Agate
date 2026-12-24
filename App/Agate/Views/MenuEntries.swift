import AppKit
import SwiftUI
import VaultKit

/// A menu written once and shown by SwiftUI (`MenuEntriesView`) or by
/// AppKit (`MenuBuilder`), so a right click in the table or the list shows
/// the same menu as the "…" button and the menu bar.
struct MenuEntry {
    enum Icon {
        case symbol(String)
        case image(NSImage)

        /// An icon picked for a view or a vault, a symbol in the menu's color.
        @MainActor init(_ icon: IconChoice) {
            self = switch icon {
            case .emoji(let emoji): .image(MenuIcon.emoji(emoji))
            case .symbol(let name): .symbol(name)
            }
        }
    }

    enum Kind {
        case action(@MainActor () -> Void)
        case submenu([MenuEntry])
        case divider
        /// The name of the items under it, as "Base" in a menu that
        /// also lists the view's.
        case header
    }

    var title = ""
    var icon: Icon?
    var kind: Kind
    /// A choice shows a checkmark when on; nil for a plain command.
    var isOn: Bool?
    var isEnabled = true
    var isDestructive = false
    /// The menu bar's copy shows it and answers it.
    var shortcut: KeyboardShortcut?
    /// Shown in place of the entry before it while ⌥ is held, in an
    /// AppKit menu; SwiftUI's menus leave it out.
    var isAlternate = false

    static var divider: MenuEntry { MenuEntry(kind: .divider) }

    static func header(_ title: String) -> MenuEntry { MenuEntry(title: title, kind: .header) }

    static func action(
        _ title: String, _ systemImage: String? = nil, isOn: Bool? = nil, isEnabled: Bool = true,
        isDestructive: Bool = false, shortcut: KeyboardShortcut? = nil, _ action: @escaping @MainActor () -> Void
    ) -> MenuEntry {
        MenuEntry(
            title: title, icon: systemImage.map(Icon.symbol), kind: .action(action), isOn: isOn,
            isEnabled: isEnabled, isDestructive: isDestructive, shortcut: shortcut)
    }

    static func submenu(_ title: String, _ systemImage: String?, isEnabled: Bool = true, _ entries: [MenuEntry]) -> MenuEntry {
        MenuEntry(title: title, icon: systemImage.map(Icon.symbol), kind: .submenu(entries), isEnabled: isEnabled)
    }
}

/// Menu entries as SwiftUI menu items.
struct MenuEntriesView: View {
    let entries: [MenuEntry]

    var body: some View {
        ForEach(entries.indices.filter { !entries[$0].isAlternate }, id: \.self) { index in
            MenuEntryView(entry: entries[index])
        }
    }
}

private struct MenuEntryView: View {
    let entry: MenuEntry

    var body: some View {
        switch entry.kind {
        case .divider:
            Divider()
        case .header:
            Text(entry.title)
        case .action(let action):
            if let isOn = entry.isOn {
                Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) { label }
                    .keyboardShortcut(entry.shortcut)
                    .disabled(!entry.isEnabled)
            } else {
                Button(role: entry.isDestructive ? .destructive : nil, action: { action() }) { label }
                    .keyboardShortcut(entry.shortcut)
                    .disabled(!entry.isEnabled)
            }
        case .submenu(let entries):
            Menu {
                MenuEntriesView(entries: entries)
            } label: {
                label
            }
            .disabled(!entry.isEnabled)
        }
    }

    @ViewBuilder
    private var label: some View {
        switch entry.icon {
        case .symbol(let name): Label(entry.title, systemImage: name)
        case .image(let image): Label { Text(entry.title) } icon: { Image(nsImage: image) }
        case nil: Text(entry.title)
        }
    }
}

/// Menu entries as an AppKit menu.
@MainActor
enum MenuBuilder {
    static func menu(_ entries: [MenuEntry]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            menu.addItem(item(entry))
        }
        return menu
    }

    private static func item(_ entry: MenuEntry) -> NSMenuItem {
        let item: NSMenuItem
        switch entry.kind {
        case .divider:
            return .separator()
        case .header:
            return .sectionHeader(title: entry.title)
        case .action(let action):
            let target = MenuAction(action)
            item = NSMenuItem(title: entry.title, action: #selector(MenuAction.run(_:)), keyEquivalent: "")
            item.target = target
            // The item holds its target, which a menu item does not keep.
            item.representedObject = target
        case .submenu(let entries):
            item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
            item.submenu = menu(entries)
        }
        item.isEnabled = entry.isEnabled
        if let isOn = entry.isOn { item.state = isOn ? .on : .off }
        if let shortcut = entry.shortcut {
            item.keyEquivalent = String(shortcut.key.character)
            item.keyEquivalentModifierMask = modifiers(shortcut.modifiers)
        }
        if entry.isAlternate {
            item.isAlternate = true
            // The entry it stands for has no shortcut: ⌥ alone tells
            // them apart.
            if entry.shortcut == nil { item.keyEquivalentModifierMask = .option }
        }
        switch entry.icon {
        case .symbol(let name): item.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .image(let image): item.image = image
        case nil: break
        }
        return item
    }

    static func modifiers(_ modifiers: EventModifiers) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }
}

@MainActor
private final class MenuAction: NSObject {
    let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    @objc func run(_ sender: Any?) {
        action()
    }
}

// MARK: Menus of the app

extension AppModel {
    /// What can be done with a base: from a right click on it and the
    /// menu bar, whose copy also carries the shortcuts. The items find
    /// their base again when chosen. Icon & Color shows its picker at
    /// `iconAnchor`, where the menu was opened; `.toolbar` shows it in
    /// the Options panel, as Fields and the template are.
    func baseMenu(for base: SidebarNode, isMenuBar: Bool = false, iconAnchor: IconPicking.Anchor = .toolbar) -> [MenuEntry] {
        let baseID = base.id
        // Runs a chosen item on its base, as the base is then.
        func act(_ action: @escaping @MainActor (AppModel, SidebarNode) -> Void) -> @MainActor () -> Void {
            { [weak self] in
                guard let self, let base = self.base(id: baseID) else { return }
                action(self, base)
            }
        }
        let isFavorite = self.isFavorite(base)
        var entries: [MenuEntry] = []
        if base.isOpen {
            entries.append(.action(
                isFavorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"), isFavorite ? "star.slash" : "star",
                act { $0.toggleFavorite($1) }))
            entries.append(.divider)
            entries.append(.action(String(localized: "Rename Base…"), "pencil", act { $0.sheet = .name(.renameFolder($1)) }))
            entries.append(.action(String(localized: "Icon & Color…"), "face.smiling", act { model, base in
                if iconAnchor == .toolbar {
                    model.showOptions(.icon, of: base)
                } else {
                    model.activeWindow?.iconPicking = IconPicking(baseID: base.id, anchor: iconAnchor)
                }
            }))
            entries.append(categoryMenu(for: base))
            entries.append(.divider)
            entries.append(.action(
                String(localized: "Fields…"), "list.bullet.rectangle",
                shortcut: isMenuBar ? KeyboardShortcut(",", modifiers: [.command, .option]) : nil,
                act { $0.showOptions(.baseFields, of: $1) }))
            entries.append(.action(String(localized: "Note Templates…"), "doc.text", act { $0.showOptions(.template, of: $1) }))
            entries.append(.divider)
            entries.append(.action(String(localized: "Open in New Tab"), "plus.square.on.square", act { $0.openBase($1.id, inNewTab: true) }))
            entries.append(.action(String(localized: "Show in Finder"), "folder", act { $0.revealInFinder($1.url) }))
            entries.append(.divider)
            if base.kind == .lockedBase {
                entries.append(.action(String(localized: "Lock Now"), "lock", act { $0.relock($1) }))
                entries.append(.action(String(localized: "Remove Lock"), "lock.open", act { $0.removeLock($1) }))
            } else {
                entries.append(.action(String(localized: "Lock Base"), "lock", act { $0.lock($1) }))
            }
        } else {
            entries.append(.action(String(localized: "Unlock"), "lock.open", act { $0.unlock($1) }))
        }
        entries.append(.divider)
        entries.append(.action(String(localized: "Move to Trash"), "trash", isDestructive: true, act { $0.trash($1) }))
        return entries
    }

    /// What can be done with a note, a PDF or an image. Items are grouped
    /// as in macOS: open, then change, then where it is, then Move to
    /// Trash last.
    func noteMenu(for item: BaseItem, inNoteWindow: Bool = false) -> [MenuEntry] {
        var entries: [MenuEntry] = []
        if item.isLegacyLocked {
            entries.append(.action(String(localized: "Remove Lock"), "lock.open") { [weak self] in self?.removeLock(item) })
        } else {
            if !inNoteWindow {
                if base(of: item) != nil {
                    entries.append(.action(String(localized: "Open in New Tab"), "plus.square.on.square") { [weak self] in self?.open(item, inNewTab: true) })
                }
                entries.append(.action(String(localized: "Open in New Window"), "macwindow.badge.plus") { [weak self] in self?.openInNewWindow(item) })
            }
            if item.kind != .note, !item.isLocked {
                entries.append(.action(String(localized: "Open with Default App"), "arrow.up.forward.app") { _ = NSWorkspace.shared.open(item.url) })
            }
            entries.append(.divider)
            entries.append(.action(String(localized: "Rename…"), "pencil") { [weak self] in self?.sheet = .name(.renameNote(item)) })
            let targets = moveTargets(for: item).map { base in
                MenuEntry(title: base.name, icon: .image(MenuIcon.base(base)), kind: .action { [weak self] in self?.move(item, to: base) })
            }
            entries.append(.submenu(String(localized: "Move To"), "arrow.right.square", isEnabled: !targets.isEmpty, targets))
            if item.kind == .note, !item.isLocked, base(of: item) != nil {
                entries.append(.action(String(localized: "Use as Template"), "doc.badge.gearshape") { [weak self] in self?.useAsTemplate(item) })
            }
            if item.kind == .note, !item.isInLockedBase, !item.isClosed {
                entries.append(.divider)
                entries.append(.action(String(localized: "Version History…"), "clock.arrow.circlepath") { [weak self] in
                    self?.sheet = .versionHistory(item.url)
                })
                if let note = conflictedNote(item.url) {
                    entries.append(.action(String(localized: "Resolve Conflict…"), "arrow.triangle.merge") { [weak self] in
                        self?.sheet = .conflict(note)
                    })
                }
                entries.append(exportMenu(for: item))
            }
            entries.append(.divider)
            entries.append(.action(String(localized: "Show in Finder"), "folder") { [weak self] in self?.revealInFinder(item.url) })
            if item.isInLockedBase {
                entries.append(.action(String(localized: "Lock Base Now"), "lock") { [weak self] in self?.relock(item) })
            } else if item.isLocked {
                if item.isUnlocked {
                    entries.append(.action(String(localized: "Lock Now"), "lock") { [weak self] in self?.relock(item) })
                } else {
                    entries.append(.action(String(localized: "Unlock"), "lock.open") { [weak self] in self?.unlock(item) })
                }
                entries.append(.action(String(localized: "Remove Lock"), "lock.open") { [weak self] in self?.removeLock(item) })
            } else {
                entries.append(.action(item.kind == .note ? String(localized: "Lock Note") : String(localized: "Lock File"), "lock") { [weak self] in self?.lock(item) })
            }
        }
        entries.append(.divider)
        entries.append(.action(String(localized: "Move to Trash"), "trash", isDestructive: true) { [weak self] in self?.trash(item) })
        return entries
    }

    /// The categories a base can go to, the one it is in checked. Only
    /// `vault.json` changes: the base's folder stays where it is.
    func categoryMenu(for base: SidebarNode) -> MenuEntry {
        let baseID = base.id
        let current = category(of: base)
        func put(_ category: String?) -> @MainActor () -> Void {
            { [weak self] in
                guard let self, let base = self.base(id: baseID) else { return }
                self.move(base, to: category, before: nil)
            }
        }
        var entries: [MenuEntry] = [.action(String(localized: "None"), isOn: current == nil, put(nil))]
        let names = categoryNames
        if !names.isEmpty { entries.append(.divider) }
        for name in names {
            entries.append(.action(name, isOn: current == name, put(name)))
        }
        entries.append(.divider)
        entries.append(.action(String(localized: "New Collection…"), "rectangle.stack.badge.plus") { [weak self] in
            self?.sheet = .name(.newCategory)
        })
        return .submenu(String(localized: "Collection"), "rectangle.stack", entries)
    }

    /// The named colors, for a base or a choice value; "Automatic" picks
    /// the color from the value's text.
    func colorMenu(selected: String?, allowsAutomatic: Bool = false, pick: @escaping @MainActor (BaseColor?) -> Void) -> MenuEntry {
        var entries: [MenuEntry] = []
        if allowsAutomatic {
            entries.append(.action(String(localized: "Automatic"), isOn: selected == nil) { pick(nil) })
            entries.append(.divider)
        }
        for color in BaseColor.allCases {
            entries.append(MenuEntry(
                title: color.label, icon: .image(MenuIcon.dot(color.color)), kind: .action { pick(color) },
                isOn: selected == color.rawValue))
        }
        return .submenu(String(localized: "Color"), "paintpalette", entries)
    }
}
