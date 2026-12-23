import SwiftUI

/// The app's look, chosen in Settings: the system's, or always light or
/// always dark. Each app sets it on itself (`apply`).
enum AppAppearance: String, CaseIterable, Identifiable {
    case auto, light, dark

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: String(localized: "Auto")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    /// The device's own look, the sun, the moon.
    var symbol: String {
        switch self {
        case .auto: Self.device
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    #if os(macOS)
    private static let device = "desktopcomputer"
    #else
    private static let device = "iphone"
    #endif

    /// The choice saved in Settings.
    static var saved: AppAppearance {
        UserDefaults.standard.string(forKey: "appearance").flatMap(AppAppearance.init(rawValue:)) ?? .auto
    }
}
