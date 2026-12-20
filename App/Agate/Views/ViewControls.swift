import Foundation

extension Array {
    /// nil for an empty array, as optional lists are saved in `base.json`.
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
