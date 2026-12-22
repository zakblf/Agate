import AppKit
import SwiftUI
import VaultKit

/// The open view's notes. Every kind of view is drawn by AppKit, on a page
/// the window keeps for each base and view, and shown in one container: a
/// switch brings another page to the front in place, so SwiftUI builds and
/// tears down nothing, and the view being left is not worked out again.
///
/// The base and the view are read here, with their notes, rather than
/// given by the page around: when a click opens another base, SwiftUI
/// works out this body before that page's, and the page of the base left
/// was given the notes of the base opened, then reloaded twice. The open
/// note is not read here: the page follows it on its own, so opening
/// another note works none of this out again, such as a table's rows.
struct NotesView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    var body: some View {
        let _ = ChangeLog.isOn ? Self._printChanges() : ()
        if let base = window.pageBase {
            let view = window.currentView ?? .defaultList
            if let notes = notes(of: base, in: view) {
                NotesHost(model: model, window: window, base: base, viewID: view.id, notes: notes)
                    // Up under the toolbar: the container leaves it room.
                    .ignoresSafeArea(.container, edges: .top)
            } else {
                EmptyState(
                    systemImage: "rectangle.split.3x1",
                    message: String(localized: "A board needs a Select field."),
                    actionTitle: String(localized: "Edit Fields…")
                ) {
                    model.showOptions(.baseFields, of: base)
                }
            }
        }
    }

    /// What the open view shows, worked out for its kind; nil for a board
    /// with no Select field to group by.
    private func notes(of base: SidebarNode, in view: ViewConfig) -> NotesHost.Notes? {
        let config = base.config
        let fields = ShownFields.fields(for: view, config: config)
        let tagColors = model.vaultConfig.tagColors
        switch view.type {
        case .table:
            let items = window.visibleItems
            let groups = view.groupBy.map { window.visibleGroups(by: $0, includeEmptyOptions: false) }
            return .table(
                view: view, rows: TableLine.rows(items: items, groups: groups, showsTotals: view.showsTotals == true),
                items: items, tagColors: tagColors)
        case .list:
            return .list(ChecklistController.Content(
                baseID: base.id, view: view.drawn, config: config?.drawn, items: window.visibleItems, fields: fields,
                tagColors: tagColors, checkbox: view.layout == .checklist ? view.checkField(in: config) : nil))
        case .cards:
            // Grouped by a Select field, cards show in its columns, a board.
            if view.isBoard {
                guard let field = BoardController.groupField(for: view, config: config) else { return nil }
                return .board(BoardController.Content(
                    baseID: base.id, viewID: view.id, field: field,
                    groups: window.visibleGroups(by: field.id).filter { $0.value != nil || !$0.items.isEmpty },
                    fields: fields, tagColors: tagColors, cover: view.cover, coverAspect: view.coverAspect,
                    showsWholeCovers: view.coverFormat == .original,
                    cardWidth: view.cardWidth(default: BoardController.defaultCardWidth), showsContent: view.isContentShown,
                    fieldStyle: view.shownFieldStyle))
            }
            return .cards(CardsController.Content(
                baseID: base.id, view: view.drawn, items: window.visibleItems, groups: nil,
                fields: fields, tagColors: tagColors))
        }
    }
}

extension ViewConfig {
    /// The view as its notes are drawn: its name, icon and color show only in
    /// the toolbar and the menus, so renaming it redraws none of them.
    var drawn: ViewConfig {
        var view = self
        view.name = ""
        view.icon = nil
        view.color = nil
        return view
    }
}

extension BaseConfig {
    /// The settings as the notes are drawn with them, the views' names
    /// and icons left out.
    var drawn: BaseConfig {
        var config = self
        config.views = config.views.map(\.drawn)
        return config
    }
}

/// Shows the page of the open base and view, made the first time the
/// window shows them, and gives it what to show.
private struct NotesHost: NSViewRepresentable {
    enum Notes {
        case table(view: ViewConfig, rows: [TableLine], items: [BaseItem], tagColors: [String: String])
        case list(ChecklistController.Content)
        case cards(CardsController.Content)
        case board(BoardController.Content)
    }

    let model: AppModel
    let window: WindowModel
    let base: SidebarNode
    let viewID: String
    let notes: Notes

    func makeNSView(context: Context) -> NotesContainer {
        NotesContainer(pages: window.pages)
    }

    /// The space offered, taken whole: Auto Layout measured the page's
    /// rows, some 850 views, about 40 times as a base opened (H5 in
    /// docs/perf/HOTSPOTS.md).
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NotesContainer, context: Context) -> CGSize? {
        proposal.filled
    }

    func updateNSView(_ container: NotesContainer, context: Context) {
        func page<Page: NotesPage>(_ type: ViewLayout, _ make: () -> Page) -> Page {
            window.pages.page(for: NotesPages.Key(baseID: base.id, viewID: viewID, type: type), make: make)
        }
        let selectedItemID = window.pages.openItemID
        switch notes {
        case .table(let view, let rows, let items, let tagColors):
            let controller = page(.table) { TableController(model: model, window: window) }
            container.show(controller)
            // The notes the chat asks to change, lit until Apply or Discard.
            let proposed = Set(window.chat.pending.compactMap { $0.call.arguments["path"]?.string })
            controller.update(base: base, view: view, rows: rows, items: items, openItemID: selectedItemID,
                              tagColors: tagColors, proposedItemIDs: proposed)
        case .list(let content):
            let controller = page(.list) { ChecklistController(model: model, window: window) }
            container.show(controller)
            controller.update(content, base: base, selectedItemID: selectedItemID)
        case .cards(let content):
            let controller = page(.cards) { CardsController(model: model, window: window) }
            container.show(controller)
            controller.update(content, base: base, selectedItemID: selectedItemID)
        case .board(let content):
            let controller = page(.board) { BoardController(model: model, window: window) }
            // Its cards scroll in their columns, below the columns' names.
            container.show(controller, underToolbar: false)
            controller.update(content, base: base, selectedItemID: selectedItemID)
        }
        container.enterIfPending()
    }
}

/// The AppKit controller of one base's view, which the window keeps while
/// other views are shown.
@MainActor
protocol NotesPage: AnyObject {
    var scrollView: NSScrollView { get }
    /// Ends what is under way, such as an edit, a popover or the pointer's
    /// highlight, before another page takes this one's place.
    func pageWillHide()
    /// Catches up with what it let pass while hidden.
    func pageDidShow()
    /// Shows which note is open, at once when it changes, without the
    /// rest of what the page shows being worked out again.
    func openItemDidChange(_ id: String?)
    /// Follows its base renamed: the same base under another id, so the
    /// page keeps its scroll, its edit and its popover.
    func baseDidMove(to id: String)
}

extension NotesPage {
    func pageDidShow() {}
}

/// The pages of the views a window showed last. Coming back to a base or
/// a view shows its page as it was left, rows drawn and scrolled where
/// they were, and only what changed meanwhile is redrawn. Past `limit`,
/// the page of the same kind left longest ago shows the new view, its rows
/// reused, so the memory the pages take stays small.
@MainActor
final class NotesPages {
    struct Key: Hashable {
        let baseID: String
        let viewID: String
        let type: ViewLayout
    }

    private static let limit = 5
    /// The page shown last at the end.
    private var pages: [(key: Key, page: any NotesPage)] = []

    /// Whether the page shown last is on screen. On Home it stays in the
    /// window, hidden: hidden in AppKit too, it takes no keys, no clicks
    /// and no pointer over Home. Coming back, it takes the keys again if
    /// it had them.
    var isOnScreen = true {
        didSet {
            guard isOnScreen != oldValue, let page = pages.last?.page else { return }
            let window = page.scrollView.window
            if isOnScreen {
                page.scrollView.isHidden = false
                page.pageDidShow()
                // Back from Home, its cards arrive in turn.
                (page as? any CardsPage)?.enterCards()
                if let focus, focus.isDescendant(of: page.scrollView) { window?.makeFirstResponder(focus) }
                focus = nil
            } else {
                page.pageWillHide()
                if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: page.scrollView) {
                    focus = responder
                    window?.makeFirstResponder(nil)
                }
                page.scrollView.isHidden = true
            }
        }
    }
    /// What had the keys in the page hidden under Home.
    private weak var focus: NSView?
    /// The window's open note. The page on screen follows it as it
    /// changes; another takes it when it is shown.
    var openItemID: String? {
        didSet {
            guard openItemID != oldValue else { return }
            pages.last?.page.openItemDidChange(openItemID)
        }
    }

    func page<Page: NotesPage>(for key: Key, make: () -> Page) -> Page {
        if let index = pages.firstIndex(where: { $0.key == key }), let page = pages[index].page as? Page {
            if index != pages.count - 1 { pages.append(pages.remove(at: index)) }
            return page
        }
        // Never the page shown last: going back and forth between two
        // views of a kind, each would take the other's page.
        if pages.count >= Self.limit, let index = pages.dropLast().firstIndex(where: { $0.page is Page }),
           let page = pages.remove(at: index).page as? Page {
            pages.append((key: key, page: page))
            return page
        }
        let page = make()
        pages.append((key: key, page: page))
        while pages.count > Self.limit {
            pages.removeFirst().page.scrollView.removeFromSuperview()
        }
        return page
    }

    /// Keeps each page under its base's new id after the base is renamed,
    /// rather than make it again.
    func remapBases(_ map: (String) -> String) {
        pages = pages.map { entry in
            let id = map(entry.key.baseID)
            guard id != entry.key.baseID else { return entry }
            entry.page.baseDidMove(to: id)
            return (key: Key(baseID: id, viewID: entry.key.viewID, type: entry.key.type), page: entry.page)
        }
    }

    /// Lets the pages go with their window, as they hold its model.
    func removeAll() {
        for entry in pages { entry.page.scrollView.removeFromSuperview() }
        pages = []
    }
}

/// Holds the pages of the window, the one on screen filling it, and
/// scrolling under the toolbar unless it keeps below it, `top` below the
/// bar. The others are only hidden, which keeps their drawing for when
/// they come back.
final class NotesContainer: NSView {
    private let pages: NotesPages
    private weak var shown: (any NotesPage)?
    private var top: CGFloat = 0
    private var underToolbar = true
    private var barObservation: NSKeyValueObservation?

    init(pages: NotesPages) {
        self.pages = pages
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Whether the page shown now has its cards arrive once it has them.
    private var isEntrancePending = false

    /// The page shown now, given its notes, has its cards arrive in turn.
    func enterIfPending() {
        guard isEntrancePending, let page = shown else { return }
        isEntrancePending = false
        (page as? any CardsPage)?.enterCards()
    }

    func show(_ page: any NotesPage, top: CGFloat = 0, underToolbar: Bool = true) {
        if shown !== page {
            if let old = shown {
                old.pageWillHide()
                if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: old.scrollView) {
                    window?.makeFirstResponder(nil)
                }
                old.scrollView.isHidden = true
            }
            if page.scrollView.superview !== self { addSubview(page.scrollView) }
            page.scrollView.isHidden = !pages.isOnScreen
            if pages.isOnScreen { page.pageDidShow() }
            shown = page
            isEntrancePending = pages.isOnScreen && page is any CardsPage
        }
        self.top = top
        self.underToolbar = underToolbar
        // A page made now is fitted at once, rather than lay out what it is
        // given at no size. One shown again keeps the size it had until
        // SwiftUI sizes the container for it: fitted now, it would take the
        // size of the view it replaces, as the List the width of the table,
        // and lay out all it shows twice.
        if page.scrollView.frame.isEmpty {
            fit()
        } else {
            needsLayout = true
        }
    }

    /// SwiftUI sizes the container after giving it what to show, so the
    /// page on screen follows each new size.
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        fit()
    }

    override func layout() {
        super.layout()
        fit()
    }

    /// The toolbar grows or goes, as in full screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        barObservation = window?.observe(\.contentLayoutRect) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.needsLayout = true }
        }
    }

    /// How far the window's toolbar reaches over the container.
    private var toolbarHeight: CGFloat {
        guard let window else { return 0 }
        return max(0, convert(bounds, to: nil).maxY - window.contentLayoutRect.maxY)
    }

    /// A container SwiftUI has just made has no size yet: the page keeps
    /// the one it had, rather than lay out all its rows at none and again
    /// at the right size.
    private func fit() {
        guard let view = shown?.scrollView else { return }
        let bar = toolbarHeight + top
        guard bounds.width > 0, bounds.height > bar else { return }
        let frame = underToolbar ? bounds : NSRect(x: 0, y: bar, width: bounds.width, height: bounds.height - bar)
        if view.frame != frame { view.frame = frame }
        view.setTopInset(underToolbar ? bar : 0)
        view.tuneScrollEdges()
    }
}

/// The scroll view of a page, which scrolls under the toolbar. The system
/// blurs what goes beneath the bar, and its blur is made as transparent
/// as the page as soon as it is made.
final class PageScrollView: NSScrollView {
    private var isTuning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        // The page sets its insets itself: off before it is in a window,
        // so showing it does not have AppKit look at the titlebar again.
        automaticallyAdjustsContentInsets = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        subview.tuneScrollEdge()
        // Its layers are made as it is first drawn.
        DispatchQueue.main.async { [weak subview] in subview?.tuneScrollEdge() }
    }

    /// The system sets its blur again as what is under it changes.
    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        tuneScrollEdges()
        guard !isTuning else { return }
        isTuning = true
        DispatchQueue.main.async { [weak self] in
            self?.isTuning = false
            self?.tuneScrollEdges()
        }
    }
}

/// Makes the blur of a scroll view drawn by SwiftUI, as Home's or the
/// sidebar's, as transparent as the page's each time it scrolls: the
/// system sets it again as what is under it changes.
@MainActor
final class ScrollEdgeFollower {
    private weak var scrollView: NSScrollView?
    private var observer: NSObjectProtocol?
    private var isTuning = false

    private init(_ scrollView: NSScrollView) {
        self.scrollView = scrollView
        scrollView.contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scrolled() }
        }
        scrollView.tuneScrollEdges()
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private static var key = 0

    /// Follows the scroll view for as long as it lives, once, whatever
    /// asked for it, as a row that may be let go as the list scrolls.
    static func attach(to scrollView: NSScrollView) {
        guard objc_getAssociatedObject(scrollView, &key) == nil else { return }
        objc_setAssociatedObject(scrollView, &key, ScrollEdgeFollower(scrollView), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private func scrolled() {
        scrollView?.tuneScrollEdges()
        guard !isTuning else { return }
        isTuning = true
        DispatchQueue.main.async { [weak self] in
            self?.isTuning = false
            self?.scrollView?.tuneScrollEdges()
        }
    }
}

/// Inside a SwiftUI scroll view, as Home's: makes the system's blur under
/// the toolbar as transparent as the page, as the pages do.
struct ScrollEdgeLineRemover: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Remover() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class Remover: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let scrollView = enclosingScrollView { ScrollEdgeFollower.attach(to: scrollView) }
            enclosingScrollView?.tuneScrollEdges()
            // The blur is made when the scroll view next lays out.
            DispatchQueue.main.async { [weak self] in self?.enclosingScrollView?.tuneScrollEdges() }
        }

        override func layout() {
            super.layout()
            enclosingScrollView?.tuneScrollEdges()
        }
    }
}

/// Keeps the system's blur under the toolbar as transparent as the page in
/// every scroll view of a window, as the window comes to the front or goes
/// behind, is resized, and turns light or dark: the system sets the blur
/// again each time.
@MainActor
final class ScrollEdgeTuner {
    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var appearance: NSKeyValueObservation?

    init(window: NSWindow) {
        self.window = window
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didEndLiveResizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tuneSoon() }
            })
        }
        appearance = window.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.tuneSoon() }
        }
        tuneSoon()
    }

    isolated deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Once the system has set the blur for the window's new state, once
    /// its change has played, and once more for a blur made meanwhile, as
    /// the sidebar's as the window first shows.
    private func tuneSoon() {
        DispatchQueue.main.async { [weak self] in self?.tune() }
        for delay in [0.35, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.tune() }
        }
    }

    private func tune() {
        guard let content = window?.contentView else { return }
        func walk(_ view: NSView) {
            view.tuneScrollEdge()
            for subview in view.subviews { walk(subview) }
        }
        walk(content)
    }
}

extension NSView {
    /// The system's blur under the toolbar, if this view is one, taken
    /// off: each scroll view draws its own, so the bar looked different
    /// over the sidebar and over the page. The window blurs what is under
    /// the bar as one instead (`ToolbarBackdrop`). A system whose blur is
    /// made otherwise is left as it is.
    func tuneScrollEdge() {
        guard let pocket = Self.scrollPocket, isKind(of: pocket) else { return }
        if !isHidden { isHidden = true }
        // The system's blur of what is under it, beside it in the scroll
        // view.
        for sibling in superview?.subviews ?? [] where sibling !== self && sibling.frame == frame && !sibling.isHidden
            && String(describing: type(of: sibling)).hasSuffix("BackdropView") {
            sibling.isHidden = true
        }
    }
}

extension NSView {
    /// Looked up once: the views are checked at every step of a scroll.
    fileprivate static let scrollPocket: AnyClass? = NSClassFromString("NSScrollPocket")
}

extension NSScrollView {
    func tuneScrollEdges() {
        for view in subviews { view.tuneScrollEdge() }
    }
}

extension NSScrollView {
    /// Where the view is scrolled to show its first row: below its insets
    /// and, in a table, below its header, which covers the rows.
    private var topOffset: CGFloat {
        -(contentInsets.top + ((documentView as? NSTableView)?.headerView?.frame.height ?? 0))
    }

    /// Leaves `top` free above what the view shows, which scrolls up into
    /// it, under the toolbar. A view at its top stays at its top.
    func setTopInset(_ top: CGFloat) {
        // Set only once: setting it, even to the same, has AppKit look at
        // the titlebar again, at every view shown.
        if automaticallyAdjustsContentInsets { automaticallyAdjustsContentInsets = false }
        guard contentInsets.top != top else { return }
        let wasAtTop = contentView.bounds.minY <= topOffset + 0.5
        contentInsets.top = top
        if wasAtTop {
            contentView.scroll(to: NSPoint(x: contentView.bounds.minX, y: topOffset))
            reflectScrolledClipView(contentView)
        }
    }

    /// Back to the top left of what the view shows.
    func scrollToTop() {
        contentView.scroll(to: NSPoint(x: -contentInsets.left, y: topOffset))
        reflectScrolledClipView(contentView)
    }
}
