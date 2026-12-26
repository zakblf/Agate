import SwiftUI
import UIKit
import VaultKit

/// A tab: the pages open in it over Home.
@MainActor
@Observable
final class PageTab: Identifiable {
    nonisolated let id: UUID
    let router: Router
    /// Its page as it was left, for its card. Kept in memory only, as it
    /// may show a note unlocked for now; nil for a tab not shown since the
    /// app opened, or whose page is no longer that one.
    var picture: UIImage? {
        get { pictured?.path == router.path ? pictured?.image : nil }
        set { pictured = newValue.map { ($0, router.path) } }
    }
    private var pictured: (image: UIImage, path: [Route])?

    init(id: UUID = UUID(), path: [Route] = []) {
        self.id = id
        router = Router(path: path)
    }
}

/// The open vault's tabs, found again at the next launch, and the one in
/// front.
@MainActor
@Observable
final class PageTabs {
    private(set) var all: [PageTab]
    private(set) var activeID: UUID
    /// The page on its way between the screen and its card.
    var flight: Flight?
    /// Where each card is on the screen, for that page.
    @ObservationIgnored var cards: [UUID: CGRect] = [:]
    /// What is looked for among them, and whether it is being typed.
    var search = ""
    var isTyping = false
    /// Those chosen to be closed together; nil while none is being chosen.
    var chosen: Set<UUID>?

    struct Flight {
        /// The page as it is on screen, taken in no time, or the picture its
        /// card keeps.
        enum Page {
            case screen(UIView, size: CGSize)
            case card(UIImage)
        }

        let id = UUID()
        let tab: UUID
        let page: Page
        var isInCard: Bool
        /// Whether it has come to the screen, and fades over the page itself.
        var hasLanded = false
    }

    init(path: [Route] = []) {
        let tab = PageTab(path: path)
        all = [tab]
        activeID = tab.id
    }

    var active: PageTab { all.first { $0.id == activeID } ?? all[0] }

    func select(_ id: UUID) {
        guard all.contains(where: { $0.id == id }) else { return }
        activeID = id
    }

    /// Opens a tab just after the one in front, and shows it.
    func open(_ path: [Route]) {
        let tab = PageTab(path: path)
        all.insert(tab, at: (all.firstIndex { $0.id == activeID } ?? all.count - 1) + 1)
        activeID = tab.id
    }

    /// Closes a tab; one next to it comes in front, or a new one on Home
    /// after the last.
    func close(_ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all.remove(at: index)
        if all.isEmpty { all = [PageTab()] }
        if activeID == id { activeID = all[min(index, all.count - 1)].id }
    }

    func close(_ ids: Set<UUID>) {
        for id in ids { close(id) }
    }

    func closeOthers(than id: UUID) {
        guard let kept = all.first(where: { $0.id == id }) else { return }
        all = [kept]
        activeID = id
    }

    func forgetPictures() {
        for tab in all { tab.picture = nil }
    }

    // MARK: From one launch to the next

    struct Saved: Codable, Equatable {
        struct Tab: Codable, Equatable {
            var id: UUID
            var path: [Route]
        }

        var tabs: [Tab]
        var active: UUID
    }

    var saved: Saved {
        Saved(tabs: all.map { Saved.Tab(id: $0.id, path: $0.router.path) }, active: activeID)
    }

    func restore(_ saved: Saved) {
        guard !saved.tabs.isEmpty else { return }
        all = saved.tabs.map { PageTab(id: $0.id, path: $0.path) }
        activeID = all.contains { $0.id == saved.active } ? saved.active : all[0].id
    }
}

extension MobileModel {
    /// The pages of the tab in front.
    var router: Router? { isVaultOpen ? pages.active.router : nil }

    // MARK: Opening

    /// Opens a page in the tab in front, which comes over the search or the
    /// tabs it is opened from.
    func open(_ route: Route) {
        guard tab != .home else { return pages.active.router.open(route) }
        // In place as they fade, rather than sliding in behind them.
        withoutAnimation { pages.active.router.open(route) }
        tab = .home
    }

    func openInNewTab(_ route: Route) {
        pages.active.picture = pagePicture()
        UIApplication.hideKeyboard()
        pages.open([route])
        tab = .home
    }

    /// A tab on Home.
    func openNewTab() {
        landPage()
        UIApplication.hideKeyboard()
        pages.open([])
        tab = .home
    }

    /// Shows the tabs side by side, or goes back to the one in front.
    func showTabs() {
        guard tab != .tabs else { return show(pages.active) }
        updatePages()
        if !UIAccessibility.isReduceMotionEnabled, let screen = pageView?.snapshotView(afterScreenUpdates: false) {
            pages.flight = PageTabs.Flight(tab: pages.activeID, page: .screen(screen, size: screen.bounds.size), isInCard: false)
        } else {
            pages.active.picture = pagePicture()
        }
        UIApplication.hideKeyboard()
        tab = .tabs
    }

    /// Draws the picture the card of the page in front keeps, once the page
    /// has flown there: drawn sooner, it would hold up its flight.
    func landPage() {
        guard let flight = pages.flight, case .screen = flight.page else { return }
        if flight.tab == pages.activeID { pages.active.picture = pagePicture() }
        pages.flight = nil
    }

    /// Goes from the tabs to one of them.
    func show(_ page: PageTab) {
        landPage()
        UIApplication.hideKeyboard()
        updatePages()
        if !UIAccessibility.isReduceMotionEnabled, let picture = page.picture {
            pages.flight = PageTabs.Flight(tab: page.id, page: .card(picture), isInCard: true)
        }
        pages.select(page.id)
        tab = .home
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    /// The page as it is on screen, without the bar over it, at a scale
    /// that is enough for its card and the way there.
    private func pagePicture() -> UIImage? {
        guard let view = pageView else { return nil }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
            Theme.pageColor.resolvedColor(with: view.traitCollection).setFill()
            context.fill(view.bounds)
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
    }

    /// The page in front.
    private var pageView: UIView? { fromNavigation { $0.view } }

    /// The last page open in it, without those under it.
    var topPage: UIView? { fromNavigation { $0.topViewController?.view } }

    private func fromNavigation(_ view: (UINavigationController) -> UIView?) -> UIView? {
        func navigation(in controller: UIViewController) -> UINavigationController? {
            controller as? UINavigationController ?? controller.children.lazy.compactMap(navigation).first
        }
        guard let root = AppAppearance.windows.first(where: \.isKeyWindow)?.rootViewController,
              let view = navigation(in: root).flatMap(view), view.bounds.width > 0 else { return nil }
        return view
    }

    // MARK: Keeping

    private var pagesKey: String? {
        guard !ScriptedRun.isActive, let store else { return nil }
        return "tabs." + SearchIndex.defaultLocation(forVault: store.root).deletingPathExtension().lastPathComponent
    }

    /// Brings the tabs behind up to date with what was renamed, moved,
    /// locked or deleted since. The one in front does it on its own.
    func updatePages() {
        for page in pages.all where page.id != pages.activeID {
            let path = current(page.router.path)
            if page.router.path != path { page.router.path = path }
        }
    }

    /// The pages of a path that are still there, where they are now.
    private func current(_ path: [Route]) -> [Route] {
        guard let store else { return [] }
        var shown: [Route] = []
        for route in path {
            switch route {
            case .recent:
                shown.append(route)
            case .base(let id):
                // Just renamed, it is still listed under its old name.
                let id = movedPath(node(id: id)?.id ?? id)
                guard FileManager.default.fileExists(atPath: store.url(forRelativePath: id).path) else { return shown }
                shown.append(.base(id))
            case .note(let path):
                let path = movedPath(path)
                guard FileManager.default.fileExists(atPath: store.url(forRelativePath: path).path) else {
                    // Sealed with its base, whose page opens it again.
                    if let base = node(id: (path as NSString).deletingLastPathComponent), base.kind == .lockedBase,
                       shown.last != .base(base.id) {
                        shown.append(.base(base.id))
                    }
                    return shown
                }
                shown.append(.note(path))
            }
        }
        return shown
    }

    func savePages() {
        guard let key = pagesKey else { return }
        var saved = pages.saved
        for index in saved.tabs.indices { saved.tabs[index].path = current(saved.tabs[index].path) }
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: key)
    }

    /// The tabs of the vault just opened, as they were.
    func restorePages() {
        pages = PageTabs(path: SnapshotMode.path)
        guard let key = pagesKey, let data = UserDefaults.standard.data(forKey: key),
              var saved = try? JSONDecoder().decode(PageTabs.Saved.self, from: data) else { return }
        for index in saved.tabs.indices { saved.tabs[index].path = current(saved.tabs[index].path) }
        pages.restore(saved)
    }
}
