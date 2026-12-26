import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, as the Mac's wall: their
/// kinds as tabs over it, which rise to the page's name as a base's views.
struct RecentScreen: View {
    @Environment(MobileModel.self) private var model
    @State private var top = PageTop()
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
        .background { PageTopFollower(top: top, page: .recent) }
        // Another kind starts at its top, the tabs where they are.
        .onChange(of: kind) { Task { await top.startOver(in: model) } }
        .safeAreaInset(edge: .top, spacing: 8) {
            TabStrip(
                WallKind.allCases.map { TabItem(id: $0, title: $0.title, icon: .symbol($0.symbol)) },
                selection: $kind
            )
            .risingTabs(top, buttons: 1)
        }
        .background(Theme.page)
        .safeAreaBar(edge: .top, spacing: 0) {
            PageTopLine(top: top) {
                Text("Recent")
            } buttons: {
                RecentOptionsMenu()
            }
        }
        // The page's own line in its place.
        .toolbarVisibility(.hidden, for: .navigationBar)
        .background(BackSwipe())
    }
}
