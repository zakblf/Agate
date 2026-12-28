import AppKit
import VaultKit

/// The window's tabs on the left of the toolbar, as in Safari's compact
/// layout, in one glass capsule of the toolbar's: the tab in front sits on a
/// gray one, the others are their icon and title, separated by a thin
/// line, lit under the pointer, where their ✕ shows. A click picks a tab, a drag moves it along the others, and the
/// + at the end opens one. Back and Forward start the bar, as in Safari:
/// they go through what the tabs show.
@MainActor
final class TabsToolbarView: NSView {
    /// Between the bar's edges and what is in it, and between the tabs
    /// and the +: the same all around.
    static let inset: CGFloat = 4
    static let tabHeight: CGFloat = 28
    /// How narrow a tab gets before the tabs no longer fit.
    static let narrowestTab: CGFloat = 44
    /// A tab's width when there is room: the bar is as wide as its tabs at
    /// this width, and grows with each tab up to the room there is.
    static let tabWidth: CGFloat = 190

    /// Back and Forward, and the room after them.
    static let navigationWidth: CGFloat = tabHeight * 2 + inset

    let bar: TabsBar
    /// Their target and their state are the toolbar's.
    let back = HoverButton(symbol: "chevron.left", label: String(localized: "Back"))
    let forward = HoverButton(symbol: "chevron.right", label: String(localized: "Forward"))
    private let windowModel: WindowModel
    private let plus = HoverButton(symbol: "plus", label: String(localized: "New Tab"))
    private var narrowest: NSLayoutConstraint!
    private var widest: NSLayoutConstraint!
    private var ideal: NSLayoutConstraint!

    init(window: WindowModel) {
        windowModel = window
        bar = TabsBar(window: window)
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Self.tabHeight))
        translatesAutoresizingMaskIntoConstraints = false
        plus.toolTip = String(localized: "New tab (⌘T)")
        plus.target = self
        plus.action = #selector(newTab)
        back.toolTip = String(localized: "Back (⌘[)")
        forward.toolTip = String(localized: "Forward (⌘])")
        // Placed in `layout`.
        addSubview(back)
        addSubview(forward)
        addSubview(bar)
        addSubview(plus)
        // AppKit gives the item a width between the narrowest and the
        // widest, as wide as it can below the ideal, whose priority is
        // under the one AppKit fits items at: the bar is as wide as its
        // tabs, up to the room the other items leave, never wider. Below
        // the views' own ideal: the tabs narrow before the views become a pop-up button.
        widest = widthAnchor.constraint(lessThanOrEqualToConstant: Self.width(for: 1))
        narrowest = widthAnchor.constraint(greaterThanOrEqualToConstant: 160)
        ideal = widthAnchor.constraint(equalToConstant: Self.width(for: 1))
        ideal.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.fittingSizeCompression.rawValue - 2)
        NSLayoutConstraint.activate([widest, narrowest, ideal, heightAnchor.constraint(equalToConstant: Self.tabHeight)])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        bar.container = self
        bar.update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    @objc private func newTab() {
        windowModel.openTab(.home)
    }

    /// The number of tabs changed: the width the bar asks for, and the
    /// narrowest it gets.
    func tabCountDidChange(_ count: Int) {
        let narrow = Self.navigationWidth + Self.inset * 3 + CGFloat(min(max(count, 1), 2)) * Self.narrowestTab + Self.tabHeight
        if narrowest.constant != narrow { narrowest.constant = narrow }
        let width = Self.width(for: count)
        if widest.constant != width { widest.constant = width }
        if ideal.constant != width { ideal.constant = width }
    }

    /// The bar's width for Back and Forward, `count` tabs at their width,
    /// and the +.
    static func width(for count: Int) -> CGFloat {
        let count = CGFloat(max(count, 1))
        return navigationWidth + inset * 3 + count * tabWidth + (count - 1) * TabsBar.gap + tabHeight
    }

    /// Back and Forward, the tabs across the bar and the + at
    /// its end, each as far from the bar's edge as the tabs are from its
    /// top.
    override func layout() {
        super.layout()
        let side = Self.tabHeight
        let back = NSRect(x: Self.inset, y: 0, width: side, height: side)
        if self.back.frame != back { self.back.frame = back }
        let forward = NSRect(x: back.maxX, y: 0, width: side, height: side)
        if self.forward.frame != forward { self.forward.frame = forward }
        let plus = NSRect(x: bounds.width - Self.inset - side, y: 0, width: side, height: side)
        if self.plus.frame != plus { self.plus.frame = plus }
        let start = forward.maxX + Self.inset
        let bar = NSRect(x: start, y: 0, width: max(0, plus.minX - Self.inset - start), height: side)
        if self.bar.frame != bar { self.bar.frame = bar }
    }

}

/// The tabs themselves, side by side at equal widths.
@MainActor
final class TabsBar: SegmentBar {
    private let windowModel: WindowModel
    private var model: AppModel { windowModel.app }
    weak var container: TabsToolbarView?
    /// The tabs in order, each drawn by its view, kept while it is open
    /// so a drag or a switch moves views and makes none.
    private var order: [UUID] = []
    private var views: [UUID: TabView] = [:]
    private var separators: [CALayer] = []
    private var activeID: UUID?
    /// The tab being dragged, and where along it the pointer holds it.
    private var dragged: (id: UUID, grip: CGFloat)?
    static let gap: CGFloat = 2

    init(window: WindowModel) {
        windowModel = window
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(String(localized: "Tabs"))
        // Read once AppKit is done making the item, so the tabs are
        // followed here alone.
        Task { [weak self] in
            if let self { follow(self, { $0.currentTabs }) { $0.show($1, animated: $0.window?.isVisible == true) } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Following the window's tabs

    /// Shows the tabs at once, as the window first shows.
    func update() {
        show(currentTabs, animated: false)
    }

    private struct Tabs: Sendable {
        let tabs: [(id: UUID, item: BarItem)]
        let active: UUID
    }

    private var currentTabs: Tabs {
        Tabs(tabs: windowModel.tabBar.map { tab in
            (tab.id, BarItem(id: tab.id.uuidString, name: model.title(for: tab.place), icon: model.icon(for: tab.place)))
        }, active: windowModel.activeTabID)
    }

    private func show(_ state: Tabs, animated: Bool) {
        let ids = state.tabs.map(\.id)
        var added: [UUID] = []
        for (id, item) in state.tabs {
            let view = views[id] ?? {
                let tab = TabView()
                tab.press = { [weak self] in self?.windowModel.selectTab(id) }
                tab.closes = { [weak self] in self?.windowModel.closeTab(id) }
                views[id] = tab
                addSubview(tab)
                added.append(id)
                return tab
            }()
            view.item = item
        }
        for id in order where !ids.contains(id) {
            views.removeValue(forKey: id)?.removeFromSuperview()
        }
        let countChanged = ids.count != order.count
        order = ids
        activeID = state.active
        if countChanged { container?.tabCountDidChange(ids.count) }
        for (id, view) in views {
            view.isActive = id == activeID
            view.canClose = ids.count > 1
        }
        // A tab just opened grows from nothing where it goes.
        let frames = slots()
        for id in added {
            guard let view = views[id], let index = order.firstIndex(of: id) else { continue }
            view.frame = animated ? NSRect(x: frames[index].minX, y: 0, width: 0, height: bounds.height) : frames[index]
        }
        place(animated: animated)
    }

    // MARK: Where each tab goes

    /// Each tab's place: the bar shared equally, a little apart.
    private func slots() -> [NSRect] {
        let count = CGFloat(max(order.count, 1))
        let width = max(floor((bounds.width - Self.gap * (count - 1)) / count), TabsToolbarView.narrowestTab / 2)
        return order.indices.map { NSRect(x: CGFloat($0) * (width + Self.gap), y: 0, width: width, height: bounds.height) }
    }

    override func layout() {
        super.layout()
        place(animated: false)
    }

    /// Puts each tab in its place but the one being dragged, which follows
    /// the pointer: the others slide aside.
    private func place(animated: Bool) {
        let frames = slots()
        NSAnimationContext.runAnimationGroup { context in
            // The tabs slide aside as a note slides in (`Theme.slide`).
            context.duration = animated ? Theme.slideDuration : 0
            context.timingFunction = Theme.slideTiming
            context.allowsImplicitAnimation = animated
            for (index, id) in order.enumerated() where id != dragged?.id {
                guard let view = views[id], view.frame != frames[index] else { continue }
                if animated { view.animator().frame = frames[index] } else { view.frame = frames[index] }
            }
        }
        updateSeparators()
    }

    /// A thin line between two tabs, but beside the one in front and the one
    /// under the pointer, which have their own capsule.
    private func updateSeparators() {
        let frames = slots()
        let count = max(order.count - 1, 0)
        while separators.count < count {
            let line = CALayer()
            layer?.addSublayer(line)
            separators.append(line)
        }
        while separators.count > count { separators.removeLast().removeFromSuperlayer() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color = effectiveAppearance.resolved(Palette.barLine).cgColor
        for (index, line) in separators.enumerated() {
            let pair = order[index...index + 1].compactMap { views[$0] }
            line.backgroundColor = color
            line.frame = NSRect(x: frames[index].maxX + Self.gap / 2 - 0.5, y: (bounds.height - 20) / 2, width: 1, height: 20)
            line.opacity = pair.contains { $0.isActive || $0.isHovered } ? 0 : 1
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSeparators()
    }

    private func tab(under event: NSEvent) -> UUID? {
        let tab = segment(under: event)
        return views.first { $0.value === tab }?.key
    }

    override func hover(_ segment: BarSegment?) {
        guard dragged == nil, segment !== hovered else { return }
        super.hover(segment)
        updateSeparators()
    }

    // MARK: Clicks and drags

    /// A click picks the tab at once; dragged sideways, the tab follows
    /// the pointer and the others slide out of its way.
    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let id = tab(under: event), let view = views[id], let window else { return }
        if event.clickCount == 1 { windowModel.selectTab(id) }
        view.isPressed = true
        var isDragging = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let point = convert(next.locationInWindow, from: nil)
            if !isDragging {
                guard abs(point.x - start.x) > 3 else { continue }
                isDragging = true
                hover(nil)
                dragged = (id, start.x - view.frame.minX)
                view.isLifted = true
            }
            drag(id, to: point)
        }
        view.isPressed = false
        if isDragging {
            view.isLifted = false
            dragged = nil
            place(animated: true)
        }
        hover(segment(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)))
    }

    /// The dragged tab under the pointer, kept within the bar; it takes
    /// the place of the tab whose middle it passes.
    private func drag(_ id: UUID, to point: NSPoint) {
        guard let grip = dragged?.grip, let view = views[id], let from = order.firstIndex(of: id) else { return }
        let frames = slots()
        let x = min(max(point.x - grip, 0), max(0, bounds.width - view.frame.width))
        view.frame.origin.x = x
        let middle = x + view.frame.width / 2
        let target = frames.firstIndex { middle < $0.maxX } ?? frames.count - 1
        guard target != from else { return }
        windowModel.moveTab(id, to: target)
        order.insert(order.remove(at: from), at: target)
        place(animated: true)
    }

    /// A middle click closes the tab, as in Safari.
    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, let id = tab(under: event) else {
            return super.otherMouseUp(with: event)
        }
        windowModel.closeTab(id)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let id = tab(under: event) else { return nil }
        let isAlone = order.count < 2
        return MenuBuilder.menu([
            .action(String(localized: "New Tab"), "plus") { [weak self] in self?.windowModel.openTab(.home) },
            .divider,
            .action(String(localized: "Close Tab"), "xmark", isEnabled: !isAlone) { [weak self] in self?.windowModel.closeTab(id) },
            .action(String(localized: "Close Other Tabs"), "xmark.square", isEnabled: !isAlone) { [weak self] in
                self?.windowModel.closeOtherTabs(than: id)
            },
        ])
    }
}

/// One tab: under the pointer, its ✕ at its start, as in Safari.
@MainActor
private final class TabView: BarSegment {
    /// Raised above the others while dragged.
    var isLifted = false { didSet { if isLifted != oldValue { restyle() } } }
    var canClose = true { didSet { if canClose != oldValue { restyle() } } }
    var closes: (() -> Void)?

    /// Under the tab in front.
    private let chosen = ChosenCapsule()
    private let close = HoverButton(symbol: "xmark", label: String(localized: "Close Tab"), pointSize: 9, weight: .bold, side: 18)

    override init() {
        super.init()
        layer?.masksToBounds = false
        close.toolTip = String(localized: "Close tab (⌘W)")
        close.target = self
        close.action = #selector(closeTab)
        close.alphaValue = 0
        addSubview(chosen, positioned: .below, relativeTo: icon)
        addSubview(close)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Clicks go to the bar, which picks and drags tabs; only the ✕ takes
    /// its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        close.alphaValue > 0 && close.frame.contains(convert(point, from: superview)) ? close : nil
    }

    @objc private func closeTab() { closes?() }

    override func layout() {
        super.layout()
        chosen.frame = bounds
        // The ✕ at the tab's start, as in Safari, or over the icon when
        // the tab is narrow.
        let side = close.frame.width
        let x = bounds.width > 120 ? 6 : icon.frame.midX - side / 2
        close.frame = NSRect(x: x, y: floor((bounds.height - side) / 2), width: side, height: side)
        if isHovered { showClose() }
    }

    override func restyle() {
        super.restyle()
        showClose()
    }

    private func showClose() {
        let showsClose = isHovered && canClose && !isLifted
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.quickDuration
            close.animator().alphaValue = showsClose ? 1 : 0
            // On a narrow tab, the ✕ shows over the icon, in its place.
            icon.animator().alphaValue = showsClose && close.frame.intersects(icon.frame) ? 0 : 1
        }
    }

    /// A dragged tab is lifted, on white with a shadow.
    override func updateCapsule() {
        super.updateCapsule()
        chosen.isHidden = !isActive || isLifted
        capsule.shadowOpacity = isLifted ? 0.25 : 0
        capsule.borderWidth = isLifted ? 0.5 : 0
        layer?.zPosition = isLifted ? 1 : 0
        guard isLifted else { return }
        let isDark = effectiveAppearance.isDark
        capsule.backgroundColor = (isDark ? NSColor(white: 1, alpha: 0.15) : .white).cgColor
        capsule.shadowColor = NSColor.black.cgColor
        capsule.shadowRadius = 6
        capsule.shadowOffset = CGSize(width: 0, height: -2)
        capsule.borderColor = (isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.06)).cgColor
    }
}

/// A borderless button that lights under the pointer, by a circle for a
/// symbol and by a capsule for a title: the tabs' + and ✕, Update View.
@MainActor
final class HoverButton: NSButton {
    private let capsule = CALayer()
    private var isHovered = false { didSet { restyle() } }

    override var isEnabled: Bool {
        didSet { restyle() }
    }
    private var tracking: NSTrackingArea?

    init(symbol: String, label: String, pointSize: CGFloat = 13, weight: NSFont.Weight = .medium, side: CGFloat = 28) {
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        isBordered = false
        bezelStyle = .regularSquare
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight))
        imagePosition = .imageOnly
        setAccessibilityLabel(label)
        wantsLayer = true
        capsule.cornerCurve = .continuous
        layer?.insertSublayer(capsule, at: 0)
        restyle()
    }

    /// Its title in place of a symbol, on a capsule as wide as it.
    convenience init(title: String) {
        self.init(symbol: "", label: title)
        imagePosition = .noImage
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: Palette.barText,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        guard imagePosition == .noImage else { return size }
        return NSSize(width: size.width + 20, height: TabsToolbarView.tabHeight)
    }

    override func layout() {
        super.layout()
        let height = min(bounds.width, bounds.height)
        let width = imagePosition == .noImage ? bounds.width : height
        capsule.frame = NSRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height)
        capsule.cornerRadius = height / 2
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        let isHovered = isHovered && isEnabled
        let fill = isHovered ? effectiveAppearance.resolved(CellDrawing.hover) : .clear
        capsule.backgroundColor = fill.cgColor
        contentTintColor = !isEnabled ? .tertiaryLabelColor : isHovered ? .labelColor : .secondaryLabelColor
    }
}

extension NSAppearance {
    /// A dynamic color as it shows in this appearance, for a layer.
    func resolved(_ color: NSColor) -> NSColor {
        var resolved = color
        performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.deviceRGB) ?? color }
        return resolved
    }
}
