import SwiftUI
import VaultKit

/// Where a tab's navigation stack can go.
enum Route: Hashable {
    case base(String)
    case note(String)
    /// Every chat, from the Chat tab.
    case chats
}

/// The navigation path of one tab, shared with the rows that push.
@MainActor
@Observable
final class Router {
    var path: [Route]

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
            case .base(let id): BaseScreen(baseID: id)
            case .note(let path): NoteScreen(path: path)
            case .chats: ChatHistoryScreen()
            }
        }
    }
}

/// Home, titled with the vault's name: the favorite bases as folders,
/// then the recent notes on a wall, as on the Mac.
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

/// Home's page, apart from its navigation: search shows it blurred
/// behind its results.
struct HomePage: View {
    @Environment(MobileModel.self) private var model
    @State private var kind = WallKind.all
    @State private var showsOptions = false

    var body: some View {
        let prefs = model.homePrefs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The vault's name is the page's title, and its menu moves
                // to another vault; the tab bar already says Home.
                HStack(alignment: .center, spacing: 10) {
                    VaultSwitcher()
                    Spacer(minLength: 8)
                    RoundButton(systemImage: "slider.horizontal.3", label: String(localized: "Options")) {
                        showsOptions = true
                    }
                    RoundButton(systemImage: "gearshape", label: String(localized: "Settings")) {
                        model.showsSettings = true
                    }
                }
                .padding(.horizontal, Theme.margin + 4)
                .padding(.top, 8)
                SyncIndicator()
                    .padding(.horizontal, Theme.margin + 4)
                    .padding(.top, 10)
                VStack(alignment: .leading, spacing: 0) {
                    if prefs.showsFavorites, !model.favoriteBases.isEmpty {
                        heading(String(localized: "Favorites"))
                        HomeFolders()
                            .padding(.bottom, 30)
                    }
                    heading(String(localized: "Recent"))
                    HomeKindTabs(kind: $kind)
                        .padding(.bottom, 14)
                    recent(prefs)
                }
                .padding(.top, 18)
                .padding(.bottom, 24)
                // The notes take the skeleton's place in a fade.
                .animation(Theme.motion, value: model.recentItems.isEmpty)
            }
        }
        .background(Theme.page)
        .sheet(isPresented: $showsOptions) { HomeOptionsSheet() }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .padding(.horizontal, Theme.margin + 4)
            .padding(.bottom, 12)
    }

    @ViewBuilder
    private func recent(_ prefs: HomePrefs) -> some View {
        if model.recentItems.isEmpty, model.isIndexing {
            // Still reading the vault: saying it is empty would be wrong.
            HomeSkeleton()
        } else if model.recentItems.isEmpty {
            Group {
                if model.allBases.isEmpty {
                    EmptyState(
                        systemImage: "square.stack",
                        message: String(localized: "No bases yet. Create one in the Bases tab."))
                } else {
                    EmptyState(
                        systemImage: "doc",
                        message: String(localized: "No notes yet. Open a base and tap +."))
                }
            }
            .padding(.top, 24)
        } else {
            HomeWall(kind: kind, prefs: prefs)
                .padding(.horizontal, Theme.margin)
                .transition(.opacity)
        }
    }
}

/// The kinds of notes the wall shows, as a base's views: tabs on one
/// glass capsule, the open one on a lighter capsule.
private struct HomeKindTabs: View {
    @Binding var kind: WallKind
    @Namespace private var namespace

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassTabs {
                ForEach(WallKind.allCases, id: \.self) { item in
                    CapsuleTab(title: item.title, icon: .symbol(item.symbol), isSelected: item == kind, namespace: namespace) {
                        // The spring the views move on.
                        withAnimation(Theme.motion) { kind = item }
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.vertical, 4)
        }
        .scrollClipDisabled()
    }
}

/// The shape Home's notes take once they are read, in gray, while a vault
/// is read for the first time: two columns of cards. It shows only after
/// a moment, so a quick read does not flash it, and breathes slowly unless
/// motion is reduced.
private struct HomeSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isDim = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            column([150, 210, 120])
            column([220, 130, 180])
        }
        .padding(.horizontal, Theme.margin)
        .opacity(isShown ? (isDim ? 0.55 : 1) : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading recent notes")
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(Theme.motion) { isShown = true }
            guard !reduceMotion else { return }
            // One finite animation at a time, not `repeatForever`: a
            // transition waits for the animations under it to end (see the
            // Mac's HomeSkeleton).
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.9)) { isDim.toggle() }
                try? await Task.sleep(for: .milliseconds(900))
            }
        }
        .transition(.opacity)
    }

    private func column(_ heights: [CGFloat]) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(heights.enumerated()), id: \.offset) { _, height in
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.fill)
                    .frame(height: height)
            }
        }
    }
}
