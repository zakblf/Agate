import AppKit
import SwiftUI

/// A panel drawn as macOS's own menus are, read off a menu on screen: a
/// window of the menus' level holding Liquid Glass (`NSGlassEffectView`,
/// regular, untinted, 12-point corners), whose edge and shadow are the
/// glass's own, with no arrow, just under the button that opens it. A
/// click anywhere else, Esc, or the app going to the background closes
/// it, as a menu. Options and the views' menu show in one, in place of a
/// popover, whose larger corners and arrow set them apart from the menus
/// beside them.
@MainActor
final class MenuPanel: NSPanel {
    /// The corners of macOS's menus, as their glass has them.
    static let cornerRadius: CGFloat = 12
    /// Room around the glass for its shadow, which the glass draws itself
    /// past its edge: a menu's window keeps 75 points.
    private static let margin: CGFloat = 40
    /// Between the button and the panel's top.
    private static let gap: CGFloat = 6
    /// The least room between the panel and the window's edge.
    private static let edge: CGFloat = 8

    /// Called once the panel has closed, whatever closed it.
    var didClose: (() -> Void)?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private weak var anchor: NSView?
    /// The window made unmovable while the panel is open.
    private weak var pinned: NSWindow?
    private var isClosing = false

    convenience init<Content: View>(_ content: Content) {
        self.init(
            contentRect: NSRect(x: 0, y: 0, width: 10 + 2 * Self.margin, height: 10 + 2 * Self.margin),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        // The glass draws the shadow, as a menu's does.
        hasShadow = false
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow
        isMovable = false

        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Self.cornerRadius
        let keys = MenuKeys()
        let host = MenuHostingView(rootView: MenuPanelContent(content: content, keys: keys) { [weak self] size in
            self?.fit(size)
        })
        self.keys = keys
        host.sizingOptions = []
        // The content over the glass, not in it: the glass lays out what it
        // holds itself, and left the top of a taller page out of reach of
        // the pointer.
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 10 + 2 * Self.margin, height: 10 + 2 * Self.margin))
        root.addSubview(glass)
        root.addSubview(host)
        contentView = root
        self.glass = glass
        self.host = host
        layoutGlass()
    }

    /// The glass, laid out by hand: resizing it with the window from a
    /// window smaller than its margins lost its size and place.
    private weak var glass: NSGlassEffectView?
    /// The content, sized with the glass by hand too: left at the size it
    /// opened with, a taller page's top was drawn past it, where no click
    /// reached it.
    private weak var host: NSView?

    private func layoutGlass() {
        let frame = NSRect(origin: NSPoint(x: Self.margin, y: Self.margin), size: glassSize)
        glass?.frame = frame
        host?.frame = frame
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc closes it, as a menu.
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    /// ↑, ↓, Return, → and ← move through the lines, as in a menu; not
    /// while a name or a search is typed in.
    private var keys: MenuKeys?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !(firstResponder is NSText), keys?.handle(event) == true { return }
        super.sendEvent(event)
    }

    /// Shows the panel under `view`, its middle under the view's, kept on
    /// the screen.
    func show(below view: NSView) {
        guard let window = view.window else { return }
        anchor = view
        // The content's first size, before the panel shows.
        host?.layoutSubtreeIfNeeded()
        // The window's toolbar, and the band under it, drag the window,
        // and the window server gave them the clicks on the panel's top,
        // over them: the window stays put while the panel is open.
        if window.isMovable {
            window.isMovable = false
            pinned = window
        }
        // Not a child of the window, as a menu isn't: the window server
        // gave a child's top to its parent's toolbar, to drag the window
        // by, and no click reached it. The window moving or going closes
        // it instead.
        place()
        makeKeyAndOrderFront(nil)
        watch()
    }

    override func close() {
        guard !isClosing else { return }
        isClosing = true
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        pinned?.isMovable = true
        pinned = nil
        super.close()
        didClose?()
        didClose = nil
    }

    // MARK: Size and place

    /// The glass's size, as the content asks.
    private var glassSize = CGSize(width: 10, height: 10)

    /// Takes the content's size, its top kept where it is.
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != glassSize else { return }
        glassSize = size
        guard isVisible else { place(); return }
        // Once the click that changed the page is over, not inside the
        // content's layout: the window moved and resized under a click in
        // progress, and the content took no click after it.
        guard !placeScheduled else { return }
        placeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.placeScheduled = false
            self.place()
        }
    }
    private var placeScheduled = false

    /// The glass under the button, its middle under the button's, kept on
    /// the screen; the window around it, larger by the shadow's room.
    private func place() {
        let size = glassSize
        var glass = NSRect(origin: frame.origin, size: size).offsetBy(dx: Self.margin, dy: Self.margin)
        if let anchor, let window = anchor.window {
            let button = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
            // Inside the window, as a menu stays in its app: its middle
            // under the button's, or, if that would go past the window's
            // side, its edge on the button's, as a pull-down near the edge.
            let bounds = window.frame.intersection((window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite)
            var x = button.midX - size.width / 2
            if x + size.width > bounds.maxX - Self.edge { x = button.maxX - size.width }
            if x < bounds.minX + Self.edge { x = button.minX }
            x = min(max(x, bounds.minX + Self.edge), bounds.maxX - size.width - Self.edge)
            let y = max(button.minY - Self.gap - size.height, bounds.minY + Self.edge)
            glass.origin = NSPoint(x: x, y: y)
        }
        setFrame(glass.insetBy(dx: -Self.margin, dy: -Self.margin), display: false)
        layoutGlass()
    }

    // MARK: Closing as a menu

    private func watch() {
        let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, !self.holds(event.window) { self.close() }
            }
            return event
        }
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        monitors = [local, global].compactMap { $0 }
        let closing: [(NSNotification.Name, AnyObject?)] = [
            (NSApplication.didResignActiveNotification, nil),
            (NSWindow.willMoveNotification, anchor?.window),
            (NSWindow.didResizeNotification, anchor?.window),
            (NSWindow.willCloseNotification, anchor?.window),
            (NSWindow.didMiniaturizeNotification, anchor?.window),
        ]
        observers = closing.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    /// Whether a click in `window` is the panel's own: in it, or in what
    /// it opened, a popover such as the icon picker or a menu.
    private func holds(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        if window === self { return true }
        var parent = window.parent
        while let candidate = parent {
            if candidate === self { return true }
            parent = candidate.parent
        }
        let name = String(describing: type(of: window))
        return name.contains("Popover") || name.contains("Menu")
    }
}

/// The panel's content view, which takes a click even before the panel is
/// key, as a menu's items do.
private final class MenuHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The panel's content, which tells the panel its size.
private struct MenuPanelContent<Content: View>: View {
    let content: Content
    let keys: MenuKeys
    let resize: (CGSize) -> Void

    var body: some View {
        content
            .environment(keys)
            .fixedSize()
            .containerShape(.rect(cornerRadius: MenuPanel.cornerRadius))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
