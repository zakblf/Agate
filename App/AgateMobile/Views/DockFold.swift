import SwiftUI

/// What the bar holds.
enum DockItem: String, CaseIterable {
    case home, tabs, chat, search

    /// Those on the bar now: no chat while AI is off.
    @MainActor static var shown: [DockItem] {
        AISettings.shared.isOn ? allCases : allCases.filter { $0 != .chat }
    }

    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .tabs: String(localized: "Tabs")
        case .search: String(localized: "Search")
        case .chat: String(localized: "Chat")
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .tabs: "square.on.square"
        case .search: "magnifyingglass"
        case .chat: "sparkles"
        }
    }

    /// Filled where it is, as in iOS's bars.
    var litSymbol: String {
        switch self {
        case .home: "house.fill"
        case .tabs: "square.fill.on.square.fill"
        case .search, .chat: symbol
        }
    }

    /// Where the one left while the bar is folded is saved, picked in
    /// Settings › Appearance.
    static let foldedKey = "foldedBarButton"

    /// Itself, or Home in the chat's place while AI is off.
    @MainActor var orHome: DockItem { Self.shown.contains(self) ? self : .home }
}

/// The bar folds to one button and the + as a page scrolls down, and opens
/// as it scrolls up or comes to its top. It follows the scroll view last
/// touched, whatever draws it: a page, a list, the board or the editor.
@MainActor
@Observable
final class DockFold {
    private(set) var isFolded = false
    /// How far the page last scrolled has left its top, from 0 to 1 over the
    /// first `riseWay`: a base's views rise by as much.
    private(set) var rise: CGFloat = 0
    @ObservationIgnored private weak var scroll: UIScrollView?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    /// Where the scroll last turned back: it takes a little way from there
    /// to fold the bar, or to open it.
    @ObservationIgnored private var turn = CGFloat.infinity
    /// The space the bars over the page take, and when the bar last folded
    /// or opened.
    @ObservationIgnored private var top: CGFloat = 0
    @ObservationIgnored private var changed = ContinuousClock.now

    private static let way: CGFloat = 24
    /// Not before the page has left its top.
    private static let start: CGFloat = 60
    /// A page that goes less far than this does not scroll, for the bars.
    private static let reach: CGFloat = 32
    private static let riseWay: CGFloat = 56
    /// The bars' own motion, during which the page's place says nothing.
    private static let settling = Duration.milliseconds(500)

    /// Another page, or something over it: the bar opens, until a finger
    /// scrolls again.
    func open() {
        observation = nil
        scroll = nil
        set(false)
    }

    /// Another view has come in the place of the one scrolled: it starts at
    /// its top, just under the views when they had risen, rather than bring
    /// the name back and move the tab from under the finger. On a board,
    /// whose columns scroll, and on a view too short to scroll, the name
    /// comes back.
    func startOver(keepsRise: Bool, page: () -> UIView?) async {
        observation = nil
        scroll = nil
        // Over a few frames, as it is laid out.
        for _ in 0..<5 {
            if let page = page() {
                page.layoutIfNeeded()
                if let found = Self.main(in: page) {
                    guard !found.isTracking else { return }
                    let span = Self.span(of: found)
                    let y = keepsRise && span.length >= Self.riseWay ? Self.riseWay : 0
                    found.setContentOffset(CGPoint(x: -found.adjustedContentInset.left, y: span.top + y), animated: false)
                    follow(found)
                    if y == 0 { set(false) }
                }
            }
            try? await Task.sleep(for: .milliseconds(30))
            // A finger is on it since, or it has given way to another.
            if Task.isCancelled || scroll?.isTracking == true { return }
        }
        // Nothing to scroll.
        if scroll == nil {
            rise = 0
            set(false)
        }
    }

    /// The page's scroll view: the last laid out, as tall as most of it.
    private static func main(in page: UIView) -> UIScrollView? {
        func search(_ view: UIView) -> UIScrollView? {
            guard !view.isHidden, view.alpha > 0.01 else { return nil }
            if let scroll = view as? UIScrollView, scroll.bounds.height > page.bounds.height * 0.6,
               span(of: scroll).length > reach { return scroll }
            return view.subviews.reversed().lazy.compactMap(search).first
        }
        return search(page)
    }

    /// Follows the scroll view a finger is on, the nearest that goes down.
    fileprivate func follow(from view: UIView?) {
        var view = view
        while let current = view {
            if let found = current as? UIScrollView, Self.span(of: found).length > Self.reach {
                follow(found)
                return
            }
            view = current.superview
        }
    }

    private func follow(_ found: UIScrollView) {
        guard found !== scroll else { return }
        scroll = found
        turn = isFolded ? -.infinity : .infinity
        top = Self.span(of: found).top
        noteRise(at: found.contentOffset.y - top, of: Self.span(of: found).length)
        observation = found.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
            MainActor.assumeIsolated { self?.moved(scroll) }
        }
    }

    private func moved(_ scroll: UIScrollView) {
        let span = Self.span(of: scroll)
        // Within the page, a bounce past its ends left out.
        let y = min(max(scroll.contentOffset.y - span.top, 0), span.length)
        noteRise(at: y, of: span.length)
        // What leaves the page as the bar folds may move it as far as a
        // finger would: read as one, it would open the bar, and what came back
        // fold it again, without end.
        guard isFolded && y < 1 || span.top == top && .now - changed > Self.settling else {
            top = span.top
            turn = y
            return
        }
        turn = isFolded ? max(turn, y) : min(turn, y)
        if isFolded {
            guard turn - y > Self.way || y < 1 else { return }
        } else {
            // By a finger only: writing scrolls the page too. A page that
            // barely scrolls keeps the bar as it is.
            guard y - turn > Self.way, y > Self.start, span.length > Self.start + Self.way, scroll.isTracking || scroll.isDecelerating,
                  !UIAccessibility.isVoiceOverRunning else { return }
        }
        set(!isFolded)
        turn = y
    }

    /// Said only as it changes: past the first points, a scroll tells nothing.
    private func noteRise(at y: CGFloat, of length: CGFloat) {
        let new = min(max(y / min(Self.riseWay, max(length, 1)), 0), 1)
        if new != rise { rise = new }
    }

    /// A page let go between the two goes on to the nearest. False once it
    /// has none to follow.
    func settleRise() -> Bool {
        guard let scroll, rise > 0, rise < 1 else { return false }
        guard !scroll.isTracking, !scroll.isDecelerating else { return true }
        let span = Self.span(of: scroll)
        let y = rise < 0.5 ? 0 : min(Self.riseWay, span.length)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: span.top + y), animated: true)
        return true
    }

    private func set(_ isFolded: Bool) {
        guard self.isFolded != isFolded else { return }
        changed = .now
        withAnimation(Theme.motion) { self.isFolded = isFolded }
    }

    private static func span(of scroll: UIScrollView) -> (top: CGFloat, length: CGFloat) {
        let inset = scroll.adjustedContentInset
        return (-inset.top, max(0, scroll.contentSize.height + inset.top + inset.bottom - scroll.bounds.height))
    }
}

/// Tells the bar which scroll view each touch lands in, without taking
/// part in it. What is over the pages in a sheet is out of its reach.
struct ScrollWatch: UIViewRepresentable {
    let fold: DockFold
    let isOn: Bool

    func makeUIView(context: Context) -> Watcher { Watcher(fold: fold) }

    func updateUIView(_ view: Watcher, context: Context) { view.isOn = isOn }

    static func dismantleUIView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: UIView, UIGestureRecognizerDelegate {
        var isOn = false
        private let fold: DockFold
        private let touches = UITapGestureRecognizer()

        init(fold: DockFold) {
            self.fold = fold
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            touches.delegate = self
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            stop()
            window?.rootViewController?.view.addGestureRecognizer(touches)
        }

        func stop() { touches.view?.removeGestureRecognizer(touches) }

        /// Asked for each touch, and never takes one.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if isOn { fold.follow(from: touch.view) }
            return false
        }
    }
}
