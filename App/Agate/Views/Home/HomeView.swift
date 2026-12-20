import AppKit
import SwiftUI
import VaultKit

/// Home: the favorite bases, then the vault's notes on the
/// wall, of the kind picked in the toolbar's views bar, as Home's settings
/// in Options show them.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 80
            let prefs = model.homePrefs
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.favoriteBases.isEmpty, prefs.showsFavorites {
                        header("Favorites")
                            .homeEntrance(0)
                        HomeFavorites()
                            .padding(.bottom, 38)
                    }
                    header(kindTitle)
                        .homeEntrance(2)
                    // The columns the settings ask for, as many as the
                    // width holds at 170 points each, three at least.
                    WallGrid(kind: kind, columns: min(prefs.columns, max(3, Int(width / 170))), spacing: prefs.spacing, firstIndex: 3)
                }
                .frame(width: width, alignment: .leading)
                .padding(.top, 26)
                .padding(.bottom, 60)
                .frame(maxWidth: .infinity)
                .animation(Theme.motion, value: prefs)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.top)
        }
        .background(Theme.page)
    }

    private var kind: WallKind { WallKind(rawValue: window.homeKind) ?? .all }

    private var kindTitle: String {
        switch kind {
        case .all: return String(localized: "Recent")
        case .pictures: return "Pictures"
        case .notes: return "Notes"
        case .files: return "Files"
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.secondaryText)
            .padding(.leading, 2)
            .padding(.bottom, 14)
            .contentTransition(.opacity)
            .animation(Theme.quick, value: text)
    }
}
