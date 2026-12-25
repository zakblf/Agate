import SwiftUI
import UIKit

/// The look is set on the app's windows, so sheets, menus and the keyboard
/// follow it.
extension AppAppearance {
    private var style: UIUserInterfaceStyle {
        switch self {
        case .auto: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    @MainActor
    func apply() {
        for window in Self.windows where window.overrideUserInterfaceStyle != style {
            window.overrideUserInterfaceStyle = style
        }
    }

    @MainActor
    static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    }
}

/// What the iPhone does with the accent color: a note's links and caret and
/// the switches take it. The windows' own tint is the text's color, in place
/// of iOS's blue, so an icon is never in the accent by accident: only what
/// is chosen, on, or the main action asks for it (`Theme.accent`).
extension AccentChoice {
    /// What SwiftUI draws in place of the accent color.
    var tint: Color {
        Color(uiColor: color)
    }

    /// Gives the system's switches the color too, sheets' included: the
    /// toggle style set on the app's root does not reach a sheet, where
    /// iOS would draw them green.
    @MainActor
    func apply() {
        Self.current = self
        UISwitch.appearance().onTintColor = switchTintColor
        func restyleEditors(_ view: UIView) {
            if let editor = view as? PastingTextView {
                editor.tintColor = color
                MarkdownStyler.style(editor)
            }
            for subview in view.subviews { restyleEditors(subview) }
        }
        for window in AppAppearance.windows {
            window.tintColor = .label
            restyleEditors(window)
        }
    }
}

extension View {
    /// The accent chosen in Settings on one of SwiftUI's controls that
    /// takes it: the default button, a switch.
    func accentTint() -> some View {
        tint(Theme.accent)
    }
}

/// The Home Screen's icon: the eight accent pebbles plus White and Black,
/// adaptive Ink is the app's own and the others its alternate icons.
extension AppIconChoice {
    /// Sets the icon, unless it is already the one shown. iOS tells the
    /// user each time it changes.
    @MainActor
    func apply(accent: AccentChoice) {
        let name = icon(for: accent).alternateIconName
        let app = UIApplication.shared
        guard app.supportsAlternateIcons else { return }
        // iOS keeps the picture of an alternate icon under its name: when
        // the icons are drawn again, the one shown is set afresh, once.
        let defaults = UserDefaults.standard
        let redrawn = defaults.integer(forKey: Self.artworkKey) != Self.artwork
        guard app.alternateIconName != name || (redrawn && name != nil) else {
            defaults.set(Self.artwork, forKey: Self.artworkKey)
            return
        }
        Task {
            if redrawn, app.alternateIconName == name { try? await app.setAlternateIconName(nil) }
            try? await app.setAlternateIconName(name)
            defaults.set(Self.artwork, forKey: Self.artworkKey)
        }
    }

    private static let artworkKey = "appIconArtwork"
}

extension AppIconOption {
    /// The name of this option's alternate icon; none for Ink, the app's
    /// own.
    var alternateIconName: String? {
        isDefaultAppIcon ? nil : "AppIcon-\(assetName)"
    }

    /// The picture of this icon in the Settings gallery.
    var pebbleImageName: String { "Pebble-\(assetName)" }
}
