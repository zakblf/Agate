import AppKit
import VaultKit

/// The open base's views on the right of the toolbar, on one Liquid Glass
/// bar as the tabs: each view is its icon and its name, the open one on a
/// lighter capsule, so one click changes the view. The others are their
/// icons alone when the names would take too much of the window, or when
/// the base's options say so. A right click on
/// a view renames, moves or deletes it; Options › Views lists them all,
/// and adds one. On Recent it holds the kinds of notes, and on Home the
/// collections, by their names alone.
///
/// When the toolbar is short of room, the tabs narrow first; then the
/// views that no longer fit leave the bar from its end for the menu of a
/// "…" that comes after them, the open one always staying. The collections
/// do from half the window, so a vault with many leaves the tabs theirs.
///
/// Changing the view moves one lighter capsule from the old view to the
/// new on a light spring, the bar and the views following with the same
/// spring; the old name fades out quickly and the new one fades in once
/// the capsule is on its way, as the view tabs on the iPhone.
@MainActor
final class ViewsToolbarView: NSView {
    /// A view shown by its icon alone.
    static let iconWidth: CGFloat = 36
    /// The open view's name is cut short past this width.
    static let longestName: CGFloat = 140
    static let gap: CGFloat = 2
    /// The spring everything moves on: `Theme.motion`, as the view tabs
    /// on the iPhone.
    static let response: CGFloat = Theme.motionResponse
    static let damping: CGFloat = Theme.motionDamping

    private let windowModel: WindowModel
    private var segments: [String: ViewSegment] = [:]
    private var content = Content()
    private var order: [WindowModel.ViewName] { content.views }
    private var openID: String? { content.open }
    /// The views the bar asks for the room of: all of them, or on Home the
    /// collections that fit in their share of the window.
    private var kept: [WindowModel.ViewName] = []
    /// Whether every view says its name, not the open one alone.
    private var showsNames = false
    private var resizeObserver: NSObjectProtocol?
    /// The most of the window's width the names take: past it, the tabs
    /// would have too little.
    private static let namesShare: CGFloat = 0.3
    /// The most of it the collections take.
    private static let homeShare: CGFloat = 0.45

    /// What the bar holds, on this page of the window.
    private struct Content: Equatable {
        var views: [WindowModel.ViewName] = []
        var open: String?
        var isHome = false
        /// The open one alone, the others in the menu, as Home's options say.
        var isMenu = false
    }

    /// Stands for the views that don't fit, whose menu it opens.
    private static let moreID = "\u{0}more"
    private var hoveredID: String?
    private var tracking: NSTrackingArea?
    private var narrowest: NSLayoutConstraint!
    private var widest: NSLayoutConstraint!
    private var ideal: NSLayoutConstraint!

    /// The lighter capsule under the open view, one for the bar, so it
    /// slides from view to view.
    private let chosen = ChosenCapsule()
    /// Where each view is on its way to, and its width.
    private var xs: [String: Motion] = [:]
    private var widths: [String: Motion] = [:]
    /// How much of each view's name shows, from 0 to 1.
    private var names: [String: Fade] = [:]
    private var capsuleLeft = Motion(0)
    private var capsuleRight = Motion(0)
    /// The bar's width with every view, on its way to it.
    private var barWidth = Motion(200)
    /// The bar's width with the open view alone.
    private var leastWidth: CGFloat = 100
    /// Ticks while something moves.
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?

    init(window: WindowModel) {
        windowModel = window
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: TabsToolbarView.tabHeight))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(String(localized: "Views"))
        // As the tabs: as wide as the views at their width, narrower when
        // the room runs out. The ideal holds a little more than the tabs'
        // own, so the tabs give way first.
        widest = widthAnchor.constraint(lessThanOrEqualToConstant: 200)
        narrowest = widthAnchor.constraint(greaterThanOrEqualToConstant: 100)
        ideal = widthAnchor.constraint(equalToConstant: 200)
        ideal.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.fittingSizeCompression.rawValue - 1)
        NSLayoutConstraint.activate([widest, narrowest, ideal, heightAnchor.constraint(equalToConstant: TabsToolbarView.tabHeight)])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        chosen.isHidden = true
        addSubview(chosen)
        update()
        // Read once AppKit is done making the item, so the window is
        // followed here alone.
        Task { [weak self] in self?.follow() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    // MARK: Following the window

    private func follow() {
        let state = withObservationTracking {
            _ = windowModel.showsViewNames
            return current
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
        show(state, animated: window?.isVisible == true)
    }

    /// Shows the views at once, as the window first shows.
    func update() {
        show(current, animated: false)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { settle() }
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        resizeObserver = window.map { window in
            NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refit() }
            }
        }
        refit()
    }

    /// Names come or leave as the window grows or narrows.
    private func refit() {
        guard !order.isEmpty, namesFit != showsNames || viewsToKeep() != kept else { return }
        updateWidths(animated: false)
        place(animated: false)
        settle()
    }

    private var current: Content {
        if windowModel.isHome {
            let app = windowModel.app
            let filters = app.homeFilters
            let picked = filters.contains(windowModel.homeFilter) ? windowModel.homeFilter : .all
            return Content(
                views: filters.map { WindowModel.ViewName(id: $0.id, name: $0.title, icon: nil) }, open: picked.id,
                isHome: true, isMenu: app.homePrefs.collectionTabs == .menu)
        }
        if windowModel.selectedBaseID == nil {
            return Content(views: WindowModel.recentKinds, open: windowModel.recentKind.rawValue)
        }
        let views = windowModel.viewNames
        let open = views.contains { $0.id == windowModel.openViewID } ? windowModel.openViewID : views.first?.id
        return Content(views: views, open: open)
    }

    private func show(_ state: Content, animated wanted: Bool) {
        guard state != content || namesFit != showsNames else { return }
        let animated = wanted && window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content = state
        setAccessibilityLabel(state.isHome ? String(localized: "Collections") : String(localized: "Views"))
        let more = WindowModel.ViewName(
            id: Self.moreID, name: String(localized: "More"), icon: .symbol(state.isMenu ? "chevron.down" : "ellipsis"))
        let ids = Set(state.views.map(\.id) + [more.id])
        for view in state.views + [more] {
            let segment: ViewSegment
            if let shown = segments[view.id] {
                segment = shown
            } else {
                segment = ViewSegment()
                segments[view.id] = segment
                addSubview(segment)
            }
            segment.content = view
        }
        for (id, segment) in segments where !ids.contains(id) {
            segment.removeFromSuperview()
            segments[id] = nil
        }
        if let hoveredID, !ids.contains(hoveredID) { self.hoveredID = nil }
        for (id, segment) in segments {
            segment.isOpen = id == openID
            segment.isHovered = id == hoveredID
        }
        updateWidths(animated: animated)
        place(animated: animated)
        if animated { startMoving() } else { settle() }
    }

    // MARK: Where each view goes

    private func width(of view: WindowModel.ViewName) -> CGFloat {
        showsNames || view.id == openID ? (segments[view.id]?.openWidth ?? Self.iconWidth) : Self.iconWidth
    }

    /// The width of these views side by side, with the "…" after them if
    /// they are not all.
    private func width(of views: [WindowModel.ViewName]) -> CGFloat {
        let widths = views.map(width(of:)) + (views.count < order.count ? [Self.iconWidth] : [])
        return widths.reduce(0, +) + CGFloat(max(widths.count - 1, 0)) * Self.gap
    }

    /// The views that fit in a width, in order: the others leave from the
    /// end, but the open one.
    private func fitting(_ room: CGFloat) -> [WindowModel.ViewName] {
        var shown = order
        while width(of: shown) > room, let last = shown.lastIndex(where: { $0.id != openID }) { shown.remove(at: last) }
        return shown
    }

    private func viewsToKeep() -> [WindowModel.ViewName] {
        if content.isMenu { return order.filter { $0.id == openID } }
        guard content.isHome, let window else { return order }
        return fitting(window.frame.width * Self.homeShare - TabsToolbarView.inset * 2)
    }

    /// Whether every view can say its name. A collection has nothing else.
    private var namesFit: Bool {
        if content.isHome { return true }
        guard windowModel.showsViewNames, let window else { return false }
        let views = order.map { segments[$0.id]?.openWidth ?? Self.iconWidth }.reduce(0, +)
        let full = TabsToolbarView.inset * 2 + views + CGFloat(max(order.count - 1, 0)) * Self.gap
        return full <= window.frame.width * Self.namesShare
    }

    /// The bar's width with every view, and with the open one alone.
    private func updateWidths(animated: Bool) {
        showsNames = namesFit
        kept = viewsToKeep()
        let inset = TabsToolbarView.inset
        let full = inset * 2 + width(of: kept)
        leastWidth = inset * 2 + width(of: order.filter { $0.id == openID })
        if animated { barWidth.target = full } else { barWidth.jump(to: full) }
        applyWidths()
    }

    /// The width asked of AppKit, as the bar grows or narrows: it never
    /// asks for less than the open view, nor more than where it is on its
    /// way.
    private func applyWidths() {
        // In whole pixels: AppKit lays the toolbar out again for each
        // change, and a part of a pixel shows nothing.
        let scale = window?.backingScaleFactor ?? 2
        let width = (barWidth.value * scale).rounded() / scale
        let least = min(leastWidth, width)
        if widest.constant != width { widest.constant = width }
        if ideal.constant != width { ideal.constant = width }
        if narrowest.constant != least { narrowest.constant = least }
    }

    /// The views in the bar at its width.
    private func shownViews() -> [WindowModel.ViewName] {
        // Given all it asks for, it shows all it kept, even while it grows
        // to them.
        guard !content.isMenu, bounds.width + 0.5 < ideal.constant else { return kept }
        return fitting(bounds.width - TabsToolbarView.inset * 2)
    }

    override func layout() {
        super.layout()
        // While the views move, the bar following them lays out at each
        // tick: they keep going where they go.
        place(animated: link != nil)
    }

    /// Where each view goes, the open one wide enough for its name and the
    /// others aside, and the capsule under it: there at once, or on the
    /// way when `animated`.
    private func place(animated: Bool) {
        var shown = shownViews()
        if shown.count < order.count, let more = segments[Self.moreID]?.content { shown.append(more) }
        let shownIDs = Set(shown.map(\.id))
        var x = TabsToolbarView.inset
        for view in shown {
            guard let segment = segments[view.id] else { continue }
            let width = view.id == Self.moreID ? Self.iconWidth : width(of: view)
            // A view coming back into the bar starts where it goes.
            if animated, !segment.isHidden, xs[view.id] != nil {
                xs[view.id]?.target = x
                widths[view.id]?.target = width
            } else {
                xs[view.id] = Motion(x)
                widths[view.id] = Motion(width)
            }
            segment.isHidden = false
            if view.id == openID {
                if animated, !chosen.isHidden {
                    capsuleLeft.target = x
                    capsuleRight.target = x + width
                } else {
                    capsuleLeft.jump(to: x)
                    capsuleRight.jump(to: x + width)
                }
            }
            x += width + Self.gap
        }
        for (id, segment) in segments where !shownIDs.contains(id) {
            segment.isHidden = true
            segment.frame = .zero
            xs[id] = nil
            widths[id] = nil
        }
        for id in segments.keys {
            let shows: CGFloat = id != Self.moreID && (showsNames || id == openID) ? 1 : 0
            if animated, names[id] != nil { names[id]?.show(shows) } else { names[id] = Fade(shows) }
        }
        for id in names.keys where segments[id] == nil { names[id] = nil }
        chosen.isHidden = openID.map { !shownIDs.contains($0) } ?? true
        apply()
    }

    /// Each view, its name and the capsule where they are now.
    private func apply() {
        let side = TabsToolbarView.tabHeight
        for (id, segment) in segments where !segment.isHidden {
            guard let x = xs[id]?.value, let width = widths[id]?.value else { continue }
            let frame = NSRect(x: x, y: 0, width: max(width, 0), height: side)
            if segment.frame != frame { segment.frame = frame }
            segment.nameShown = names[id]?.shown ?? 0
        }
        let capsule = NSRect(x: capsuleLeft.value, y: 0, width: max(capsuleRight.value - capsuleLeft.value, 0), height: side)
        if chosen.frame != capsule { chosen.frame = capsule }
    }

    // MARK: Moving

    private func startMoving() {
        guard link == nil else { return }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTick = nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let elapsed = CGFloat(min(max(now - (lastTick ?? now - 1.0 / 120), 0), 1.0 / 20))
        lastTick = now
        let response = Self.response, damping = Self.damping
        for id in Array(xs.keys) { xs[id]?.step(elapsed, response: response, damping: damping) }
        for id in Array(widths.keys) { widths[id]?.step(elapsed, response: response, damping: damping) }
        for id in Array(names.keys) { names[id]?.step(elapsed) }
        capsuleLeft.step(elapsed, response: response, damping: damping)
        capsuleRight.step(elapsed, response: response, damping: damping)
        barWidth.step(elapsed, response: response, damping: damping)
        applyWidths()
        apply()
        let resting = xs.values.allSatisfy(\.isResting) && widths.values.allSatisfy(\.isResting)
            && names.values.allSatisfy(\.isResting) && capsuleLeft.isResting && capsuleRight.isResting && barWidth.isResting
        if resting { stopMoving() }
    }

    private func stopMoving() {
        link?.invalidate()
        link = nil
        lastTick = nil
    }

    /// Everything where it goes, at once.
    private func settle() {
        stopMoving()
        for id in Array(xs.keys) { xs[id]?.finish() }
        for id in Array(widths.keys) { widths[id]?.finish() }
        for id in Array(names.keys) { names[id]?.finish() }
        capsuleLeft.finish()
        capsuleRight.finish()
        barWidth.finish()
        applyWidths()
        apply()
    }

    private func view(at point: NSPoint) -> WindowModel.ViewName? {
        segments.values.first { !$0.isHidden && $0.frame.contains(point) }?.content
    }

    // MARK: The pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // `.inVisibleRect` follows the bar as it grows and narrows: the
        // area is made once, not again at each frame of a move.
        if let tracking, trackingAreas.contains(tracking) { return }
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        hover(view(at: convert(event.locationInWindow, from: nil))?.id)
    }

    override func mouseEntered(with event: NSEvent) {
        hover(view(at: convert(event.locationInWindow, from: nil))?.id)
    }

    override func mouseExited(with event: NSEvent) {
        hover(nil)
    }

    private func hover(_ id: String?) {
        guard id != hoveredID else { return }
        hoveredID = id
        for (viewID, segment) in segments { segment.isHovered = viewID == id }
    }

    /// A click opens the view at once.
    override func mouseDown(with event: NSEvent) {
        guard let view = view(at: convert(event.locationInWindow, from: nil)), let segment = segments[view.id] else {
            return super.mouseDown(with: event)
        }
        segment.isPressed = true
        if view.id == Self.moreID || content.isMenu {
            openMore()
            segment.isPressed = false
            return
        }
        pick(view.id)
        _ = window?.nextEvent(matching: .leftMouseUp)
        segment.isPressed = false
    }

    fileprivate func pick(_ id: String) {
        if id == Self.moreID { return openMore() }
        guard id != openID else { return }
        if content.isHome {
            windowModel.homeFilter = windowModel.app.homeFilters.first { $0.id == id } ?? .all
            return
        }
        if windowModel.selectedBaseID == nil {
            windowModel.recentKind = RecentKind(rawValue: id) ?? .all
            return
        }
        windowModel.selectView(id)
    }

    /// The views that are not in the bar, or as a menu all of them, the
    /// open one checked; on Home, a new collection too.
    private func openMore() {
        let shown = content.isMenu ? [] : Set(shownViews().map(\.id))
        var entries: [MenuEntry] = []
        for view in order where !shown.contains(view.id) {
            let icon = view.icon ?? filter(view.id).map { IconChoice.symbol($0.symbol) }
            entries.append(MenuEntry(
                title: view.name, icon: icon.map { MenuEntry.Icon($0) },
                kind: .action { [weak self] in self?.pick(view.id) }, isOn: content.isMenu ? view.id == openID : nil))
        }
        if content.isHome {
            entries.append(.divider)
            entries.append(.action(String(localized: "New Collection…"), "rectangle.stack.badge.plus") { [weak self] in
                self?.windowModel.sheet = .name(.newCategory)
            })
        }
        let edge = (content.isMenu ? nil : segments[Self.moreID]?.frame.minX) ?? TabsToolbarView.inset
        MenuBuilder.menu(entries).popUp(positioning: nil, at: NSPoint(x: edge, y: -8), in: self)
    }

    private func filter(_ id: String) -> HomeFilter? {
        content.isHome ? windowModel.app.homeFilters.first { $0.id == id } : nil
    }

    /// A right click renames, duplicates, moves or deletes the view, or
    /// has a collection's menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        if let id = view(at: convert(event.locationInWindow, from: nil))?.id, case .collection(let name) = filter(id) {
            return MenuBuilder.menu(windowModel.app.collectionMenu(for: name))
        }
        guard windowModel.selectedBaseID != nil, let name = view(at: convert(event.locationInWindow, from: nil)),
              let views = windowModel.selectedBase?.config?.views,
              let view = views.first(where: { $0.id == name.id })
        else { return nil }
        return MenuBuilder.menu(windowModel.app.viewMenu(for: view, views: views))
    }
}

/// One view of the bar: its icon, and its name when it shows,
/// over the bar's lighter capsule; under the pointer, on a fainter one.
@MainActor
private final class ViewSegment: NSView {
    var content: WindowModel.ViewName? {
        didSet {
            guard content != oldValue, let content else { return }
            title.stringValue = content.name
            measureName()
            icon.image = content.icon.flatMap { TabIcon.image($0) }
            toolTip = content.name
            setAccessibilityLabel(content.name)
            restyle()
            needsLayout = true
        }
    }
    var isOpen = false { didSet { if isOpen != oldValue { restyle() } } }
    var isHovered = false { didSet { if isHovered != oldValue { restyle() } } }
    var isPressed = false { didSet { if isPressed != oldValue { restyle() } } }
    /// How much of the name shows, from 0 to 1: it fades in from a little
    /// to the left.
    var nameShown: CGFloat = 0 {
        didSet {
            guard nameShown != oldValue else { return }
            title.alphaValue = nameShown
            title.isHidden = nameShown <= 0
            needsLayout = true
        }
    }

    private let capsule = CALayer()
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private static let iconSide: CGFloat = 16
    private static let spacing: CGFloat = 6
    private static let leading: CGFloat = 10
    private static let trailing: CGFloat = 12
    /// How far left the name starts as it fades in.
    private static let nameShift: CGFloat = 5
    private static let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        // The name is cut at the view's edge as it grows or narrows.
        layer?.masksToBounds = true
        capsule.cornerCurve = .continuous
        layer?.addSublayer(capsule)
        icon.imageScaling = .scaleProportionallyDown
        title.font = Self.font
        title.textColor = .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.cell?.truncatesLastVisibleLine = true
        title.alphaValue = 0
        title.isHidden = true
        addSubview(icon)
        addSubview(title)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Clicks go to the bar.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityPerformPress() -> Bool {
        guard let id = content?.id else { return false }
        (superview as? ViewsToolbarView)?.pick(id)
        return true
    }

    /// The name's width, cut short past `ViewsToolbarView.longestName`,
    /// and its height: measured once per name, not at each frame the
    /// views move.
    private var nameWidth: CGFloat = 0
    private var nameHeight: CGFloat = 0

    private func measureName() {
        let name = ceil((title.stringValue as NSString).size(withAttributes: [.font: Self.font]).width) + 4
        nameWidth = min(name, ViewsToolbarView.longestName)
        nameHeight = ceil(title.intrinsicContentSize.height)
    }

    /// The open view's width: its icon, if it has one, and its name.
    var openWidth: CGFloat { nameStart + nameWidth + Self.trailing }

    private var nameStart: CGFloat {
        content?.icon == nil ? Self.trailing : Self.leading + Self.iconSide + Self.spacing
    }

    /// The icon where it is in a view of its icon alone, the name after it
    /// at its own width, so it does not shorten as the view grows.
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsule.frame = bounds
        capsule.cornerRadius = bounds.height / 2
        CATransaction.commit()
        let side = Self.iconSide
        let x = floor((ViewsToolbarView.iconWidth - side) / 2)
        icon.frame = NSRect(x: x, y: floor((bounds.height - side) / 2), width: side, height: side)
        let height = nameHeight
        title.frame = NSRect(
            x: nameStart - Self.nameShift * (1 - nameShown), y: floor((bounds.height - height) / 2),
            width: nameWidth, height: height)
    }

    private func restyle() {
        let color: NSColor = isOpen || isHovered ? .labelColor : .secondaryLabelColor
        icon.contentTintColor = color
        title.textColor = color
        setAccessibilityValue(isOpen)
        updateCapsule()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateCapsule()
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { updateCapsule() }

    /// Another view than the open one under the pointer, on a faint
    /// capsule; the open one is on the bar's lighter capsule.
    private func updateCapsule() {
        let appearance = effectiveAppearance
        let fill: NSColor
        if isOpen {
            fill = .clear
        } else if isPressed {
            fill = appearance.resolved(Palette.pressed)
        } else if isHovered {
            fill = appearance.resolved(Palette.hover)
        } else {
            fill = .clear
        }
        capsule.backgroundColor = fill.cgColor
    }
}

/// Under the open view: a capsule a little lighter than the bar, as the
/// tab in front, which slides from view to view.
@MainActor
private final class ChosenCapsule: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = bounds.height / 2
        CATransaction.commit()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = newSize.height / 2
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// Drawn again when Boring Mode or the accent changes
    /// (`AccentChoice.redrawWindows`): the capsule takes the new white.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        guard let layer else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let fill = isDark ? NSColor(white: 1, alpha: 0.15) : PageTint.drawnChosenWhite
        layer.backgroundColor = fill.cgColor
        layer.shadowColor = NSColor.black.cgColor
        // Stands out by its shadow and a fine edge, as `ChosenPill`.
        layer.shadowOpacity = isDark ? 0.3 : 0.16
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: -1)
        layer.borderWidth = 0.5
        layer.borderColor = (isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.06)).cgColor
    }
}

/// A number that follows its target on a spring, keeping its speed when
/// the target changes on the way.
private struct Motion {
    var value: CGFloat
    var target: CGFloat
    private var velocity: CGFloat = 0

    init(_ value: CGFloat) {
        self.value = value
        target = value
    }

    var isResting: Bool { value == target && velocity == 0 }

    mutating func jump(to value: CGFloat) {
        self.value = value
        target = value
        velocity = 0
    }

    mutating func finish() { jump(to: target) }

    /// `response` is the spring's period in seconds; `damping` is 1 for no
    /// bounce, less for some.
    mutating func step(_ elapsed: CGFloat, response: CGFloat, damping: CGFloat) {
        guard !isResting else { return }
        let stiffness = pow(2 * .pi / response, 2)
        let friction = 4 * .pi * damping / response
        var left = elapsed
        while left > 0 {
            let step = min(left, 1.0 / 480)
            velocity += (-stiffness * (value - target) - friction * velocity) * step
            value += velocity * step
            left -= step
        }
        // Within a quarter of a point and nearly still: the last frames
        // would move nothing a screen shows, but keep the main thread
        // busy laying the bar out.
        if abs(value - target) < 0.25, abs(velocity) < 2 { jump(to: target) }
    }
}

/// A name fading in or out: out quickly, in a little later and slower,
/// once the capsule is on its way.
private struct Fade {
    private var progress: CGFloat
    private var target: CGFloat
    private var delay: CGFloat = 0
    private static let fadeIn: CGFloat = 0.22
    private static let fadeOut: CGFloat = 0.09
    private static let delayIn: CGFloat = 0.07

    init(_ shown: CGFloat) {
        progress = shown
        target = shown
    }

    var isResting: Bool { progress == target && delay <= 0 }

    /// Eased in and out.
    var shown: CGFloat { progress * progress * (3 - 2 * progress) }

    mutating func show(_ shown: CGFloat) {
        guard shown != target else { return }
        target = shown
        delay = shown > progress ? Self.delayIn : 0
    }

    mutating func finish() {
        progress = target
        delay = 0
    }

    mutating func step(_ elapsed: CGFloat) {
        guard !isResting else { return }
        var elapsed = elapsed
        if delay > 0 {
            let waited = min(delay, elapsed)
            delay -= waited
            elapsed -= waited
        }
        if target > progress {
            progress = min(target, progress + elapsed / Self.fadeIn)
        } else {
            progress = max(target, progress - elapsed / Self.fadeOut)
        }
    }
}
