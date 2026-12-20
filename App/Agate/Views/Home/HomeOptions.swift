import SwiftUI
import VaultKit

// Home's settings (HomePrefs, shared with the iPhone), in the Options
// panel when Home is open: the wall's columns and spacing, whether the
// favorites show, what the wall is sorted by, and what its cards say.
// Kept for each vault, applied at once.

extension AppModel {
    /// The open vault's Home settings.
    var homePrefs: HomePrefs {
        get { HomePrefsStore.shared.prefs(for: store?.root.path ?? "") }
        set { HomePrefsStore.shared.set(newValue, for: store?.root.path ?? "") }
    }

    /// Every note of the open bases.
    var homeAllItems: [BaseItem] {
        sidebar.flatMap(\.allNodes)
            .filter { $0.isBase && $0.isOpen }
            .flatMap { session?.content(of: $0.id).items ?? [] }
            .filter { !$0.isClosed }
    }
}

/// The Options panel on Home: lines
/// with a symbol, a title and their control on the right.
struct HomeOptionsPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let prefs = model.homePrefs
        VStack(alignment: .leading, spacing: 4) {
            PanelGroup(isFirst: true) {
                slider(String(localized: "Columns"), symbol: "square.grid.3x2", value: Double(prefs.columns), in: 3...6, step: 1,
                       isDefault: prefs.columns == HomePrefs().columns) {
                    $0.columns = Int($1)
                } reset: {
                    $0.columns = HomePrefs().columns
                }
                slider(String(localized: "Spacing"), symbol: "arrow.left.and.right", value: prefs.spacing, in: 8...24, step: 2,
                       isDefault: prefs.spacing == HomePrefs().spacing) {
                    $0.spacing = $1
                } reset: {
                    $0.spacing = HomePrefs().spacing
                }
                picker(String(localized: "Sort By"), symbol: "arrow.up.arrow.down", HomePrefs.Sort.allCases, \.sort) { $0.title }
            }

            PanelGroup {
                toggle(String(localized: "Show Favorites"), symbol: "star", \.showsFavorites)
            }

            PanelGroup {
                SectionTitle(String(localized: "Cards Show"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                toggle(String(localized: "Title"), symbol: "textformat", \.showsTitle)
                toggle(String(localized: "Base"), symbol: "square.stack", \.showsBase)
                toggle(String(localized: "Date"), symbol: "calendar", \.showsDate)
                toggle(String(localized: "Excerpt"), symbol: "text.alignleft", \.showsExcerpt)
            }
        }
        .panelPage()
    }

    private func update(_ change: (inout HomePrefs) -> Void) {
        var prefs = model.homePrefs
        change(&prefs)
        withAnimation(Theme.motion) { model.homePrefs = prefs }
    }

    /// A line with a slider, as Cover Size, then a button that puts its
    /// default back.
    private func slider(
        _ title: String, symbol: String, value: Double, in range: ClosedRange<Double>, step: Double, isDefault: Bool,
        set: @escaping (inout HomePrefs, Double) -> Void, reset: @escaping (inout HomePrefs) -> Void
    ) -> some View {
        PanelLine(symbol: symbol) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            AgateSlider(value: value, range: range, step: step) { new in update { set(&$0, new) } }
            // As Text Size's in Settings: always there, dimmed at the
            // default.
            Button {
                update(reset)
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.secondaryText)
            .help(String(localized: "Reset"))
            .accessibilityLabel(String(localized: "Reset"))
            .disabled(isDefault)
        }
        .padding(.horizontal, 8)
    }

    /// A line with a choice among a few, as Cover Format.
    private func picker<Value: Hashable>(
        _ title: String, symbol: String, _ options: [Value], _ path: WritableKeyPath<HomePrefs, Value>,
        name: @escaping (Value) -> String
    ) -> some View {
        PanelLine(symbol: symbol) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            CapsulePicker(options, selection: Binding(
                get: { model.homePrefs[keyPath: path] },
                set: { value in update { $0[keyPath: path] = value } }), title: name)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
    }

    private func toggle(_ title: String, symbol: String, _ path: WritableKeyPath<HomePrefs, Bool>) -> some View {
        PanelToggle(title: title, symbol: symbol, isOn: model.homePrefs[keyPath: path]) {
            update { $0[keyPath: path].toggle() }
        }
    }
}
