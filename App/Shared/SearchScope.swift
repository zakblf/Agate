import Foundation
import VaultKit

/// What search finds: the scopes of ⌘K on the Mac and of Search on the
/// iPhone.
enum SearchScope: CaseIterable {
    case all, pictures, notes, bases

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .pictures: String(localized: "Pictures")
        case .notes: String(localized: "Notes")
        case .bases: String(localized: "Bases")
        }
    }
}

extension BaseItem {
    /// Shown by its picture, an image or a PDF's first page.
    var isPicture: Bool { kind == .image || kind == .pdf }
}
