import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, as the Mac's wall: their
/// kinds as tabs over it. Back and the title leave as the bar below folds,
/// the tabs going up to their place, and come back with it.
struct RecentScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    @State private var kind = WallKind.all

    var body: some View {
        ScrollView {
            Group {
                if model.recentItems.isEmpty, model.isIndexing {
                    // Still reading the vault: saying it is empty would be
                    // wrong.
                    HomeSkeleton()
                } else {
                    HomeWall(kind: kind, prefs: model.homePrefs)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
        }
        .refreshable { await model.reloadEverything() }
        .safeAreaBar(edge: .top, spacing: 8) {
            TabStrip(
                WallKind.allCases.map { TabItem(id: $0, title: $0.title, icon: .symbol($0.symbol)) },
                selection: $kind
            )
            .padding(.top, 6)
        }
        .background(Theme.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // On the left, right after Back, as a base's name.
            ToolbarItem(placement: .topBarLeading) {
                Text("Recent")
                    .font(.headline)
                    .fixedSize()
                    // Gone before the bar carries it over the tabs.
                    .opacity(isScrolledDown ? 0 : 1)
                    .animation(isScrolledDown ? .easeOut(duration: 0.06) : Theme.quick, value: isScrolledDown)
                    .accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) { RecentOptionsMenu() }
        }
        .toolbarVisibility(isScrolledDown ? .hidden : .visible, for: .navigationBar)
        .background(BackSwipe())
        .onChange(of: kind) { model.dockFold.open() }
    }

    /// Itself, not a page opened over it.
    private var isScrolledDown: Bool { model.dockFold.isFolded && router.path.last == .recent }
}
