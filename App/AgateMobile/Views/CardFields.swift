import SwiftUI
import VaultKit

/// A note's fields on its card, in the view's style, as on the Mac: each
/// field's symbol and name over its value (`detailed`), each value after
/// its type's symbol (`inline`), or the values one after another, onto
/// the next line when the card is full (`compact`). A field the note has no
/// value for keeps its place, a dash in light gray for its value; a checkbox
/// shows its empty box. The start of the note's text (`ShownFields.content`)
/// is a field too, in lines of its own.
struct CardFields: View {
    let item: BaseItem
    let fields: [FieldDefinition]
    let style: FieldStyle
    /// How many lines the text takes at most.
    let textLimit: Int

    /// The fields the note's card shows: all those of a note that can have
    /// values, its text when it has any.
    static func shown(_ item: BaseItem, _ fields: [FieldDefinition]) -> [FieldDefinition] {
        fields.filter { field in
            if isText(field) { return !item.plainExcerpt.isEmpty }
            return item.takesValues || ViewEngine.value(of: item, field: field.id) != nil
        }
    }

    private static func isText(_ field: FieldDefinition) -> Bool { field.id == ShownFields.content.id }

    var body: some View {
        switch style {
        case .detailed:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(fields) { field in
                    if Self.isText(field) {
                        text
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                symbol(field)
                                Text(field.name)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            value(field)
                        }
                    }
                }
            }
        case .inline:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(fields) { field in
                    if Self.isText(field) {
                        text
                    } else {
                        line(field, showsSymbol: true, spacing: 6)
                    }
                }
            }
        case .compact:
            // The text takes whole lines, between the fields before it and
            // those after.
            let place = fields.firstIndex { Self.isText($0) }
            VStack(alignment: .leading, spacing: 6) {
                flow(fields[..<(place ?? fields.endIndex)])
                if let place {
                    text
                    flow(fields[(place + 1)...])
                }
            }
        }
    }

    @ViewBuilder
    private func flow(_ fields: ArraySlice<FieldDefinition>) -> some View {
        if !fields.isEmpty {
            FlowLayout(spacing: 10, lineSpacing: 6) {
                // Chips say what they are.
                ForEach(fields) { line($0, showsSymbol: !$0.type.hasOptions, spacing: 5) }
            }
        }
    }

    /// A value after its field's symbol. A checkbox stands where the symbol
    /// is, its name after it.
    private func line(_ field: FieldDefinition, showsSymbol: Bool, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            if field.type == .checkbox {
                value(field)
                Text(field.name)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            } else {
                if showsSymbol || isMissing(field) {
                    symbol(field)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                value(field)
            }
        }
    }

    /// Whether a dash stands for its value, or an empty box.
    private func isMissing(_ field: FieldDefinition) -> Bool {
        ViewEngine.value(of: item, field: field.id) == nil
    }

    @ViewBuilder
    private func value(_ field: FieldDefinition) -> some View {
        if isMissing(field), field.type == .checkbox {
            CheckBox(isOn: false, size: 14)
        } else if isMissing(field) {
            Text(verbatim: FieldDefinition.noValue)
                .font(.caption)
                .foregroundStyle(Theme.tertiaryText)
                .accessibilityLabel(Text("Empty"))
        } else {
            FieldValueView(item: item, field: field)
        }
    }

    private var text: some View {
        Text(item.plainExcerpt)
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(textLimit)
            .lineSpacing(3)
            .multilineTextAlignment(.leading)
    }

    /// The field type's symbol, in a column of its own so the names and
    /// values after it line up.
    private func symbol(_ field: FieldDefinition) -> some View {
        Image(systemName: field.symbol)
            .imageScale(.small)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}
