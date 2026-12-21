import Foundation
import Observation

/// The offer to load web images, made beside a view's Options when its
/// covers are on the web and this device does not load them: turned on,
/// or declined for good with Don't Show Again. Both are kept in the user
/// defaults, so Settings' switch and the offer stay as one.
@MainActor @Observable
final class WebImagesOffer {
    static let shared = WebImagesOffer()
    /// Declined on this device, until web images are turned on in Settings.
    static let declinedKey = "declinesWebImagesOffer"

    private(set) var loadsWebImages = WebImageStore.isEnabled
    private(set) var isDeclined = UserDefaults.standard.bool(forKey: declinedKey)

    /// Whether the offer may show: web images off, and not declined.
    var isOpen: Bool { !loadsWebImages && !isDeclined }

    private init() {
        // Settings writes the same defaults: heard here as they change.
        _ = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { WebImagesOffer.shared.read() }
        }
    }

    func turnOn() {
        UserDefaults.standard.set(true, forKey: WebImageStore.enabledKey)
        read()
    }

    func decline() {
        UserDefaults.standard.set(true, forKey: Self.declinedKey)
        read()
    }

    private func read() {
        let loads = WebImageStore.isEnabled
        // Turned on since, in Settings or here: a no given before is
        // forgotten, so the button comes back once they are off again.
        if loads, !loadsWebImages, UserDefaults.standard.bool(forKey: Self.declinedKey) {
            UserDefaults.standard.removeObject(forKey: Self.declinedKey)
        }
        let declined = UserDefaults.standard.bool(forKey: Self.declinedKey)
        if loads != loadsWebImages { loadsWebImages = loads }
        if declined != isDeclined { isDeclined = declined }
    }
}
