import Foundation
import VaultKit

/// What a table's totals line shows under a column: the sum of numbers,
/// the average rating, the boxes checked. Nil for other fields.
enum ColumnTotal {
    static func text(of items: [BaseItem], field: FieldDefinition) -> String? {
        let values = items.compactMap { ViewEngine.value(of: $0, field: field.id) }
        switch field.type {
        case .number:
            let numbers = values.compactMap(\.numberValue)
            guard !numbers.isEmpty else { return nil }
            return String(localized: "Sum ") + numbers.reduce(0, +).formatted(.number.precision(.fractionLength(0...2)))
        case .rating:
            let numbers = values.compactMap(\.numberValue)
            guard !numbers.isEmpty else { return nil }
            return String(localized: "Average ") + (numbers.reduce(0, +) / Double(numbers.count)).formatted(.number.precision(.fractionLength(0...1)))
        case .checkbox:
            return "\(values.filter { $0.boolValue == true }.count) checked"
        default:
            return nil
        }
    }

    /// The totals line's first cell.
    static func count(_ count: Int) -> String {
        Counts.items(count)
    }
}
