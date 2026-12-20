import AppKit
import SwiftUI

/// The keys of a menu panel, as macOS's menus take them: ↓ and ↑ light
/// the next line and the one before, Return does what the lit line does,
/// → opens the lit line's page, ← goes back a page. The pointer lights a
/// line too, so one line at most is lit, whichever moved last. A line
/// says it is one with `menuItem(_:)`; the panel hands the keys over.
@MainActor
@Observable
final class MenuKeys {
    /// The lit line.
    private(set) var lit: ObjectIdentifier?
    /// The lines on screen, in no order: sorted by place when a key moves.
    @ObservationIgnored private var items: [MenuItemBox] = []
    /// Goes back a page, when there is one to go back to; set by the
    /// content that has pages.
    @ObservationIgnored var back: (() -> Bool)?

    func add(_ item: MenuItemBox) {
        if !items.contains(where: { $0 === item }) { items.append(item) }
    }

    func remove(_ item: MenuItemBox) {
        items.removeAll { $0 === item }
        if lit == ObjectIdentifier(item) { lit = nil }
    }

    func hover(_ item: MenuItemBox, _ inside: Bool) {
        let id = ObjectIdentifier(item)
        if inside {
            lit = id
        } else if lit == id {
            lit = nil
        }
    }

    /// Takes a key the panel got, if it is one of the menu's; whether it
    /// did.
    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case 125: // ↓
            move(1)
        case 126: // ↑
            move(-1)
        case 36, 76: // Return, Enter
            guard let item = litItem, item.isEnabled else { return false }
            item.action()
        case 124: // →
            guard let item = litItem, item.isEnabled else { return false }
            if let open = item.open {
                open()
            } else if item.opensPage {
                item.action()
            } else {
                return false
            }
        case 123: // ←
            return back?() ?? false
        default:
            return false
        }
        return true
    }

    private var litItem: MenuItemBox? {
        items.first { ObjectIdentifier($0) == lit }
    }

    /// Lights the next line that can be used, or the one before; from
    /// none lit, the first or the last.
    private func move(_ step: Int) {
        let shown = items
            .filter { $0.isEnabled && !$0.frame.isEmpty }
            .sorted { a, b in
                abs(a.frame.minY - b.frame.minY) > 1 ? a.frame.minY < b.frame.minY : a.frame.minX < b.frame.minX
            }
        guard !shown.isEmpty else { return }
        let index = shown.firstIndex { ObjectIdentifier($0) == lit }
        let next: Int
        if let index {
            next = min(max(index + step, 0), shown.count - 1)
        } else {
            next = step > 0 ? 0 : shown.count - 1
        }
        lit = ObjectIdentifier(shown[next])
    }
}

/// A line of a menu panel as the keys see it: where it is, whether it
/// can be used, what it does. Kept by the line, its action renewed each
/// time the line is drawn.
@MainActor
final class MenuItemBox {
    var action: () -> Void = {}
    var opensPage = false
    /// What → does, when not the action: a view's options, beside
    /// opening the view.
    var open: (() -> Void)?
    var isEnabled = true
    var frame = CGRect.zero
}

extension EnvironmentValues {
    /// Whether the line is lit, by the pointer or the keys; nil out of a
    /// line said to be one with `menuItem(_:)`.
    @Entry var menuItemLit: Bool?
}

extension View {
    /// A line of a menu: lit under the pointer, or by ↑ and ↓ in a menu
    /// panel, `action` done by Return, and by → when it opens a page.
    /// `open`, if any, is what → does instead. What draws the line reads
    /// `menuItemLit` to show it lit.
    func menuItem(opensPage: Bool = false, open: (() -> Void)? = nil, _ action: @escaping () -> Void) -> some View {
        modifier(MenuItemModifier(opensPage: opensPage, open: open, action: action))
    }
}

private struct MenuItemModifier: ViewModifier {
    let opensPage: Bool
    let open: (() -> Void)?
    let action: () -> Void
    @Environment(MenuKeys.self) private var keys: MenuKeys?
    @Environment(\.isEnabled) private var isEnabled
    @State private var box = MenuItemBox()
    /// Under the pointer, out of a menu panel.
    @State private var isHovered = false

    func body(content: Content) -> some View {
        box.action = action
        box.opensPage = opensPage
        box.open = open
        box.isEnabled = isEnabled
        let isLit = keys.map { $0.lit == ObjectIdentifier(box) } ?? isHovered
        return content
            .environment(\.menuItemLit, isEnabled && isLit)
            .onHover { inside in
                if let keys { keys.hover(box, inside) } else { isHovered = inside }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
            .onAppear { keys?.add(box) }
            .onDisappear { keys?.remove(box) }
    }
}
