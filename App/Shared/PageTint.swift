import SwiftUI

/// Boring Mode, from Settings › Appearance. On, the default, the page is
/// the system's white or black. Off, the accent color tints it: mixed at
/// 10% into the page, in light and dark mode, the same dose for the eight
/// colors so each tints as much as the others. Ink uses a softer dose
/// (4% paper gray in light mode, 8% matte charcoal in dark mode). What is
/// white in light mode over the page stays pure white so chosen controls
/// keep clear contrast. Cards, fields and fills are translucent grays that
/// take the tint on their own, as the chosen option in dark mode; glass and
/// the accent stay as they are.
enum PageTint {
    /// How much of a color accent goes into the page, in light then dark mode.
    static let lightAmount: CGFloat = 0.10
    static let darkAmount: CGFloat = 0.10
    /// Softer paper / charcoal dose for Ink (light #F5F5F5, dark #141414).
    static let inkLightAmount: CGFloat = 0.04
    static let inkDarkAmount: CGFloat = 0.08
    /// The choice saved in Settings; on for none.
    static var savedBoring: Bool {
        UserDefaults.standard.object(forKey: "boringMode") as? Bool ?? true
    }

    /// Whether Boring Mode is on. A view that reads it is drawn again when
    /// it changes.
    @MainActor static var isBoring: Bool {
        get { PageTintState.shared.isBoring }
        set {
            PageTintState.shared.isBoring = newValue
            drawn.isBoring = newValue
        }
    }

    /// What AppKit and UIKit draw the page with as they resolve it, kept
    /// apart from the observed state so a color's provider can read it from
    /// any thread. Written on the main actor only, as the state changes.
    nonisolated(unsafe) static var drawn = (isBoring: savedBoring, accent: AccentChoice.saved)

    /// The page out of Boring Mode: the accent mixed into `base`, the
    /// system's own.
    static func page(over base: PlatformColor, dark: Bool, accent: AccentChoice) -> PlatformColor {
        let amount = accent.isMonochrome
            ? (dark ? inkDarkAmount : inkLightAmount)
            : (dark ? darkAmount : lightAmount)
        let tint = accent.color(dark: dark)
        #if os(macOS)
        let base = base.usingColorSpace(.sRGB) ?? base
        let resolvedTint = tint.usingColorSpace(.sRGB) ?? tint
        return base.blended(withFraction: amount, of: resolvedTint) ?? base
        #else
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        base.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        tint.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
            blue: b1 + (b2 - b1) * amount, alpha: a1)
        #endif
    }
}

/// Where Boring Mode is kept, observed so the views follow it.
@MainActor @Observable
private final class PageTintState {
    static let shared = PageTintState()
    var isBoring = PageTint.savedBoring
}
