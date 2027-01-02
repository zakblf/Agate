import SwiftUI
import VaultKit

/// Where a tab's navigation stack can go.
enum Route: Hashable, Codable {
    /// The vault's recent notes.
    case recent
    case base(String)
    case note(String)
}

/// The navigation path of one tab, shared with the rows that push.
@MainActor
@Observable
final class Router {
    var path: [Route]
    /// Bumped to bring Home to its top.
    var topRequests = 0

    init(path: [Route] = []) {
        self.path = path
    }

    func open(_ route: Route) {
        path.append(route)
    }
}

extension View {
    /// The screens every tab can push.
    func agateDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .recent: RecentScreen()
            case .base(let id): BaseScreen(baseID: id)
            case .note(let path): NoteScreen(path: path)
            }
        }
    }
}

/// Home: the last notes in a row, then every base as a folder.
struct HomeTab: View {
    @Environment(MobileModel.self) private var model
    @Bindable var router: Router

    var body: some View {
        NavigationStack(path: $router.path) {
            HomePage()
                .refreshable { await model.reloadEverything() }
                .toolbar(.hidden, for: .navigationBar)
                .agateDestinations()
        }
        .environment(router)
        // A note "Agate" in Share saved and asked to open.
        .onChange(of: model.openRequest, initial: true) { _, path in
            guard let path else { return }
            router.path = [.note(path)]
            model.openRequest = nil
        }
    }
}

private struct HomePage: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 402
    @State private var position = ScrollPosition(edge: .top)
    @State private var filter = HomeFilter.all
    @State private var dragged: BaseDrag?
    @State private var top = HomeTop()
    /// Minimum height below the tabs slot while a shorter collection is
    /// shown scrolled, so the page does not clamp upward and drop the tabs.
    @State private var reserve: CGFloat = 0

    var body: some View {
        let prefs = model.homePrefs
        // Nothing to say of a vault without notes: its bases do.
        let showsRecent = prefs.showsRecent && (!model.recentItems.isEmpty || model.isIndexing)
        let hasFavorites = !model.favoriteBases.isEmpty
        let names = model.categoryNames
        let filters: [HomeFilter] = hasFavorites || !names.isEmpty
            ? [.all] + (hasFavorites ? [.favorites] : []) + names.map(HomeFilter.collection)
            : []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VaultReadingLine()
                    .padding(.horizontal, HomeLook.inset)
                SyncIndicator()
                    .padding(.horizontal, HomeLook.inset)
                    .padding(.top, 10)
                VStack(alignment: .leading, spacing: 26) {
                    if showsRecent {
                        HomeRecent(prefs: prefs)
                            .transition(.opacity)
                    }
                    HomeBases(
                        columns: prefs.folderColumns, width: width - HomeLook.inset * 2, showsTitle: showsRecent,
                        filters: filters, top: top, pick: pickFilter, reserve: reserve, filter: $filter, dragged: $dragged,
                        onSlotChange: { top.setSlot($0, animated: !reduceMotion) })
                }
                .padding(.top, 10)
                .padding(.bottom, HomeLook.bottomPadding)
            }
            .coordinateSpace(.named(HomeLook.scrollSpace))
            // The notes take the skeleton's place in a fade.
            .animation(Theme.motion, value: model.recentItems.isEmpty)
            .animation(Theme.motion, value: showsRecent)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: HomeScrollMetrics.self) { geometry in
            HomeScrollMetrics(
                contentOffsetY: geometry.contentOffset.y,
                topInset: geometry.contentInsets.top,
                containerHeight: geometry.containerSize.height)
        } action: { _, metrics in
            if top.updateScroll(
                contentOffsetY: metrics.contentOffsetY, topInset: metrics.topInset,
                containerHeight: metrics.containerHeight
            ), reserve > 0 {
                let target = min(max(top.scrollY, 0), top.pinScrollY)
                let needed = top.reserveHeight(for: target)
                if abs(needed - reserve) > 0.5 {
                    withTransaction(\.disablesAnimations, true) { reserve = needed }
                }
            }
        }
        .onScrollPhaseChange { _, phase in
            guard phase == .idle, reserve > 0 else { return }
            let target = min(max(top.scrollY, 0), top.pinScrollY)
            let needed = top.reserveHeight(for: target)
            if needed < reserve - 0.5 {
                withTransaction(\.disablesAnimations, true) { reserve = needed }
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            HomeTopBar(showsRecent: showsRecent, filter: filter, top: top)
        }
        .overlay(alignment: .topLeading) {
            if !filters.isEmpty {
                HomeCollectionTabs(
                    filters: filters, filter: filter, top: top, isOverPage: true, dragged: $dragged, pick: pickFilter)
            }
        }
        .onChange(of: filters.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            top.clearSlot()
            if reserve > 0 {
                withTransaction(\.disablesAnimations, true) { reserve = 0 }
            }
        }
        .onChange(of: router.topRequests) {
            if reduceMotion {
                position.scrollTo(edge: .top)
                if reserve > 0 {
                    withTransaction(\.disablesAnimations, true) { reserve = 0 }
                }
            } else {
                withAnimation(Theme.motion) { position.scrollTo(edge: .top) }
            }
        }
        .background(Theme.page)
        // The page's own width, not the folders', which follow it.
        .frame(minWidth: 0, maxWidth: .infinity)
        // A new page is first laid out with no width: folders drawn at that
        // size are a few pixels wide, and could stay blurry.
        .onGeometryChange(for: HomePageGeometry.self) {
            HomePageGeometry(width: $0.size.width, safeTop: $0.safeAreaInsets.top)
        } action: { geometry in
            if geometry.width > 0 { width = geometry.width }
            top.setSafeTop(geometry.safeTop)
        }
    }

    /// Switches collections without moving the page: if the tabs were pinned
    /// at the top, they stay there and the new collection starts right below.
    private func pickFilter(_ next: HomeFilter) {
        guard next != filter else { return }
        let scrollY = top.scrollY
        let pinY = top.pinScrollY
        let wasPinned = top.hasSlot && scrollY >= pinY - 0.5
        let targetY = wasPinned ? pinY : max(scrollY, 0)
        let needed = top.reserveHeight(for: targetY)
        withTransaction(\.disablesAnimations, true) {
            if abs(needed - reserve) > 0.5 { reserve = needed }
            if wasPinned, abs(scrollY - pinY) > 0.5 {
                position.scrollTo(y: pinY)
            }
        }
        if reduceMotion {
            withTransaction(\.disablesAnimations, true) { filter = next }
        } else {
            withAnimation(Theme.motion) { filter = next }
        }
    }
}

private struct HomePageGeometry: Equatable {
    var width: CGFloat
    var safeTop: CGFloat
}

private struct HomeScrollMetrics: Equatable {
    var contentOffsetY: CGFloat
    var topInset: CGFloat
    var containerHeight: CGFloat
}

/// The first section's title and Home's two round buttons: the buttons stay
/// fixed in the top safe-area bar while the title scrolls out.
private struct HomeTopBar: View {
    @Environment(MobileModel.self) private var model
    let showsRecent: Bool
    let filter: HomeFilter
    let top: HomeTop

    var body: some View {
        // The first section's title is the page's: the bar already
        // says Home, and the last button which vault it is.
        HStack(spacing: Theme.barSpacing) {
            Group {
                if showsRecent {
                    HomeRecentTitle()
                } else {
                    HomeBasesTitle(filter: filter)
                }
            }
            .font(HomeLook.pageTitle)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .modifier(HomeLeavingTitle(top: top))
            Spacer(minLength: 0)
            HStack(spacing: Theme.barSpacing) {
                RoundButton(systemImage: "slider.horizontal.3", label: String(localized: "Options")) { model.options.open(.home) }
                VaultSwitcher()
            }
            .dynamicTypeSize(...Theme.controlTypeLimit)
        }
        .padding(.trailing, Theme.barMargin)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { top.setBarHeight($0) }
    }
}

/// Scrolls the first title upward with the page and fades it out before it
/// meets the status bar or the rising collection tabs.
private struct HomeLeavingTitle: ViewModifier {
    let top: HomeTop

    func body(content: Content) -> some View {
        let fade = max(top.barHeight * 0.75, 1)
        let opacity = 1 - min(max(top.titleTravel / fade, 0), 1)
        content
            .opacity(opacity)
            .offset(y: -top.titleTravel)
            .allowsHitTesting(opacity > 0.2)
            .accessibilityHidden(opacity < 0.05)
    }
}

/// Tracks Home's scroll and where its collection tabs sit in the page.
/// Read only by the first title and the tabs so scrolling does not redraw
/// the rest of Home.
@MainActor
@Observable
final class HomeTop {
    /// How far the first title has scrolled out of the top bar (`0...barHeight`).
    private(set) var titleTravel: CGFloat = 0
    /// Where the tabs are while over the page, from the status bar's foot.
    private(set) var tabsY: CGFloat = 0
    /// How far the tabs have risen over the last `PageTop.climb` points (`0...1`).
    private(set) var rise: CGFloat = 0
    /// True once the tabs' slot inside the scroll view has been measured.
    private(set) var hasSlot = false
    /// Height of the top safe-area bar (buttons and first title).
    private(set) var barHeight: CGFloat = Theme.buttonSize
    /// Height of the tabs bar itself (`TabStrip` or `TabMenu`).
    private(set) var tabsHeight: CGFloat = PageTop.stripHeight

    @ObservationIgnored private(set) var scrollY: CGFloat = 0
    @ObservationIgnored private var safeTop: CGFloat?
    @ObservationIgnored private var slotY: CGFloat?
    @ObservationIgnored private var contentOffsetY: CGFloat = 0
    @ObservationIgnored private var topInset: CGFloat = 0
    /// Between the top bar and the dock.
    @ObservationIgnored private var containerHeight: CGFloat = 0
    @ObservationIgnored private var hasScroll = false

    /// Top of the tabs bar when pinned so its glass aligns with the buttons.
    private var pinnedY: CGFloat {
        (barHeight - tabsHeight) / 2
    }

    /// Scroll view's top inset without the temporary height `UIRefreshControl`
    /// adds while refreshing.
    private var baseTopInset: CGFloat {
        guard let safeTop else { return topInset }
        return min(topInset, safeTop + barHeight)
    }

    /// The scroll offset at which the collection tabs reach their pinned place.
    var pinScrollY: CGFloat {
        guard let slotY else { return 0 }
        return max(0, barHeight + slotY - pinnedY)
    }

    /// Minimum height below the tabs slot so the scroll view can stay at
    /// `targetScrollY` without clamping upward, capped at the visible height.
    func reserveHeight(for targetScrollY: CGFloat) -> CGFloat {
        guard targetScrollY > 0.5, let slotY, containerHeight > 0 else { return 0 }
        // A little more: the page's spring passes its end.
        let needed = containerHeight + targetScrollY - slotY - tabsHeight - HomeLook.bottomPadding + 16
        return min(max(0, needed), containerHeight)
    }

    /// Updates scroll geometry; returns true when the scroll view's container
    /// height changed (for example on rotation).
    @discardableResult
    func updateScroll(
        contentOffsetY: CGFloat, topInset: CGFloat, containerHeight: CGFloat
    ) -> Bool {
        let heightChanged = hasScroll && abs(self.containerHeight - containerHeight) > 0.5
        self.contentOffsetY = contentOffsetY
        self.topInset = topInset
        self.containerHeight = containerHeight
        hasScroll = true
        recompute()
        return heightChanged
    }

    func setSafeTop(_ value: CGFloat) {
        guard safeTop != value else { return }
        safeTop = value
        if hasScroll { recompute() }
    }

    func setBarHeight(_ value: CGFloat) {
        guard value > 0, abs(barHeight - value) > 0.5 else { return }
        barHeight = value
        recompute()
    }

    func setTabsHeight(_ value: CGFloat) {
        guard value > 0, abs(tabsHeight - value) > 0.5 else { return }
        tabsHeight = value
        recompute()
    }

    func setSlot(_ y: CGFloat, animated: Bool) {
        let isFirst = slotY == nil
        guard slotY.map({ abs($0 - y) > 0.5 }) ?? true else { return }
        slotY = y
        if !isFirst, animated {
            withAnimation(Theme.motion) { recompute() }
        } else {
            recompute()
        }
    }

    func clearSlot() {
        guard slotY != nil || hasSlot else { return }
        slotY = nil
        hasSlot = false
        if rise != 0 { rise = 0 }
    }

    private func recompute() {
        let scroll = hasScroll ? contentOffsetY + baseTopInset : 0
        scrollY = scroll

        let nextTravel = min(max(scroll, 0), barHeight)
        if titleTravel != nextTravel { titleTravel = nextTravel }

        guard let slotY else {
            if hasSlot { hasSlot = false }
            if rise != 0 { rise = 0 }
            return
        }
        let pinned = pinnedY
        let natural = barHeight + slotY - scroll
        let nextY = max(pinned, natural)
        let remaining = max(0, natural - pinned)
        let nextRise = 1 - min(max(remaining / PageTop.climb, 0), 1)
        if !hasSlot { hasSlot = true }
        if tabsY != nextY { tabsY = nextY }
        if rise != nextRise { rise = nextRise }
    }
}

/// What Home's sections share.
enum HomeLook {
    /// From the screen's edges to the titles, the folders and the cards.
    static let inset: CGFloat = Theme.margin + 4
    /// Space under the bases grid at the foot of the page.
    static let bottomPadding: CGFloat = 24
    /// Coordinate space of Home's scrolling content, for locating the tabs slot.
    static let scrollSpace = "homeContent"
    static let title = Font.title3.weight(.semibold)
    /// The first one, beside the page's buttons.
    static let pageTitle = Font.title2.weight(.bold)
}
