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
    var singleLine = false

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
            if singleLine {
                // A List's line: the values that fit, then "…" for the
                // rest, as on the Mac, never one cut off unseen.
                OneLineWithMore(spacing: 10) {
                    compactFields
                    Text(verbatim: "…")
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .clipped()
            } else {
                FlowLayout(spacing: 10, lineSpacing: 6) { compactFields }
            }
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
                    FieldValueView(item: item, field: field, showsUnsetCheckbox: singleLine)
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

/// Lays its subviews out on one line, `spacing` apart, but the last one,
/// a "…": as many of the others as fit whole, then the "…" if some are
/// left out. Those left out are placed outside the line, which the caller
/// clips. A List's values on iPhone, as `CardFields.drawList` on the Mac.
struct OneLineWithMore: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let line = fit(subviews, width: proposal.width)
        return CGSize(width: line.width, height: line.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let line = fit(subviews, width: bounds.width)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let shown = line.shown.contains(index)
            let size = subview.sizeThatFits(.unspecified)
            let place = shown ? CGPoint(x: x, y: bounds.midY) : CGPoint(x: bounds.maxX + 10_000, y: bounds.midY)
            subview.place(at: place, anchor: .leading, proposal: ProposedViewSize(size))
            if shown { x += size.width + spacing }
        }
    }

    /// Which subviews show in `width`, and the line's size.
    private func fit(_ subviews: Subviews, width: CGFloat?) -> (shown: Set<Int>, width: CGFloat, height: CGFloat) {
        guard let moreIndex = subviews.indices.last else { return ([], 0, 0) }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let values = Array(subviews.indices.dropLast())
        let all = values.reduce(CGFloat(0)) { $0 + sizes[$1].width } + spacing * CGFloat(max(values.count - 1, 0))
        let height = sizes.map(\.height).max() ?? 0
        guard let width, all > width else { return (Set(values), all, height) }
        // Not all fit: keep room for the "…".
        let room = width - sizes[moreIndex].width - spacing
        var shown: Set<Int> = []
        var used: CGFloat = 0
        for index in values {
            let next = used + (shown.isEmpty ? 0 : spacing) + sizes[index].width
            guard next <= room else { break }
            shown.insert(index)
            used = next
        }
        shown.insert(moreIndex)
        let total = used + (shown.count > 1 ? spacing : 0) + sizes[moreIndex].width
        return (shown, min(total, width), height)
    }
}

