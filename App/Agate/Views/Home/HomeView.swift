import SwiftUI
import VaultKit

/// Home, as the iPhone's: the last notes in a row of cards, whose title
/// opens them all (`RecentPage`), then every base as a folder.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    var body: some View {
        @Bindable var window = window
        let prefs = model.homePrefs
        let notes = Array(model.recentNotes(.all).prefix(10))
        // Nothing to say of a vault without notes: its bases do.
        let showsRecent = prefs.showsRecent && !notes.isEmpty
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if showsRecent {
                    HomeRecent(notes: notes, prefs: prefs)
                        .transition(.opacity)
                }
                HomeBases(folderWidth: prefs.folderColumns == 2 ? 150 : 112, filter: $window.homeFilter)
                    .padding(.horizontal, HomeLook.inset)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .padding(.bottom, 60)
            .animation(Theme.motion, value: showsRecent)
            .animation(Theme.motion, value: prefs)
        }
        .scrollIndicators(.never)
        .defaultScrollAnchor(.top)
        .background(Theme.page)
    }
}

/// What Home's sections share.
enum HomeLook {
    /// From the page's edges to the titles, the folders and the cards.
    static let inset: CGFloat = 24
}
