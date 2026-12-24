import SwiftUI
import VaultKit

/// A note's fields on its card, in the view's style, as on the Mac: each
/// field's symbol and name over its value (`detailed`), each value after
/// its type's symbol (`inline`), or the values one after another, onto
/// the next line when the card is full (`compact`). `fields` are those the
/// note has a value for.
struct CardFields: View {
    let item: BaseItem
    let fields: [FieldDefinition]
    let style: FieldStyle
    /// Whether an unset checkbox shows, as in a List.
    var showsUnsetCheckboxes = false

    /// The fields among `fields` the note has a value for.
    static func present(
        _ item: BaseItem, _ fields: [FieldDefinition], showsUnsetCheckboxes: Bool = false
    ) -> [FieldDefinition] {
        fields.filter {
            ViewEngine.value(of: item, field: $0.id) != nil
                || (showsUnsetCheckboxes && $0.type == .checkbox && item.kind != .locked)
        }
    }

    var body: some View {
        switch style {
        case .detailed:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(fields) { field in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            symbol(field)
                            Text(field.name)
                                .lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        FieldValueView(item: item, field: field)
                    }
                }
            }
        case .inline:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(fields) { field in
                    HStack(spacing: 6) {
                        // A checkbox stands where the symbol is, its name
                        // after it; a date has its own calendar.
                        if field.type == .checkbox {
                            FieldValueView(item: item, field: field)
                            Text(field.name)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                        } else if field.type == .date {
                            FieldValueView(item: item, field: field)
                        } else {
                            symbol(field)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                            FieldValueView(item: item, field: field)
                        }
                    }
                }
            }
        case .compact:
            FlowLayout(spacing: 10, lineSpacing: 6) { compactFields }
        }
    }

    private var compactFields: some View {
        ForEach(fields) { field in
            HStack(spacing: 5) {
                switch field.type {
                // Chips, stars and dates say what they are.
                case .select, .multiSelect, .rating, .date:
                    FieldValueView(item: item, field: field)
                case .checkbox:
                    FieldValueView(item: item, field: field, showsUnsetCheckbox: showsUnsetCheckboxes)
                    Text(field.name)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                default:
                    symbol(field)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                    FieldValueView(item: item, field: field)
                }
            }
        }
    }

    /// The field type's symbol, in a column of its own so the names and
    /// values after it line up.
    private func symbol(_ field: FieldDefinition) -> some View {
        Image(systemName: field.type.symbol)
            .imageScale(.small)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}
