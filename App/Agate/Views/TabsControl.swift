import AppKit
import VaultKit

/// The window's tabs on the left of the toolbar, as in Safari's compact
/// layout: the toolbar draws the item as one Liquid Glass bar; inside it,
/// the tab in front sits on a lighter capsule, the others are their icon
/// and title, separated by a thin line, lit under the pointer, where their
/// ✕ shows. A click picks a tab, a drag moves it along the others, and the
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
        // the views' own ideal: the tabs narrow before views leave the bar.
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
final class TabsBar: NSView {
    private let windowModel: WindowModel
    private var model: AppModel { windowModel.app }
    weak var container: TabsToolbarView?
    /// The tabs in order, each drawn by its view, kept while it is open
    /// so a drag or a switch moves views and makes none.
    private var order: [UUID] = []
    private var views: [UUID: TabView] = [:]
    private var separators: [CALayer] = []
    private var activeID: UUID?
    private var hoveredID: UUID?
    /// The tab being dragged, and where along it the pointer holds it.
    private var dragged: (id: UUID, grip: CGFloat)?
    private var tracking: NSTrackingArea?
    static let gap: CGFloat = 2

    init(window: WindowModel) {
        windowModel = window
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(String(localized: "Tabs"))
        // Read once AppKit is done making the item, so the tabs are
        // followed here alone.
        Task { [weak self] in self?.follow() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    // MARK: Following the window's tabs

    private func follow() {
        let tabs = withObservationTracking {
            currentTabs()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        show(tabs, animated: window?.isVisible == true)
    }

    /// Shows the tabs at once, as the window first shows.
    func update() {
        show(currentTabs(), animated: false)
    }

    private func currentTabs() -> (tabs: [TabView.Content], active: UUID) {
        let tabs = windowModel.tabBar.map { tab in
            TabView.Content(id: tab.id, title: model.title(for: tab.place), icon: TabIcon(place: tab.place, app: model))
        }
        return (tabs, windowModel.activeTabID)
    }

    private func show(_ state: (tabs: [TabView.Content], active: UUID), animated: Bool) {
        let ids = state.tabs.map(\.id)
        var added: [UUID] = []
        for content in state.tabs {
            let view: TabView
            if let open = views[content.id] {
                view = open
            } else {
                view = TabView()
                views[content.id] = view
                addSubview(view)
                added.append(content.id)
            }
            view.content = content
        }
        for id in order where !ids.contains(id) {
            views.removeValue(forKey: id)?.removeFromSuperview()
        }
        if let hoveredID, !ids.contains(hoveredID) { self.hoveredID = nil }
        let countChanged = ids.count != order.count
        order = ids
        activeID = state.active
        if countChanged { container?.tabCountDidChange(ids.count) }
        for (id, view) in views {
            view.isActive = id == activeID
            view.isHovered = id == hoveredID && dragged == nil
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
        updateSeparators(frames)
    }

    /// A thin line between two tabs, but beside the one in front, the one
    /// under the pointer and the one dragged, which have their own capsule.
    private func updateSeparators(_ frames: [NSRect]) {
        let count = max(order.count - 1, 0)
        while separators.count < count {
            let line = CALayer()
            layer?.addSublayer(line)
            separators.append(line)
        }
        while separators.count > count { separators.removeLast().removeFromSuperlayer() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let color = effectiveAppearance.resolved(.separatorColor).cgColor
        for (index, line) in separators.enumerated() where frames.indices.contains(index) {
            let pair = [order[index], order[index + 1]]
            let isHidden = pair.contains { $0 == activeID || $0 == dragged?.id || ($0 == hoveredID && dragged == nil) }
            line.backgroundColor = color
            line.frame = NSRect(x: frames[index].maxX + Self.gap / 2 - 0.5, y: (bounds.height - 14) / 2, width: 1, height: 14)
            line.opacity = isHidden ? 0 : 1
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSeparators(slots())
    }

    private func tab(at point: NSPoint) -> UUID? {
        order.first { views[$0]?.frame.contains(point) == true }
    }

    // MARK: The pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        hover(tab(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseEntered(with event: NSEvent) {
        hover(tab(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        hover(nil)
    }

    private func hover(_ id: UUID?) {
        guard id != hoveredID, dragged == nil else { return }
        hoveredID = id
        for (tabID, view) in views { view.isHovered = tabID == id }
        updateSeparators(slots())
    }

    // MARK: Clicks and drags

    /// A click picks the tab at once; dragged sideways, the tab follows
    /// the pointer and the others slide out of its way.
    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let id = tab(at: start), let view = views[id], let window else { return }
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
                updateSeparators(slots())
            }
            drag(id, to: point)
        }
        view.isPressed = false
        if isDragging {
            view.isLifted = false
            dragged = nil
            place(animated: true)
        }
        hover(tab(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)))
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
        guard event.buttonNumber == 2, let id = tab(at: convert(event.locationInWindow, from: nil)) else {
            return super.otherMouseUp(with: event)
        }
        windowModel.closeTab(id)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let id = tab(at: convert(event.locationInWindow, from: nil)) else { return nil }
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

    /// The ✕ of a tab closes it.
    fileprivate func close(_ view: TabView) {
        guard let id = views.first(where: { $0.value === view })?.key else { return }
        windowModel.closeTab(id)
    }
}

/// One tab: its capsule, its icon and its title, in the middle; under the
/// pointer, its ✕ at its start, as in Safari.
@MainActor
private final class TabView: NSView {
    struct Content: Equatable {
        let id: UUID
        let title: String
        let icon: TabIcon
    }

    var content: Content? {
        didSet {
            guard content != oldValue, let content else { return }
            title.stringValue = content.title
            icon.image = content.icon.image
            toolTip = content.title
            setAccessibilityLabel(content.title)
            needsLayout = true
        }
    }
    var isActive = false { didSet { if isActive != oldValue { restyle() } } }
    var isHovered = false { didSet { if isHovered != oldValue { restyle() } } }
    var isPressed = false { didSet { if isPressed != oldValue { restyle() } } }
    /// Raised above the others while dragged.
    var isLifted = false { didSet { if isLifted != oldValue { restyle() } } }
    var canClose = true { didSet { if canClose != oldValue { restyle() } } }

    private let capsule = CALayer()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let close = HoverButton(symbol: "xmark", label: String(localized: "Close Tab"), pointSize: 9, weight: .bold, side: 18)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        capsule.cornerCurve = .continuous
        layer?.addSublayer(capsule)
        icon.imageScaling = .scaleProportionallyDown
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.cell?.truncatesLastVisibleLine = true
        close.toolTip = String(localized: "Close tab (⌘W)")
        close.target = self
        close.action = #selector(closeTab)
        close.alphaValue = 0
        for view in [icon, title, close] as [NSView] { addSubview(view) }
        setAccessibilityRole(.radioButton)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Clicks go to the bar, which picks and drags tabs; only the ✕ takes
    /// its own.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if close.alphaValue > 0, close.frame.contains(local) { return close }
        return nil
    }

    @objc private func closeTab() {
        (superview as? TabsBar)?.close(self)
    }

    /// The icon and the title in the middle; the title cut short with an
    /// ellipsis once the tab is narrow, then the icon alone.
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsule.frame = bounds
        capsule.cornerRadius = bounds.height / 2
        CATransaction.commit()
        let iconSide: CGFloat = 16, spacing: CGFloat = 6, padding: CGFloat = 12
        // The title's own width: a label cut short asks for no more than
        // it was given.
        let font = title.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let titleWidth = ceil((title.stringValue as NSString).size(withAttributes: [.font: font]).width) + 4
        let room = bounds.width - padding * 2
        let showsTitle = room > iconSide + spacing + 16
        let width = showsTitle ? min(iconSide + spacing + titleWidth, room) : iconSide
        let x = floor((bounds.width - width) / 2)
        icon.frame = NSRect(x: x, y: floor((bounds.height - iconSide) / 2), width: iconSide, height: iconSide)
        title.isHidden = !showsTitle
        let titleHeight = ceil(title.intrinsicContentSize.height)
        title.frame = NSRect(
            x: icon.frame.maxX + spacing, y: floor((bounds.height - titleHeight) / 2),
            width: max(0, width - iconSide - spacing), height: titleHeight)
        // The ✕ at the tab's start, as in Safari, or over the icon when
        // the tab is narrow.
        let side = close.frame.width
        let closeX = bounds.width > 120 ? 6 : icon.frame.midX - side / 2
        close.frame = NSRect(x: closeX, y: floor((bounds.height - side) / 2), width: side, height: side)
    }

    private func restyle() {
        let showsClose = isHovered && canClose && !isLifted
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.quickDuration
            close.animator().alphaValue = showsClose ? 1 : 0
            // On a narrow tab, the ✕ shows over the icon, in its place.
            icon.animator().alphaValue = showsClose && close.frame.intersects(icon.frame) ? 0 : 1
        }
        title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: isActive ? .semibold : .regular)
        title.textColor = isActive ? .labelColor : .secondaryLabelColor
        icon.contentTintColor = isActive ? .labelColor : .secondaryLabelColor
        setAccessibilityValue(isActive)
        updateCapsule()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateCapsule()
    }

    /// Drawn again when Boring Mode or the accent changes
    /// (`AccentChoice.redrawWindows`): the capsule takes the new white.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { updateCapsule() }

    /// The tab in front on a capsule a little lighter than the bar, as a
    /// segmented control's selection; another under the pointer on a
    /// fainter one; a dragged tab lifted, with a shadow.
    private func updateCapsule() {
        let appearance = effectiveAppearance
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let fill: NSColor
        if isActive || isLifted {
            fill = isDark ? NSColor(white: 1, alpha: isPressed ? 0.2 : 0.15) : PageTint.drawnChosenWhite.withAlphaComponent(isPressed ? 0.8 : 1)
        } else if isPressed {
            fill = appearance.resolved(.labelColor).withAlphaComponent(0.1)
        } else if isHovered {
            fill = appearance.resolved(.labelColor).withAlphaComponent(0.06)
        } else {
            fill = .clear
        }
        capsule.backgroundColor = fill.cgColor
        capsule.shadowColor = NSColor.black.cgColor
        // The tab in front stands out by its shadow and a fine edge, as
        // `ChosenPill`.
        capsule.shadowOpacity = isLifted ? 0.25 : (isActive ? (isDark ? 0.3 : 0.16) : 0)
        capsule.shadowRadius = isLifted ? 6 : 2
        capsule.shadowOffset = CGSize(width: 0, height: isLifted ? -2 : -1)
        capsule.borderWidth = isActive || isLifted ? 0.5 : 0
        capsule.borderColor = (isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.06)).cgColor
        layer?.zPosition = isLifted ? 1 : 0
    }
}

/// A round borderless button that lights under the pointer, for the tabs'
/// + and ✕.
@MainActor
final class HoverButton: NSButton {
    private let circle = CALayer()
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
        circle.cornerCurve = .continuous
        layer?.insertSublayer(circle, at: 0)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        circle.frame = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        circle.cornerRadius = side / 2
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
        circle.backgroundColor = fill.cgColor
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

/// A tab's icon: Home's house, Recent's clock, or its base's icon.
struct TabIcon: Equatable {
    private let choice: IconChoice

    @MainActor
    init(place: Place, app: AppModel) {
        guard let baseID = place.baseID else {
            choice = .symbol(place.isRecent == true ? "clock" : "house")
            return
        }
        choice = app.base(id: baseID)?.config?.iconChoice ?? .baseDefault
    }

    @MainActor
    var image: NSImage? {
        switch choice {
        case .symbol(let name):
            Self.symbol(name) ?? Self.symbol(IconChoice.baseDefault.text)
        case .emoji(let emoji):
            Self.emoji(emoji)
        }
    }

    /// An icon at the size of the toolbar's symbols, such as a view's.
    @MainActor
    static func image(_ choice: IconChoice) -> NSImage? {
        switch choice {
        case .symbol(let name): Self.symbol(name)
        case .emoji(let emoji): Self.emoji(emoji)
        }
    }

    @MainActor private static var emojis: [String: NSImage] = [:]

    @MainActor
    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    }

    /// An emoji drawn once at the size of a symbol.
    @MainActor
    private static func emoji(_ emoji: String) -> NSImage {
        if let image = emojis[emoji] { return image }
        let text = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: 13)])
        let size = text.size()
        let image = NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)), flipped: false) { rect in
            text.draw(in: rect)
            return true
        }
        emojis[emoji] = image
        return image
    }
}
