import AppKit
import SwiftUI
import VaultKit

/// The open base's views on the right of the toolbar, as the tabs: each view
/// is its icon and its name, the open one on a gray capsule, so one
/// click changes the view, and a + adds one. The others are their icons alone when the base's
/// options say so. A right click on a view renames, moves or deletes it;
/// Options › Views lists them all. On Recent it holds the kinds
/// of notes, and on Home the collections, by their names alone.
///
/// Short of room for all of them, a pull-down button takes its place
/// (`ViewsItems`); under Scroll, they stay tabs, take all the room there is
/// and scroll sideways past it, with the + fixed at the end.
///
/// Changing the view slides the capsule to the new one on `Theme.motion`, as
/// the view tabs on the iPhone.
@MainActor
final class ViewsToolbarView: SegmentBar {
    private static let gap: CGFloat = 2

    private let windowModel: WindowModel
    private var segments: [String: BarSegment] = [:]
    private(set) var content = Content()
    /// Told of what the bar holds, once it is laid out.
    var changed: ((Content) -> Void)?
    /// The bar's width with every view.
    private(set) var fullWidth: CGFloat = 200
    /// The widest the bar gets when its views scroll sideways; nil for its
    /// full width.
    private var widthLimit: CGFloat?
    /// The views side by side, without the bar's insets or the +.
    private var segmentsWidth: CGFloat = 0
    /// True while `show` is laying out and asking `ViewsItems` for a limit.
    private var isUpdating = false
    private var room: NSLayoutConstraint!
    private let documentView = ViewsDocumentView()
    private let scrollView: ViewsScrollView
    /// The capsule under the open view, one for the bar, so it slides from
    /// view to view.
    private let chosen = ChosenCapsule()
    private let plus = HoverButton(symbol: "plus", label: String(localized: "New View"))

    /// What the bar holds, on this page of the window.
    struct Content: Equatable {
        /// Home, Recent, or the base's id.
        var page = ""
        var views: [BarItem] = []
        var open: String?
        var isHome = false
        /// Whether every view says its name, not the open one alone.
        var showsNames = true
        /// As a pull-down button, as the options say.
        var isMenu = false
        /// Whether the views scroll sideways instead of becoming a menu.
        var scrolls = false
        /// Whether a view can be added.
        var isBase = false
        /// How many tabs share the toolbar with it.
        var tabs = 1
    }

    init(window: WindowModel) {
        windowModel = window
        scrollView = ViewsScrollView(document: documentView)
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: TabsToolbarView.tabHeight))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        setAccessibilityRole(.tabGroup)
        room = widthAnchor.constraint(equalToConstant: fullWidth)
        NSLayoutConstraint.activate([room, heightAnchor.constraint(equalToConstant: TabsToolbarView.tabHeight)])
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        documentView.addSubview(chosen)
        addSubview(scrollView)
        plus.toolTip = String(localized: "New View")
        plus.target = self
        plus.action = #selector(showNewViews)
        addSubview(plus)
        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView)
        update()
        // Read once AppKit is done making the item, so the window is
        // followed here alone.
        Task { [weak self] in
            if let self { follow(self, { $0.current }) { $0.show($1, animated: $0.window?.isVisible == true) } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Following the window

    /// Shows the views at once, as the window first shows.
    func update() {
        show(current, animated: false)
    }

    private var current: Content {
        var content = page
        content.tabs = windowModel.tabBar.count
        return content
    }

    private var page: Content {
        if windowModel.isHome {
            let app = windowModel.app
            let filters = app.homeFilters
            let picked = filters.contains(windowModel.homeFilter) ? windowModel.homeFilter : .all
            let style = app.homePrefs.collectionTabs
            return Content(
                page: "home", views: filters.map { BarItem(id: $0.id, name: $0.title, icon: .symbol($0.symbol)) }, open: picked.id,
                isHome: true, isMenu: style == .menu, scrolls: style == .scroll)
        }
        if windowModel.selectedBaseID == nil {
            return Content(page: "recent", views: WindowModel.recentKinds, open: windowModel.recentKind.rawValue)
        }
        let views = windowModel.viewNames
        let open = views.contains { $0.id == windowModel.openViewID } ? windowModel.openViewID : views.first?.id
        let style = windowModel.selectedBase?.config?.viewTabs ?? .auto
        return Content(
            page: windowModel.selectedBaseID ?? "", views: views, open: open, showsNames: style != .icons, isMenu: style == .menu,
            scrolls: style == .scroll, isBase: true)
    }

    private func show(_ state: Content, animated: Bool) {
        guard state != content else { return }
        let isSamePage = state.page == content.page
        let openChanged = state.open != content.open
        let wasScrolling = content.scrolls
        let wasShown = window?.isVisible == true && !isHiddenOrHasHiddenAncestor
        let oldOpenFrame = content.open.flatMap { segments[$0]?.frame }
        let before = shownWidth
        let oldScrollX = scrollView.contentView.bounds.origin.x
        content = state
        setAccessibilityLabel(state.isHome ? String(localized: "Collections") : String(localized: "Views"))
        let ids = Set(state.views.map(\.id))
        for (id, segment) in segments where !ids.contains(id) {
            segment.removeFromSuperview()
            segments[id] = nil
        }
        var added: [BarSegment] = []
        for view in state.views {
            let segment = segments[view.id] ?? {
                let made = BarSegment()
                made.press = { [weak self] in self?.pick(view.id) }
                segments[view.id] = made
                documentView.addSubview(made)
                added.append(made)
                return made
            }()
            // The collections all have the same: their names alone.
            segment.item = state.isHome ? BarItem(id: view.id, name: view.name, icon: nil) : view
            segment.isActive = view.id == state.open
        }
        let frames = layOut()
        isUpdating = true
        changed?(state)
        isUpdating = false
        applyWidth()
        let openFrame = state.open.flatMap { frames[$0] }
        // Another page's show at once, though some have the same id.
        guard animated, isSamePage, wasShown, !CardMotion.reducesMotion else {
            place(frames)
            let targetX = scrollOffset(
                revealing: openFrame, from: isSamePage && wasShown ? scrollView.contentView.bounds.origin.x : 0,
                visibleWidth: scrollView.bounds.width, contentWidth: segmentsWidth)
            scroll(to: targetX, animated: false)
            return
        }
        // The bar takes its new width at once, from its trailing edge: what
        // it holds starts from where it was, but a new view, there at once.
        let delta = shownWidth - before
        let scrollShift = scrollView.contentView.bounds.origin.x - oldScrollX
        if delta + scrollShift != 0 {
            for view in documentView.subviews { view.frame.origin.x += delta + scrollShift }
        }
        if delta != 0 { plus.frame.origin.x += delta }
        for segment in added { segment.frame = segment.item.flatMap { frames[$0.id] } ?? .zero }
        let shouldReveal = openChanged || shownWidth < before || !wasScrolling || openFrame != oldOpenFrame
        let targetX = scrollOffset(
            revealing: shouldReveal ? openFrame : nil, from: scrollView.contentView.bounds.origin.x,
            visibleWidth: scrollView.bounds.width, contentWidth: segmentsWidth)
        let clip = scrollView.contentView
        NSAnimationContext.animate(Theme.motion) {
            place(frames)
            for segment in segments.values { segment.layoutSubtreeIfNeeded() }
            if abs(clip.bounds.origin.x - targetX) > 0.5 {
                clip.setBoundsOrigin(NSPoint(x: targetX, y: 0))
            }
        }
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Where each view goes

    /// Caps the bar's width when its views scroll sideways, or lets it take
    /// its full width otherwise.
    func setWidthLimit(_ limit: CGFloat?) {
        guard limit != widthLimit else { return }
        let oldShown = shownWidth
        widthLimit = limit
        guard !isUpdating else { return }
        let newShown = shownWidth
        applyWidth()
        plus.frame = plusFrame
        let openFrame = content.open.flatMap { segments[$0]?.frame }
        let targetX = scrollOffset(
            revealing: newShown < oldShown ? openFrame : nil, from: scrollView.contentView.bounds.origin.x,
            visibleWidth: scrollView.bounds.width, contentWidth: segmentsWidth)
        let shouldAnimate = newShown < oldShown && window?.isVisible == true && !isHiddenOrHasHiddenAncestor
        scroll(to: targetX, animated: shouldAnimate)
        updateHover()
    }

    private var shownWidth: CGFloat {
        content.scrolls ? min(fullWidth, widthLimit ?? fullWidth) : fullWidth
    }

    private var trailingWidth: CGFloat {
        content.isBase ? (segmentsWidth > 0 ? Self.gap : 0) + TabsToolbarView.tabHeight : 0
    }

    private var scrollFrame: NSRect {
        let width = max(0, shownWidth - TabsToolbarView.inset * 2 - trailingWidth)
        return NSRect(x: TabsToolbarView.inset, y: 0, width: width, height: TabsToolbarView.tabHeight)
    }

    private var plusFrame: NSRect {
        let side = TabsToolbarView.tabHeight
        return NSRect(x: shownWidth - TabsToolbarView.inset - side, y: 0, width: side, height: side)
    }

    /// The views side by side, and the bar's width with all of them.
    private func layOut() -> [String: NSRect] {
        var frames: [String: NSRect] = [:]
        var x: CGFloat = 0
        for view in content.views {
            guard let segment = segments[view.id] else { continue }
            segment.showsTitle = content.showsNames || view.id == content.open
            frames[view.id] = NSRect(x: x, y: 0, width: segment.idealWidth, height: TabsToolbarView.tabHeight)
            x += segment.idealWidth + Self.gap
        }
        segmentsWidth = max(0, x - Self.gap)
        fullWidth = TabsToolbarView.inset * 2 + segmentsWidth + trailingWidth
        return frames
    }

    /// Fits the bar, the scroll view and its document to the width shown.
    private func applyWidth() {
        let width = shownWidth
        if room.constant != width { room.constant = width }
        var tiled = false
        let frame = scrollFrame
        if scrollView.frame != frame {
            scrollView.frame = frame
            tiled = true
        }
        let document = NSRect(x: 0, y: 0, width: segmentsWidth, height: TabsToolbarView.tabHeight)
        if documentView.frame != document {
            documentView.frame = document
            tiled = true
        }
        if tiled { scrollView.tile() }
        let overflows = scrollView.isOverflowing
        scrollView.horizontalScrollElasticity = overflows ? .allowed : .none
        scrollView.setAccessibilityElement(overflows)
        scrollView.updateFade()
    }

    /// The horizontal scroll offset that keeps `rect` in sight within
    /// `visibleWidth`, clamped to `contentWidth`.
    private func scrollOffset(revealing rect: NSRect?, from current: CGFloat, visibleWidth: CGFloat, contentWidth: CGFloat) -> CGFloat {
        let maxX = max(0, contentWidth - visibleWidth)
        guard maxX > 0.5 else { return 0 }
        var x = min(max(current, 0), maxX)
        if var rect {
            // Leave room for the edge fade on each side when it fits.
            let padded = rect.insetBy(dx: -ViewsScrollView.fadeWidth, dy: 0)
            if padded.width <= visibleWidth { rect = padded }
            if rect.minX < x || rect.width >= visibleWidth {
                x = rect.minX
            } else if rect.maxX > x + visibleWidth {
                x = rect.maxX - visibleWidth
            }
        }
        return min(max(x, 0), maxX)
    }

    private func scroll(to x: CGFloat, animated: Bool) {
        let clip = scrollView.contentView
        guard abs(clip.bounds.origin.x - x) > 0.5 else { return }
        let target = NSPoint(x: x, y: 0)
        if animated, !CardMotion.reducesMotion {
            NSAnimationContext.animate(Theme.motion) {
                clip.setBoundsOrigin(target)
            }
        } else {
            clip.scroll(to: target)
        }
        scrollView.reflectScrolledClipView(clip)
    }

    /// Each view in its place, the open one on the capsule.
    private func place(_ frames: [String: NSRect]) {
        for (id, frame) in frames { segments[id]?.frame = frame }
        chosen.isHidden = content.open == nil
        if let open = content.open.flatMap({ frames[$0] }) { chosen.frame = open }
        plus.isHidden = !content.isBase
        plus.frame = plusFrame
    }

    // MARK: The pointer

    override func segment(at point: NSPoint) -> BarSegment? {
        guard scrollView.frame.contains(point) else { return nil }
        let local = documentView.convert(point, from: self)
        return documentView.subviews.lazy.compactMap { $0 as? BarSegment }.first { $0.frame.contains(local) }
    }

    @objc private func clipViewScrolled(_ notification: Notification) {
        scrollView.updateFade()
        updateHover()
    }

    /// After a scroll, what is under the pointer is no longer the same.
    private func updateHover() {
        guard let window, window.isKeyWindow else { return hover(nil) }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover(visibleRect.contains(point) ? segment(at: point) : nil)
    }

    /// A click opens the view at once.
    override func mouseDown(with event: NSEvent) {
        guard let view = segment(under: event), let id = view.item?.id else { return super.mouseDown(with: event) }
        view.isPressed = true
        pick(id)
        _ = window?.nextEvent(matching: .leftMouseUp)
        view.isPressed = false
    }

    /// The layouts a new view can have, under the +.
    @objc private func showNewViews() {
        MenuBuilder.menu(newViews).popUp(positioning: nil, at: NSPoint(x: plus.frame.minX, y: bounds.maxY + 11), in: self)
    }

    var newViews: [MenuEntry] {
        ViewType.layouts.map { type in
            .action(type.defaultName, type.symbol) { [weak self] in self?.windowModel.app.addView(type) }
        }
    }

    func pick(_ id: String) {
        guard id != content.open else { return }
        if content.isHome {
            windowModel.homeFilter = windowModel.app.homeFilters.first { $0.id == id } ?? .all
        } else if windowModel.selectedBaseID == nil {
            windowModel.recentKind = RecentKind(rawValue: id) ?? .all
        } else {
            windowModel.selectView(id)
        }
    }

    /// A right click renames, duplicates, moves or deletes the view, or
    /// has a collection's menu.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let id = segment(under: event)?.item?.id else { return nil }
        let app = windowModel.app
        if content.isHome {
            guard case .collection(let name) = app.homeFilters.first(where: { $0.id == id }) else { return nil }
            return MenuBuilder.menu(app.collectionMenu(for: name))
        }
        guard let views = windowModel.selectedBase?.config?.views, let view = views.first(where: { $0.id == id }) else { return nil }
        return MenuBuilder.menu(app.viewMenu(for: view, views: views))
    }
}

/// The views' horizontal scroll view: clips its segments into a capsule,
/// fades an edge that still has views out of sight, leaves the wheel alone
/// when everything fits, and turns a mouse's notched vertical wheel into
/// sideways scroll when they overflow.
@MainActor
private final class ViewsScrollView: NSScrollView {
    /// Points moved per line of a mouse's notched wheel.
    private static let wheelStep: CGFloat = 24
    /// Width of the fade at an edge that still has views out of sight.
    static let fadeWidth: CGFloat = 18

    private struct FadeState: Equatable {
        var bounds: CGRect
        var leading: Bool
        var trailing: Bool
    }

    private var fadeMask: CAGradientLayer?
    private var fadeState: FadeState?

    init(document: NSView) {
        super.init(frame: .zero)
        let clip = ViewsClipView()
        clip.drawsBackground = false
        clip.postsBoundsChangedNotifications = true
        contentView = clip
        borderType = .noBorder
        drawsBackground = false
        hasHorizontalScroller = false
        hasVerticalScroller = false
        autohidesScrollers = true
        automaticallyAdjustsContentInsets = false
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
        horizontalLineScroll = Self.wheelStep
        documentView = document
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = TabsToolbarView.tabHeight / 2
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { false }

    var maxScrollX: CGFloat {
        max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
    }

    var isOverflowing: Bool { maxScrollX > 0.5 }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = TabsToolbarView.tabHeight / 2
        CATransaction.commit()
        updateFade()
    }

    /// Fades each edge that still has views out of sight, or clears the mask
    /// once everything fits.
    func updateFade() {
        guard let layer else { return }
        let width = bounds.width
        let maxX = maxScrollX
        let x = contentView.bounds.origin.x
        let leading = width > 0 && maxX > 0.5 && x > 0.5
        let trailing = width > 0 && maxX > 0.5 && maxX - x > 0.5
        let next = (leading || trailing) ? FadeState(bounds: bounds, leading: leading, trailing: trailing) : nil
        let maskMatches = next == nil ? layer.mask == nil : layer.mask === fadeMask
        guard next != fadeState || !maskMatches else { return }
        let previous = fadeState
        fadeState = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let next {
            let mask = fadeMask ?? {
                let gradient = CAGradientLayer()
                gradient.startPoint = CGPoint(x: 0, y: 0.5)
                gradient.endPoint = CGPoint(x: 1, y: 0.5)
                fadeMask = gradient
                return gradient
            }()
            if previous?.bounds != next.bounds {
                let stop = Double(min(Self.fadeWidth / next.bounds.width, 0.5))
                mask.frame = next.bounds
                mask.locations = [0, NSNumber(value: stop), NSNumber(value: 1 - stop), 1]
            }
            if previous?.leading != next.leading || previous?.trailing != next.trailing {
                let opaque = NSColor.black.cgColor
                let clear = NSColor.clear.cgColor
                mask.colors = [next.leading ? clear : opaque, opaque, opaque, next.trailing ? clear : opaque]
            }
            if layer.mask !== mask { layer.mask = mask }
        } else if layer.mask != nil {
            layer.mask = nil
        }
        CATransaction.commit()
    }

    override func scrollWheel(with event: NSEvent) {
        let maxX = maxScrollX
        guard maxX > 0.5 else {
            nextResponder?.scrollWheel(with: event)
            return
        }
        // A trackpad scrolls sideways on its own; a mouse's notched wheel
        // sends vertical deltas, which scroll sideways here.
        if !event.hasPreciseScrollingDeltas, event.scrollingDeltaX == 0, event.scrollingDeltaY != 0 {
            let x = min(max(contentView.bounds.origin.x - event.scrollingDeltaY * Self.wheelStep, 0), maxX)
            contentView.scroll(to: NSPoint(x: x, y: 0))
            reflectScrolledClipView(contentView)
            return
        }
        super.scrollWheel(with: event)
    }
}

/// Never drags the window from inside the toolbar's views bar.
@MainActor
private final class ViewsClipView: NSClipView {
    override var mouseDownCanMoveWindow: Bool { false }
}

/// Holds the views' segments and `chosen` capsule in flipped coordinates;
/// right clicks reach the bar's own menu.
@MainActor
private final class ViewsDocumentView: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func menu(for event: NSEvent) -> NSMenu? {
        enclosingScrollView?.superview?.menu(for: event)
    }
}
