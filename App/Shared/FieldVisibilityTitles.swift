import VaultKit

/// A property's eye in a note, on the Mac and on iPhone.
extension FieldVisibility {
    /// Open when the property shows, crossed out when hidden.
    var symbol: String { self == .never ? "eye.slash" : "eye" }

    /// What the eye does, for its help and VoiceOver.
    var actionTitle: String { self == .never ? String(localized: "Show in Notes") : String(localized: "Hide in Notes") }

    /// The row under a note's properties that shows the hidden ones, or
    /// hides them again.
    static func toggleTitle(hidden count: Int, isShown: Bool) -> String {
        if count == 1 {
            return isShown ? String(localized: "Hide 1 property") : String(localized: "1 more property")
        }
        return isShown ? String(localized: "Hide \(count) properties") : String(localized: "\(count) more properties")
    }
}
