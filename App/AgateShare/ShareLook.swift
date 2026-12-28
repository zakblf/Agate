import SwiftUI
import UIKit
import VaultKit

// What the app's own files give the shared views (`Theme`, the controls)
// and the sheet leaves out: the extension has none of the app's
// appearance code, which reaches for the app's windows.

/// The look picked in Agate's Settings, which the app copies into the
/// app group (`AppGroup.shareLook`): the sheet matches the app.
@MainActor
enum ShareLook {
    static func apply() {
        let defaults = AppGroup.defaults
        if let accent = defaults?.string(forKey: "accentColor").flatMap(AccentChoice.init(rawValue:)) {
            AccentChoice.current = accent
        }
        if let isBoring = defaults?.object(forKey: "boringMode") as? Bool {
            PageTint.isBoring = isBoring
        }
    }

    /// Light, dark, or as the system.
    static var style: UIUserInterfaceStyle {
        switch AppGroup.defaults?.string(forKey: "appearance") {
        case "light": .light
        case "dark": .dark
        default: .unspecified
        }
    }
}
