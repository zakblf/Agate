import SwiftUI
import VaultKit

/// The vault's recent notes on their own page, as the Mac's wall: their
/// kinds as tabs over it. Back and the title leave as it scrolls down, the
/// tabs going up to their place, and come back as it scrolls up.
struct RecentScreen: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken
    @State private var kind = WallKind.all
    @State private var showsBar = true
    /// Where the scroll last turned back: it takes a little way from there
    /// to hide the bar, or to show it.
    @State private var turn = CGFloat.zero

    private struct Place: Equatable {
        /// Within the page, a bounce past its ends left out.
        var y: CGFloat
        var top: CGFloat
    }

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
        .onScrollGeometryChange(for: Place.self) { scroll in
            let top = -scroll.contentInsets.top
            let end = scroll.contentSize.height + scroll.contentInsets.bottom - scroll.containerSize.height
            return Place(y: min(max(scroll.contentOffset.y, top), max(end, top)), top: top)
        } action: { _, place in
            follow(place)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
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
                    .accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .toolbarVisibility(showsBar ? .visible : .hidden, for: .navigationBar)
        .background(BackSwipe())
        .onChange(of: kind) { show(true) }
    }

    private func follow(_ place: Place) {
        turn = showsBar ? min(turn, place.y) : max(turn, place.y)
        if showsBar, place.y - turn > 24, place.y - place.top > 60, !isSpoken {
            show(false)
        } else if !showsBar, turn - place.y > 24 || place.y - place.top < 1 {
            show(true)
        } else {
            return
        }
        turn = place.y
    }

    private func show(_ isShown: Bool) {
        withAnimation(Theme.motion) { showsBar = isShown }
    }
}
