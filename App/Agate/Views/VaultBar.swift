import AppKit
import SwiftUI
import VaultKit

/// The vault switcher in the toolbar, as Safari's Tab Groups: the vault's
/// name and a chevron on a native toolbar button. As the item's view, it
/// gets a glass capsule of its own, apart from the sidebar's button, where
/// two plain items side by side share one. A click opens the vaults as a
/// native menu below it (`AppModel.vaultMenu`), with the Mac's checkmark,
/// highlight, shortcuts and VoiceOver.
final class VaultToolbarButton: NSButton, NSMenuDelegate {
    private let model: AppModel
    /// Whether the menu is open, for the chevron.
    private var isShown = false {
        didSet { show() }
    }
    private var name: String?

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
        bezelStyle = .toolbar
        setButtonType(.momentaryPushIn)
        imagePosition = .imageTrailing
        toolTip = String(localized: "Vaults")
        target = self
        action = #selector(showMenu)
        follow()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Follows the open vault's name.
    private func follow() {
        name = withObservationTracking {
            model.currentSpace?.name
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        show()
    }

    /// The vault's name, and the chevron up while the menu is open.
    private func show() {
        title = name ?? String(localized: "No Vault")
        image = Self.chevron(isShown ? "chevron.up" : "chevron.down")
        setAccessibilityLabel(name.map { String(localized: "Vault: \($0)") } ?? String(localized: "No Vault"))
    }

    /// The chevron, at the size of the Options panel's (`Theme.glyph`,
    /// the caption's size, semibold), a little apart from the name: the
    /// button sets no room between its title and its image, so the room is
    /// in the image.
    private static func chevron(_ symbol: String) -> NSImage? {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .semibold)) else { return nil }
        let gap: CGFloat = 2
        let size = NSSize(width: glyph.size.width + gap, height: glyph.size.height)
        let image = NSImage(size: size, flipped: false) { rect in
            glyph.draw(in: NSRect(x: gap, y: 0, width: glyph.size.width, height: rect.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The menu, made anew from the vaults as they are, below the button
    /// and at its leading edge, as a pull-down's. AppKit tracks it: a
    /// click on the button while it is open closes it.
    @objc private func showMenu() {
        let menu = MenuBuilder.menu(model.vaultMenu())
        menu.delegate = self
        menu.minimumWidth = 220
        // No column for checks: every icon starts at the menu's edge. The
        // open vault is told by being dimmed.
        menu.showsStateColumn = false
        // As far under the button as Options and the views' menu: 11,
        // as at 10 the menu sat 1 pt closer than their panel (measured on
        // screenshots side by side).
        let below = isFlipped ? bounds.maxY + 11 : bounds.minY - 11
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: below), in: self)
    }

    func menuWillOpen(_ menu: NSMenu) { isShown = true }

    func menuDidClose(_ menu: NSMenu) { isShown = false }
}

extension AppModel {
    /// The vault button's menu: the vaults with their icons, the open one dimmed, with
    /// ⌃1 to ⌃9, each with ⌥ to open it in a window of its own; then
    /// making or opening another; then, once encryption is on, the
    /// padlock. What can be done with the vault is in Settings › Vault.
    func vaultMenu() -> [MenuEntry] {
        var entries: [MenuEntry] = []
        for (index, space) in spaces.enumerated() {
            let shortcut = index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control) : nil
            // The open vault is dimmed, as it cannot be opened again, and
            // not checked: the check would push every title to the right.
            let isOpen = space.id == currentSpaceID
            var entry = MenuEntry.action(space.name, isEnabled: !isOpen, shortcut: shortcut) { [weak self] in
                // With ⌘, in a window of its own, as a tab with ⌘.
                if self?.wantsNewTab == true {
                    Vaults.shared.openInNewWindow(space)
                } else {
                    self?.openSpace(space)
                }
            }
            entry.icon = MenuEntry.Icon(space.iconChoice)
            entries.append(entry)
            var inWindow = MenuEntry.action(
                String(localized: "Open “\(space.name)” in New Window"),
                shortcut: shortcut.map { KeyboardShortcut($0.key, modifiers: [.control, .option]) }
            ) { Vaults.shared.openInNewWindow(space) }
            inWindow.icon = entry.icon
            inWindow.isAlternate = true
            entries.append(inWindow)
        }
        if !spaces.isEmpty { entries.append(.divider) }
        entries.append(.action(String(localized: "New Vault…"), "plus") { [weak self] in
            guard let self else { return }
            VaultPanels.create(self)
        })
        entries.append(.action(String(localized: "Open Vault…"), "folder") { [weak self] in
            guard let self else { return }
            VaultPanels.open(self)
        })
        if isEncryptionSetUp {
            let isUnlocked = !keyring.isEmpty
            entries.append(.divider)
            entries.append(.action(
                isUnlocked ? String(localized: "Lock Everything") : String(localized: "Unlock Everything"),
                isUnlocked ? "lock.square.stack" : "lock.open",
                isEnabled: isUnlocked || hasClosedLocks,
                shortcut: KeyboardShortcut(isUnlocked ? "l" : "u", modifiers: [.control, .command])
            ) { [weak self] in
                if isUnlocked { self?.lockNow() } else { self?.unlockAll() }
            })
        }
        return entries
    }
}

/// The vaults in the menu bar's Vault menu, with ⌃1 to ⌃9.
struct SpaceCommands: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(Array(model.spaces.enumerated()), id: \.element.id) { index, space in
            Toggle(isOn: Binding(get: { space.id == model.currentSpaceID }, set: { _ in model.openSpace(space) })) {
                Text(space.name)
            }
            .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control) : nil)
        }
        let others = model.spaces.filter { $0.id != model.currentSpaceID }
        if !others.isEmpty {
            Menu("Open in New Window") {
                ForEach(others) { space in
                    Button(space.name) { Vaults.shared.openInNewWindow(space) }
                }
            }
        }
    }
}
