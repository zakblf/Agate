import AppKit
import Observation
import VaultKit

/// One main window and its tabs: the base and view it shows, the open
/// note, its own Back and Forward, and what it presents. The tab in front
/// is what the window shows; each other tab keeps its place and history,
/// and shows them again when it is picked, as a click in the sidebar does.
@MainActor
@Observable
final class WindowModel: Identifiable {
    let id = UUID()
    @ObservationIgnored unowned let app: AppModel
    /// The window this model's views are in.
    @ObservationIgnored weak var window: NSWindow? {
        didSet {
            applyWindowTitle()
            if let window {
                if toolbar == nil { toolbar = MainToolbar(window: self) }
                toolbar?.install(on: window)
                // The toolbar sits on the page's own color, with no line
                // under it, so the window reads as one surface.
                window.titlebarSeparatorStyle = .none
                window.backgroundColor = Palette.page
                window.isUnderFloatingWindow = sheet != nil
                scrollEdges = ScrollEdgeTuner(window: window)
            }
        }
    }
    /// The window's toolbar, AppKit's own.
    @ObservationIgnored private var toolbar: MainToolbar?
    @ObservationIgnored private var scrollEdges: ScrollEdgeTuner?

    /// As the window closes: the toolbar and its items hold this model,
    /// so they leave with the window and the model can go. Closed under a
    /// floating window, it is no longer covered: a window made later can
    /// take its place in memory.
    func windowWillClose() {
        window?.isUnderFloatingWindow = false
        toolbar?.uninstall()
        toolbar = nil
        scrollEdges = nil
    }

    // MARK: Tabs

    /// The tabs in the order of the tab bar. The one in front is kept
    /// here as it was picked; what it shows now is the window's place.
    private(set) var tabs: [BrowserTab]
    /// The tab in front.
    private(set) var activeTabID: UUID

    // MARK: Place

    /// The open base; nil shows Home, or Recent.
    var selectedBaseID: String? {
        didSet {
            guard selectedBaseID != oldValue else { return }
            if let selectedBaseID, pageBaseID != selectedBaseID { pageBaseID = selectedBaseID }
            // Renamed: the same base under its new name, its note still open.
            guard !isFollowingRename else { return }
            pages.isOnScreen = selectedBaseID != nil
            baseChanged()
        }
    }
    /// Whether what shows with no base open is Recent rather than Home. It
    /// stays as it was under a base, for a note opened from there to close
    /// back to it.
    private(set) var isRecentOpen = false
    var isHome: Bool { selectedBaseID == nil && !isRecentOpen }

    func openHome() { leaveBase(forRecent: false) }
    func openRecent() { leaveBase(forRecent: true) }

    private func leaveBase(forRecent isRecent: Bool) {
        guard selectedBaseID != nil || isRecentOpen != isRecent else { return }
        isRecentOpen = isRecent
        if selectedBaseID != nil {
            selectedBaseID = nil
        } else {
            if !optionsPath.isEmpty { optionsPath = [] }
            placeChanged()
        }
    }

    /// The base whose page the window holds: the open base, or on Home the
    /// base shown last. Its page stays made under Home, hidden and as it
    /// was, so going Home and back takes nothing out of the window and
    /// puts nothing back. The page reads its notes and its view from it.
    private(set) var pageBaseID: String?
    var selectedItemID: String? {
        didSet {
            guard selectedItemID != oldValue else { return }
            pages.openItemID = selectedItemID
            if isFollowingRename {
                if homeNoteID != nil, homeNoteID == oldValue { homeNoteID = selectedItemID }
                return
            }
            if homeNoteID != selectedItemID { homeNoteID = nil }
            if selectedItemID == nil {
                isNoteExpanded = false
            } else if oldValue == nil, let view = currentView {
                // Each view says whether a note opens beside it or over it.
                isNoteExpanded = view.open == .full
            }
            placeChanged()
        }
    }
    @ObservationIgnored private var homeNoteID: String?

    var isNoteFromHome: Bool {
        homeNoteID != nil && homeNoteID == selectedItemID
    }

    /// A note opened over Home, or over Recent, closes back there.
    func openNoteFromHome(_ item: BaseItem) {
        homeNoteID = nil
        if selectedBaseID == nil, !app.wantsNewTab, let base = app.base(id: app.baseID(of: item)),
           viewConfig(in: base)?.open == .full {
            homeNoteID = item.id
        }
        app.open(item)
    }

    func closeNote() {
        if isNoteExpanded, isNoteFromHome {
            selectedBaseID = nil
        } else {
            selectedItemID = nil
        }
    }

    /// Whether the open note fills the page instead of sitting beside the view.
    var isNoteExpanded = false {
        didSet { if isNoteExpanded != oldValue { placeChanged() } }
    }
    /// The open view of each base in this window.
    private(set) var viewIDs: [String: String] = [:]
    private(set) var back: [Place] = []
    private(set) var forward: [Place] = []

    // MARK: Presented

    var isSidebarVisible = true
    /// The sidebar's width, dragged at its edge; a new window takes the
    /// one set last.
    var sidebarWidth = WindowModel.savedSidebarWidth
    static let sidebarWidths: ClosedRange<CGFloat> = 200...360

    static var savedSidebarWidth: CGFloat {
        get {
            let width = UserDefaults.standard.double(forKey: "sidebarWidth")
            return width > 0 ? min(max(width, sidebarWidths.lowerBound), sidebarWidths.upperBound) : 240
        }
        set { UserDefaults.standard.set(Double(newValue.rounded()), forKey: "sidebarWidth") }
    }
    var isSearchPresented = false
    /// Whether the chat shows, in its card on the right (⌘J).
    var isChatVisible = false {
        didSet { if !isChatVisible { isChatWide = false } }
    }
    /// Whether the chat shows in place of the page (Open as Page) rather
    /// than in its card.
    var isChatWide = false {
        // Its list of chats is not the same in both.
        didSet { if isChatWide != oldValue { chat.history.close() } }
    }
    /// The chat's width, dragged at its edge; a new window takes the one
    /// set last.
    var chatWidth = WindowModel.savedChatWidth
    static let chatWidths: ClosedRange<CGFloat> = 300...560
    static var savedChatWidth: CGFloat {
        get {
            let width = UserDefaults.standard.double(forKey: "chatWidth")
            return width > 0 ? min(max(width, chatWidths.lowerBound), chatWidths.upperBound) : 380
        }
        set { UserDefaults.standard.set(Double(newValue.rounded()), forKey: "chatWidth") }
    }
    /// The conversation the chat shows.
    let chat = ChatSession()
    /// The floating window over this window (`FloatingWindow`).
    var sheet: AppSheet? {
        didSet { window?.isUnderFloatingWindow = sheet != nil }
    }
    /// The open view's filters as the Filter pages edit them.
    var filterDraft: FilterDraft?
    /// The edited filters' save, after a pause.
    @ObservationIgnored var filterSaveTask: Task<Void, Never>?
    /// The pages open in the Options panel under the toolbar's button,
    /// its first page first; none while it is closed.
    var optionsPath: [OptionsPage] = [] {
        didSet {
            optionsWentBack = optionsPath.count < oldValue.count
            // A note filling the page gives way to the view it filters.
            if optionsPath.last == .filter, isNoteExpanded { isNoteExpanded = false }
        }
    }
    /// Whether the last change of `optionsPath` went back a page, so the
    /// page shown slides in from the left rather than the right.
    @ObservationIgnored private(set) var optionsWentBack = false
    /// Whether the Options panel shows the open view's filters, or one
    /// of them.
    var isFilterPanelOpen: Bool {
        get { optionsPath.contains(.filter) }
        set {
            if newValue {
                optionsPath = OptionsPage.filter.path
            } else if optionsPath.contains(.filter) {
                optionsPath = []
            }
        }
    }
    /// The base whose icon is being picked, in a popover beside the row
    /// or tile whose menu was opened.
    var iconPicking: IconPicking?
    /// The note whose title should take the cursor once it opens.
    var titleFocusID: String?

    /// The AppKit pages of the views this window showed last.
    let pages = NotesPages()

    /// The place last written to the history, to tell a new step.
    @ObservationIgnored private var recordedPlace = Place.home
    @ObservationIgnored private var hoverPreload: Task<Void, Never>?
    @ObservationIgnored private var lastStep = Date.distantPast
    @ObservationIgnored private var isApplyingPlace = false
    /// Set while the place follows a base or a note renamed: the window
    /// shows the same one under its new name, which is no step.
    @ObservationIgnored private var isFollowingRename = false

    // MARK: What the toolbar and the menu bar show

    // Plain values, set only when they change, so a click from one base to
    // another that shows the same redraws no toolbar item and no menu.

    /// The views of the page's base by name, kept on Home for the picker,
    /// hidden there; none behind a padlock.
    private(set) var viewNames: [ViewName] = []
    /// The open view of the page's base.
    private(set) var openViewID: String?
    /// Whether an open base is shown, with its views.
    private(set) var showsViews = false
    /// Whether the open view filters or sorts its notes, kept on Home.
    private(set) var viewButtons = ViewButtons()
    /// Whether a base is shown, for the toolbar's Options button, whose
    /// panel reads the rest as it opens.
    private(set) var hasBaseMenu = false
    private(set) var canCreateNote = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    @ObservationIgnored private var isStarted = false

    /// The kind of notes Recent shows, picked in the toolbar's views bar.
    var recentKind = RecentKind.all

    static let recentKinds: [ViewName] = RecentKind.allCases.map { kind in
        ViewName(id: kind.rawValue, name: kind.title, icon: .symbol(kind.symbol))
    }

    /// The bases Home shows, picked there too.
    var homeFilter = HomeFilter.all

    /// Whether the views bar says every view's name, if there is room: as
    /// the base's options say, always on Recent and on Home.
    var showsViewNames: Bool {
        guard selectedBaseID != nil else { return true }
        return (selectedBase?.config?.viewTabs ?? .names) == .names
    }

    struct ViewName: Equatable, Identifiable {
        let id: String
        let name: String
        /// Its icon, or its layout's symbol; none for a collection, which
        /// is only its name.
        var icon: IconChoice? = .symbol(ViewType.list.symbol)
    }

    struct ViewButtons: Equatable {
        var isFiltered = false
        var isSorted = false
    }

    init(app: AppModel) {
        self.app = app
        let home = BrowserTab(place: .home, title: String(localized: "Home"))
        tabs = [home]
        activeTabID = home.id
    }

    /// Starts following what the toolbar and the menu bar show, once the
    /// window is made. Not in `init`, which SwiftUI runs for each copy of
    /// the window's root it works out: the values read would make that
    /// root follow them too.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        followChrome()
    }

    // MARK: What the window shows

    var selectedBase: SidebarNode? {
        selectedBaseID.flatMap(app.base(id:))
    }

    /// The base of the window's page, the open base but on Home.
    var pageBase: SidebarNode? {
        pageBaseID.flatMap(app.base(id:))
    }

    /// The page's notes and the cache of what its views show. What follows
    /// is the page's too, the open base's but on Home.
    var selectedContent: BaseContent? {
        guard let pageBaseID else { return nil }
        return app.session?.content(of: pageBaseID)
    }

    /// The notes of the page's base, from memory.
    var items: [BaseItem] { selectedContent?.items ?? [] }

    /// The page's base once its notes are known (an empty base included).
    var loadedBaseID: String? { selectedContent?.isLoaded == true ? pageBaseID : nil }

    var selectedItem: BaseItem? {
        guard let selectedItemID else { return nil }
        return items.first { $0.id == selectedItemID }
    }

    /// The view open in the page's base.
    var currentView: ViewConfig? {
        guard let base = pageBase else { return nil }
        return viewConfig(in: base)
    }

    private func viewConfig(in base: SidebarNode) -> ViewConfig? {
        let views = base.config?.views ?? [.defaultList]
        let id = viewIDs[base.id] ?? app.preferredViewIDs[base.id]
        guard let view = views.first(where: { $0.id == id }) ?? views.first else { return nil }
        return app.shownView(view, in: base.id)
    }

    /// The page's notes as the open view shows them, computed once per
    /// change of the notes, the view or the base's settings.
    var visibleItems: [BaseItem] {
        guard let content = selectedContent else { return [] }
        guard let view = currentView else { return content.items }
        return content.visibleItems(view, config: pageBase?.config)
    }

    /// The open view's notes split by the value of `field`, cached like
    /// `visibleItems`.
    func visibleGroups(by field: String, includeEmptyOptions: Bool = true) -> [ItemGroup] {
        guard let content = selectedContent, let view = currentView else { return [] }
        return content.groups(view, by: field, config: pageBase?.config, includeEmptyOptions: includeEmptyOptions)
    }

    /// What the window shows, as its history and its saved tab keep it.
    var place: Place {
        guard let base = selectedBase else { return isRecentOpen ? .recent : .home }
        return Place(
            baseID: base.id, viewID: currentView?.id, itemID: selectedItemID,
            isExpanded: selectedItemID == nil ? nil : isNoteExpanded)
    }

    /// The window's title, which is also its tab's label: the note's when
    /// it fills the page, else the base's.
    var title: String { app.title(for: place) }

    /// Under the title: the number of notes shown, or the base's name
    /// under a note that fills the page.
    var subtitle: String {
        guard let base = selectedBase else {
            let bases = app.openBases
            let notes = bases.reduce(0) { $0 + app.noteCount(of: $1) }
            return Counts.notes(notes, inBases: bases.count)
        }
        guard base.isOpen else { return "" }
        if isNoteExpanded, selectedItem != nil { return base.name }
        let count = loadedBaseID == base.id ? visibleItems.count : app.noteCount(of: base)
        return Counts.notes(count)
    }

    /// The title and subtitle shown, set on the window itself: given to
    /// SwiftUI, each change would rebuild the whole toolbar.
    @ObservationIgnored private var windowTitle = (title: String(localized: "Agate"), subtitle: "")

    func setWindowTitle(_ title: String, subtitle: String) {
        windowTitle = (title, subtitle)
        applyWindowTitle()
    }

    /// Puts the title back, also when something else changed it.
    func applyWindowTitle() {
        guard let window else { return }
        if window.title != windowTitle.title { window.title = windowTitle.title }
        if window.subtitle != windowTitle.subtitle { window.subtitle = windowTitle.subtitle }
    }

    // MARK: Changing the place

    func selectView(_ id: String) {
        guard let base = selectedBase else { return }
        let isOtherView = currentView?.id != id
        // Each change, even to the same value, makes SwiftUI redo every
        // view that reads it.
        if viewIDs[base.id] != id { viewIDs[base.id] = id }
        app.rememberView(id, for: base.id)
        // The panel's pages are about the view: it starts over on another,
        // but for the page of the views, where one is opened after another.
        if optionsPath.count > 1, optionsPath.last != .views { optionsPath = [optionsPath[0]] }
        // Another view starts with no note open, as another base does.
        if isOtherView, selectedItemID != nil { selectedItemID = nil }
        // A note filling the page gives way to the view picked.
        if isNoteExpanded { isNoteExpanded = false }
        placeChanged()
    }

    /// Reads ahead the note the pointer rests on, so a click shows it at
    /// once. A pointer passing over rows reads none of them.
    func preload(hovered item: BaseItem?) {
        hoverPreload?.cancel()
        guard let item, item.kind == .note, let session = app.session else { return }
        hoverPreload = Task { [url = item.url] in
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            session.preload([url])
        }
    }

    /// Reads ahead the notes just before and after `item` in the open
    /// view, so moving to them shows them at once.
    func preloadNeighbors(of item: BaseItem) {
        let items = visibleItems
        guard let session = app.session, let position = items.firstIndex(where: { $0.id == item.id }) else { return }
        let neighbors = [position - 1, position + 1].filter(items.indices.contains).map { items[$0] }
        session.preload(neighbors.filter { $0.kind == .note }.map(\.url))
    }

    /// One click, one frame: the base shows from memory at once; its
    /// folder is read only the first time, or when it was not checked for
    /// a while (the watcher reports changes meanwhile).
    private func baseChanged() {
        Perf.event("Open Base")
        // Back, Forward and a restored tab show a place while applying it:
        // that must hold past the note closed here, or the base's change
        // would be written as a new step and clear Forward.
        let wasApplyingPlace = isApplyingPlace
        isApplyingPlace = true
        if selectedItemID != nil { selectedItemID = nil }
        isApplyingPlace = wasApplyingPlace
        if !optionsPath.isEmpty { optionsPath = [] }
        if let base = selectedBase {
            // The view this window shows stays its own, whatever other
            // windows pick later.
            if viewIDs[base.id] == nil, let view = currentView { viewIDs[base.id] = view.id }
            app.loadIfNeeded(base)
        }
        placeChanged()
    }

    /// Writes a change of place to the history: another base or another
    /// note is a step; a quick series of steps (a base, then a note in it)
    /// counts as one.
    private func placeChanged() {
        defer { refreshChrome() }
        guard !isApplyingPlace else { return }
        let place = self.place
        guard place != recordedPlace else { return }
        let isStep = recordedPlace.baseID != place.baseID || recordedPlace.isRecent != place.isRecent
            || (place.itemID != nil && recordedPlace.itemID != place.itemID)
        if isStep {
            if Date().timeIntervalSince(lastStep) > 0.8 {
                back.append(recordedPlace)
                if back.count > 50 { back.removeFirst() }
            }
            if !forward.isEmpty { forward = [] }
            lastStep = Date()
        }
        recordedPlace = place
        app.windowPlacesChanged()
    }

    /// Shows a place: its base and view, then its note once the base's
    /// notes are known.
    func show(_ place: Place) {
        isApplyingPlace = true
        defer {
            isApplyingPlace = false
            recordedPlace = self.place
            app.windowPlacesChanged()
            refreshChrome()
        }
        guard let baseID = place.baseID, let base = app.base(id: baseID) else {
            leaveBase(forRecent: place.isRecent == true)
            return
        }
        if let viewID = place.viewID, viewIDs[baseID] != viewID { viewIDs[baseID] = viewID }
        selectedBaseID = baseID
        guard let itemID = place.itemID else {
            selectedItemID = nil
            return
        }
        if selectedContent?.isLoaded == true {
            select(itemID, expanded: place.isExpanded)
        } else {
            selectedItemID = nil
            Task {
                await app.session?.refresh(base)
                guard selectedBaseID == baseID, selectedItemID == nil else { return }
                isApplyingPlace = true
                select(itemID, expanded: place.isExpanded)
                isApplyingPlace = false
                recordedPlace = self.place
                app.windowPlacesChanged()
            }
        }
    }

    private func select(_ itemID: String, expanded: Bool?) {
        guard items.contains(where: { $0.id == itemID }) else { return }
        selectedItemID = itemID
        if let expanded { isNoteExpanded = expanded }
    }

    /// Brings the toolbar to the window's place at once, before the
    /// window first shows.
    func updateToolbar() {
        toolbar?.update()
    }

    /// Puts back a tab saved at the last launch, with its history.
    func restore(_ tab: BrowserTab) {
        back = tab.back
        forward = tab.forward
        show(tab.place)
    }

    func goBack() {
        guard let previous = back.popLast() else { return }
        forward.append(place)
        show(previous)
    }

    func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(place)
        show(next)
    }

    // MARK: Switching tabs

    /// The tabs as the tab bar shows them, the one in front as it is now.
    var tabBar: [BrowserTab] {
        tabs.map { $0.id == activeTabID ? savedTab : $0 }
    }

    /// The labels of the tabs behind the front one, read again: after the
    /// vault locks, a locked note or base shows as locked there too.
    func retitleTabs() {
        for index in tabs.indices where tabs[index].id != activeTabID {
            let title = app.title(for: tabs[index].place)
            if tabs[index].title != title { tabs[index].title = title }
        }
    }

    /// Writes the tab in front back to the tabs, before another one shows.
    private func keepActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let tab = savedTab
        if tabs[index] != tab { tabs[index] = tab }
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, let tab = tabs.first(where: { $0.id == id }) else { return }
        keepActiveTab()
        activeTabID = id
        restore(tab)
    }

    /// Opens `place` in a new tab, just after the one in front.
    func openTab(_ place: Place) {
        keepActiveTab()
        let tab = BrowserTab(place: place, title: app.title(for: place))
        let index = (tabs.firstIndex { $0.id == activeTabID } ?? tabs.count - 1) + 1
        tabs.insert(tab, at: index)
        activeTabID = tab.id
        restore(tab)
    }

    /// Closes a tab; the one after it comes to the front, or before it
    /// for the last. The last tab stays.
    func closeTab(_ id: UUID) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        guard id == activeTabID else {
            tabs.remove(at: index)
            app.windowPlacesChanged()
            return
        }
        let next = tabs[index + 1 < tabs.count ? index + 1 : index - 1]
        tabs.remove(at: index)
        activeTabID = next.id
        restore(next)
    }

    func closeOtherTabs(than id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        if id != activeTabID { selectTab(id) }
        tabs.removeAll { $0.id != id }
        app.windowPlacesChanged()
    }

    /// Moves a tab to `index` in the tab bar, as it is dragged.
    func moveTab(_ id: UUID, to index: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let to = min(max(index, 0), tabs.count - 1)
        guard from != to else { return }
        tabs.insert(tabs.remove(at: from), at: to)
        app.windowPlacesChanged()
    }

    /// Puts back the tabs saved at the last launch.
    func restoreTabs(_ saved: [BrowserTab], active: UUID?) {
        guard !saved.isEmpty else { return }
        let front = saved.first { $0.id == active } ?? saved[0]
        tabs = saved
        activeTabID = front.id
        restore(front)
    }

    /// Closes the floating window, as its esc key or a click beside it
    /// do: an action waiting for the vault key is dropped with it. The
    /// recovery words stay until their own button.
    func closeSheet() {
        switch sheet {
        case .recoveryWords: return
        case .encryptionSetUp, .recoveryEntry: app.pendingKeyAction = nil
        default: break
        }
        sheet = nil
    }

    /// Back to Home with no history, when the vault closes.
    func reset() {
        isApplyingPlace = true
        openHome()
        isApplyingPlace = false
        pageBaseID = nil
        viewIDs = [:]
        back = []
        forward = []
        sheet = nil
        optionsPath = []
        isSearchPresented = false
        // The vault's chats go with it.
        chat.startNew()
        recordedPlace = .home
        let home = BrowserTab(place: .home, title: String(localized: "Home"))
        tabs = [home]
        activeTabID = home.id
    }

    /// Keeps the place, the history and the views pointing at a folder or
    /// note after it is renamed or moved.
    func remapPaths(_ map: (String) -> String) {
        func mapPlace(_ place: Place) -> Place {
            var place = place
            place.baseID = place.baseID.map(map)
            place.itemID = place.itemID.map(map)
            return place
        }
        back = back.map(mapPlace)
        forward = forward.map(mapPlace)
        let mapped = tabs.map { tab in
            var tab = tab
            tab.place = mapPlace(tab.place)
            tab.back = tab.back.map(mapPlace)
            tab.forward = tab.forward.map(mapPlace)
            return tab
        }
        if mapped != tabs { tabs = mapped }
        isFollowingRename = true
        if let selectedBaseID, map(selectedBaseID) != selectedBaseID { self.selectedBaseID = map(selectedBaseID) }
        if let selectedItemID, map(selectedItemID) != selectedItemID { self.selectedItemID = map(selectedItemID) }
        isFollowingRename = false
        if let pageBaseID, map(pageBaseID) != pageBaseID { self.pageBaseID = map(pageBaseID) }
        pages.remapBases(map)
        let views = Dictionary(viewIDs.map { (map($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
        if views != viewIDs { viewIDs = views }
        recordedPlace = mapPlace(recordedPlace)
    }

    // MARK: Following what the toolbar and the menu bar show

    /// What the toolbar and the menu bar show, worked out from the place
    /// and the base's settings.
    private struct Chrome: Equatable {
        var viewNames: [ViewName] = []
        var openViewID: String?
        var showsViews = false
        var viewButtons = ViewButtons()
        var hasBaseMenu = false
        var canCreateNote = false
        var canGoBack = false
        var canGoForward = false
    }

    private func makeChrome() -> Chrome {
        let base = selectedBase
        let openBase = base?.isOpen == true ? base : nil
        // The page's base and view, kept on Home.
        let pageOpenBase = pageBase.flatMap { $0.isOpen ? $0 : nil }
        let pageView = pageOpenBase == nil ? nil : currentView
        return Chrome(
            viewNames: (pageOpenBase.map { $0.config?.views ?? [.defaultList] } ?? []).map { ViewName(id: $0.id, name: $0.name, icon: $0.iconChoice) },
            openViewID: pageView?.id,
            showsViews: openBase != nil,
            viewButtons: ViewButtons(
                isFiltered: !(pageView?.filter ?? []).isEmpty,
                isSorted: pageView?.hasCustomSort ?? false),
            hasBaseMenu: base != nil,
            canCreateNote: base.map(\.isOpen) ?? !app.openBases.isEmpty,
            canGoBack: !back.isEmpty,
            canGoForward: !forward.isEmpty)
    }

    /// Works out what the toolbar and the menu bar show, now and whenever
    /// what it comes from changes, such as a view's filter or the bases.
    private func followChrome() {
        let chrome = withObservationTracking {
            makeChrome()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followChrome() }
        }
        apply(chrome)
    }

    /// At once after a click, so the toolbar shows the new place in the
    /// same frame.
    private func refreshChrome() {
        apply(makeChrome())
    }

    /// Sets only what changed: each set, even of the same value, makes
    /// SwiftUI redo the views that read it, and a toolbar item redone is
    /// laid out again.
    private func apply(_ chrome: Chrome) {
        if viewNames != chrome.viewNames { viewNames = chrome.viewNames }
        if openViewID != chrome.openViewID { openViewID = chrome.openViewID }
        if showsViews != chrome.showsViews { showsViews = chrome.showsViews }
        if viewButtons != chrome.viewButtons { viewButtons = chrome.viewButtons }
        if hasBaseMenu != chrome.hasBaseMenu { hasBaseMenu = chrome.hasBaseMenu }
        if canCreateNote != chrome.canCreateNote { canCreateNote = chrome.canCreateNote }
        if canGoBack != chrome.canGoBack { canGoBack = chrome.canGoBack }
        if canGoForward != chrome.canGoForward { canGoForward = chrome.canGoForward }
    }

    /// The tab as it is saved for the next launch.
    var savedTab: BrowserTab {
        BrowserTab(id: activeTabID, place: place, title: title, back: back, forward: forward)
    }
}

/// A base whose icon is being picked, and where its picker shows: in the
/// Options panel, or beside the base's row or folder whose menu was opened.
struct IconPicking: Equatable {
    enum Anchor { case toolbar, sidebar, favorites, home }
    let baseID: String
    let anchor: Anchor
}

extension NSWindow {
    /// The windows a floating window covers, by identity.
    @MainActor private static var covered: Set<ObjectIdentifier> = []
    /// Where each floating window is, in its window's coordinates.
    @MainActor private static var floatingFrames: [ObjectIdentifier: NSRect] = [:]

    /// Whether a floating window covers the page: the AppKit views under
    /// it, whose tracking areas still hear the pointer, show no hover.
    @MainActor var isUnderFloatingWindow: Bool {
        get { Self.covered.contains(ObjectIdentifier(self)) }
        set {
            if newValue {
                Self.covered.insert(ObjectIdentifier(self))
            } else {
                Self.covered.remove(ObjectIdentifier(self))
                Self.floatingFrames[ObjectIdentifier(self)] = nil
            }
        }
    }

    /// The floating window's frame, its title and esc included, in this
    /// window's coordinates, as `FloatingFrameReader` measures it.
    @MainActor var floatingFrame: NSRect? {
        get { Self.floatingFrames[ObjectIdentifier(self)] }
        set { Self.floatingFrames[ObjectIdentifier(self)] = newValue }
    }

    /// Whether the pointer of `event` is over the page under a floating
    /// window, where it should light nothing up.
    @MainActor func pointsUnderFloatingWindow(_ event: NSEvent) -> Bool {
        isUnderFloatingWindow && floatingFrame?.contains(event.locationInWindow) != true
    }
}
