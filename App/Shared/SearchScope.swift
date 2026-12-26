import Foundation
import VaultKit

/// What search finds, on both devices: the kinds of Recent, then the bases.
enum SearchScope: CaseIterable {
    case all, pictures, notes, files, bases

    var title: String { kind?.title ?? String(localized: "Bases") }
    var symbol: String { kind?.symbol ?? "square.stack" }

    /// Whether a note is found in it.
    func holds(_ item: BaseItem) -> Bool { kind?.holds(item) ?? false }

    /// Recent's own, but for the bases.
    private var kind: RecentKind? {
        switch self {
        case .all: .all
        case .pictures: .pictures
        case .notes: .notes
        case .files: .files
        case .bases: nil
        }
    }
}

extension BaseItem {
    /// Shown by its picture, an image or a PDF's first page.
    var isPicture: Bool { kind == .image || kind == .pdf }
}
