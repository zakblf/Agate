import AppKit
import SwiftUI

/// The look of every menu of glass, the chat's lists as what Settings › AI
/// adds: one panel, rows of an icon and a name, the one lit in gray.
extension View {
    /// Under the pointer beside one that is chosen, a row is only
    /// `isHovered`. One that ends with a button has less room after it.
    func glassMenuRow(isLit: Bool, isHovered: Bool = false, endsWithButton: Bool = false) -> some View {
        font(Theme.chat)
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, endsWithButton ? 5 : 10)
            .frame(height: GlassMenu.rowHeight)
            .background(isLit ? Theme.fill : isHovered ? GlassMenu.hover : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
    }

    /// The name of the rows under it.
    func glassMenuTitle() -> some View {
        font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.tertiaryText)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            .frame(height: GlassMenu.titleHeight, alignment: .bottomLeading)
    }

    func glassMenuPanel(width: CGFloat = GlassMenu.width, radius: CGFloat = GlassMenu.radius) -> some View {
        padding(GlassMenu.padding)
            .frame(width: width)
            .glassEffect(.regular, in: .rect(cornerRadius: radius, style: .continuous))
    }
}

/// What a row under the pointer can do, at its end: a symbol alone.
struct RowButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

extension Array where Element: Equatable {
    /// The one the arrows go to from `current`, past the last to the first;
    /// with none, the first or the last.
    func stepped(_ step: Int, from current: Element?) -> Element? {
        guard let current, let index = firstIndex(of: current) else { return step > 0 ? first : last }
        return self[(index + step + count) % count]
    }
}

/// The search on top of a list, in a capsule of glass: it has the keys as
/// soon as it shows, and leaves the arrows, Return and Escape to the list.
struct GlassSearch: View {
    let prompt: String
    @Binding var text: String
    let move: (Int) -> Void
    let pick: () -> Void
    let close: () -> Void
    @FocusState private var isFocused: Bool

    static let height: CGFloat = 36

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Theme.tertiaryText)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(Theme.chat)
                .focused($isFocused)
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onSubmit(pick)
                .onExitCommand(perform: close)
        }
        .padding(.horizontal, 13)
        .frame(height: Self.height)
        .glassEffect(.regular, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { isFocused = true }
        .onAppear { isFocused = true }
    }
}

/// A menu of the app's own, on one panel of glass beside the button that
/// opens it, for what a system menu can't draw as well: the logos of
/// Settings › AI. As a system menu, it has one row lit at a time, the
/// arrows, Return and Escape, and a click elsewhere only closes it.
@MainActor
@Observable
final class GlassMenu {
    static let width: CGFloat = 250
    /// With a search on top.
    static let searchWidth: CGFloat = 336
    static let rowHeight: CGFloat = 34
    static let titleHeight: CGFloat = 30
    static let padding: CGFloat = 6
    static let radius: CGFloat = 18
    /// Around the search's capsule.
    static let searchRadius = GlassSearch.height / 2 + padding
    /// Under the pointer, beside what is chosen: lighter than it.
    static var hover: Color { Theme.fill.opacity(0.6) }

    struct Item: Identifiable {
        enum Icon {
            case logo(ModelSource)
            case symbol(String)
        }

        let title: String
        let icon: Icon
        let action: () -> Void
        var id: String { title }

        init(_ title: String, symbol: String, action: @escaping () -> Void) {
            self.title = title
            icon = .symbol(symbol)
            self.action = action
        }

        /// What `source` is, called by its name unless it has another here.
        init(_ source: ModelSource, title: String? = nil, action: @escaping () -> Void) {
            self.title = title ?? source.name
            icon = .logo(source)
            self.action = action
        }
    }

    /// The button it is open from.
    private(set) var owner: String?
    private(set) var items: [Item] = []
    /// The row lit.
    var selection: Item.ID?

    func open(_ items: [Item], from owner: String) {
        self.items = items
        self.owner = owner
        selection = nil
    }

    func close() { owner = nil }

    func move(_ step: Int) {
        selection = items.map(\.id).stepped(step, from: selection)
    }

    func pick(_ item: Item? = nil) {
        guard let item = item ?? items.first(where: { $0.id == selection }) else { return }
        close()
        item.action()
    }
}

extension View {
    /// The button `menu` opens from as `owner`.
    func glassMenuOwner(_ owner: String, of menu: GlassMenu) -> some View {
        anchorPreference(key: GlassMenuAnchor.self, value: .bounds) { menu.owner == owner ? $0 : nil }
    }

    /// Where `menu` shows, over all of this view: under its button, from
    /// its left on the left half and its right on the right half, or above
    /// it when there is no room.
    func glassMenu(_ menu: GlassMenu) -> some View {
        overlayPreferenceValue(GlassMenuAnchor.self) { anchor in
            GeometryReader { geometry in
                if let anchor {
                    let button = geometry[anchor]
                    let size = GlassMenuPanel.size(of: menu.items)
                    let isLeading = button.minX < geometry.size.width / 2
                    let isUnder = button.maxY + GlassMenuPanel.gap + size.height < geometry.size.height
                    GlassMenuPanel(menu: menu)
                        .frame(width: size.width, height: size.height)
                        .offset(x: isLeading ? button.minX : button.maxX - size.width,
                                y: isUnder ? button.maxY + GlassMenuPanel.gap : button.minY - GlassMenuPanel.gap - size.height)
                        .transition(.opacity)
                }
            }
            .animation(Theme.quick, value: menu.owner)
        }
    }
}

private struct GlassMenuAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

private struct GlassMenuPanel: View {
    let menu: GlassMenu

    /// From its button.
    static let gap: CGFloat = 12

    static func size(of items: [GlassMenu.Item]) -> CGSize {
        CGSize(width: GlassMenu.width, height: CGFloat(items.count) * GlassMenu.rowHeight + GlassMenu.padding * 2)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(menu.items) { row($0) }
        }
        .glassMenuPanel()
        .background(OutsideEvents(close: menu.close) { key in
            switch key {
            case .up: menu.move(-1)
            case .down: menu.move(1)
            case .enter: menu.pick()
            }
        })
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { menu.close() }
    }

    private func row(_ item: GlassMenu.Item) -> some View {
        Button { menu.pick(item) } label: {
            HStack(spacing: 10) {
                switch item.icon {
                case .logo(let source):
                    ModelLogo(source: source, size: 20)
                case .symbol(let symbol):
                    Image(systemName: symbol)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 20)
                }
                Text(item.title)
                Spacer(minLength: 0)
            }
            .glassMenuRow(isLit: item.id == menu.selection)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { menu.selection = item.id } else if menu.selection == item.id { menu.selection = nil }
        }
    }
}

/// What is done outside the panel it is behind: a click there or Escape
/// closes it, and does nothing else, as with a system menu; the arrows and
/// Return are the panel's when it takes them.
struct OutsideEvents: NSViewRepresentable {
    enum Key { case up, down, enter }

    let close: () -> Void
    /// Nil leaves these keys to the panel's field.
    var press: ((Key) -> Void)?

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.close = close
        view.press = press
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var close: () -> Void = {}
        var press: ((Key) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
            ) { [weak self] event in
                let isTaken = MainActor.assumeIsolated { self?.takes(event) ?? false }
                return isTaken ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func takes(_ event: NSEvent) -> Bool {
            guard event.window === window else { return false }
            guard event.type == .keyDown else {
                if bounds.contains(convert(event.locationInWindow, from: nil)) { return false }
                close()
                return true
            }
            if event.keyCode == 53 {
                close()
                return true
            }
            let key: Key? = switch event.keyCode {
            case 126: .up
            case 125: .down
            case 36, 76: .enter
            default: nil
            }
            guard let key, let press else { return false }
            press(key)
            return true
        }
    }
}
