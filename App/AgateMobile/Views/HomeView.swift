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
    @State private var width: CGFloat = 402
    @State private var position = ScrollPosition(edge: .top)
    /// The collection picked, by name; nil for every base.
    @State private var collection: String?

    var body: some View {
        let prefs = model.homePrefs
        // Nothing to say of a vault without notes: its bases do.
        let showsRecent = prefs.showsRecent && (!model.recentItems.isEmpty || model.isIndexing)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The first section's title is the page's: the bar already
                // says Home, and the last button which vault it is.
                HStack(spacing: Theme.barSpacing) {
                    Group {
                        if showsRecent {
                            HomeRecentTitle()
                        } else {
                            HomeBasesTitle(collection: collection)
                        }
                    }
                    .font(HomeLook.pageTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    RoundButton(systemImage: "slider.horizontal.3", label: String(localized: "Options")) {
                        model.options.open(.home)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.options.homeButton = $0 }
                    .becomesOptions()
                    VaultSwitcher()
                }
                .padding(.trailing, Theme.barMargin)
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
                        collection: $collection)
                }
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            // The notes take the skeleton's place in a fade.
            .animation(Theme.motion, value: model.recentItems.isEmpty)
            .animation(Theme.motion, value: showsRecent)
        }
        .scrollPosition($position)
        .onChange(of: router.topRequests) {
            withAnimation(Theme.motion) { position.scrollTo(edge: .top) }
        }
        .background(Theme.page)
        // The page's own width, not the folders', which follow it.
        .frame(minWidth: 0, maxWidth: .infinity)
        // A new page is first laid out with no width: folders drawn at that
        // size are a few pixels wide, and could stay blurry.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if $0 > 0 { width = $0 } }
    }
}

/// What Home's sections share.
enum HomeLook {
    /// From the screen's edges to the titles, the folders and the cards.
    static let inset: CGFloat = Theme.margin + 4
    static let title = Font.title3.weight(.semibold)
    /// The first one, beside the page's buttons.
    static let pageTitle = Font.title2.weight(.bold)
}
