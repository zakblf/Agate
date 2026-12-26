import AppKit
import VaultKit

/// A note's fields on its card, in the view's style, drawn the same on
/// cards, on the board's cards and in the list:
/// - `detailed`: each field's symbol and name, its value under them;
/// - `inline`: each value on its own line, after its field's symbol;
/// - `compact`: the values one after another, onto the next line when
///   the card is full.
/// A field the note has no value for does not show; nothing is drawn
/// past the card's edge.
@MainActor
enum CardFields {
    /// A field type's symbol, before its name or its value.
    static let symbolSize: CGFloat = 10
    /// Kept for a symbol and the space after it, so that the names and
    /// values after them line up, clear of it.
    static let symbolWidth: CGFloat = 19
    /// Between a field's name and its value, in `detailed`.
    static let nameSpacing: CGFloat = 5
    /// Between two values on a line, in `compact`.
    static let flowSpacing: CGFloat = 10
    /// Between a checkbox and its field's name.
    private static let boxSpacing: CGFloat = 6

    /// Between two fields down the card: in `detailed`, clearly more than
    /// between a name and its value, so each pair reads as one.
    static func spacing(_ style: FieldStyle) -> CGFloat {
        style == .detailed ? 10 : 6
    }

    /// The fields the note has a value for, in order.
    static func present(_ item: BaseItem, _ fields: [FieldDefinition]) -> [FieldDefinition] {
        fields.filter { ViewEngine.value(of: item, field: $0.id) != nil }
    }

    /// How tall the fields are, in `width`. `fields` are those the note has
    /// a value for (`present`).
    static func height(_ item: BaseItem, fields: [FieldDefinition], style: FieldStyle, width: CGFloat) -> CGFloat {
        guard !fields.isEmpty else { return 0 }
        let rows: [CGFloat]
        switch style {
        case .detailed:
            rows = fields.map { CellDrawing.lineHeight(CellDrawing.small) + nameSpacing + CellDrawing.fieldHeight($0.type) }
        case .inline:
            rows = fields.map { lineHeight($0.type) }
        case .compact:
            rows = flow(pieces(of: item, fields), width: width).lines
        }
        return rows.reduce(0, +) + spacing(style) * CGFloat(rows.count - 1)
    }

    /// Draws the fields from the top left corner `x`, `y`, within `width`.
    static func draw(
        _ item: BaseItem, fields: [FieldDefinition], style: FieldStyle, x: CGFloat, y: CGFloat, width: CGFloat,
        model: AppModel, images: ImageLoads?, dark: Bool, links: LinkTargets?
    ) {
        let maxX = x + width
        let gap = spacing(style)
        var y = y
        func valueOf(_ field: FieldDefinition) -> PropertyValue? { ViewEngine.value(of: item, field: field.id) }

        switch style {
        case .detailed:
            let nameHeight = CellDrawing.lineHeight(CellDrawing.small)
            for field in fields {
                guard let value = valueOf(field) else { continue }
                let nameMid = y + nameHeight / 2
                CellDrawing.drawSymbol(field.type.symbol, size: symbolSize, color: .secondaryLabelColor, x: x, midY: nameMid)
                CellDrawing.text(
                    field.name, font: CellDrawing.small, color: .secondaryLabelColor, x: x + symbolWidth, midY: nameMid, maxX: maxX)
                y += nameHeight + nameSpacing
                let height = CellDrawing.fieldHeight(field.type)
                drawValue(
                    value, item: item, field: field, model: model, images: images, dark: dark,
                    x: x, midY: y + height / 2, maxX: maxX, namesBox: false, links: links)
                y += height + gap
            }
        case .inline:
            for field in fields {
                guard let value = valueOf(field) else { continue }
                let height = lineHeight(field.type)
                let midY = y + height / 2
                // A checkbox stands where the symbol is, its name after it.
                if field.type == .checkbox {
                    drawValue(
                        value, item: item, field: field, model: model, images: images, dark: dark,
                        x: x, midY: midY, maxX: maxX, namesBox: true, links: links)
                } else {
                    CellDrawing.drawSymbol(field.type.symbol, size: symbolSize, color: .secondaryLabelColor, x: x, midY: midY)
                    drawValue(
                        value, item: item, field: field, model: model, images: images, dark: dark,
                        x: x + symbolWidth, midY: midY, maxX: maxX, namesBox: false, links: links)
                }
                y += height + gap
            }
        case .compact:
            let laid = flow(pieces(of: item, fields), width: width)
            var lineTop = y
            for (index, height) in laid.lines.enumerated() {
                let midY = lineTop + height / 2
                for placed in laid.pieces where placed.line == index {
                    let start = x + placed.x
                    drawCompact(
                        placed.piece, item: item, x: start, midY: midY, maxX: min(start + placed.piece.width, maxX),
                        model: model, images: images, dark: dark, links: links)
                }
                lineTop += height + gap
            }
        }
    }

    // MARK: Large rows

    /// Whether a large row of a List says the field on its gray line, with
    /// the note's other texts, rather than on its own under it.
    static func isPlain(_ type: FieldType) -> Bool {
        switch type {
        case .text, .date, .image, .link: true
        default: false
        }
    }

    static func plainText(_ item: BaseItem, _ field: FieldDefinition) -> String {
        guard let value = ViewEngine.value(of: item, field: field.id) else { return "" }
        return field.type == .date ? dateLabel(value) : value.nestedLine ?? value.textValue ?? ""
    }

    /// Whether a value is worth a place in a large row: a box left
    /// unchecked and no star at all are not.
    static func saysSomething(_ item: BaseItem, _ field: FieldDefinition) -> Bool {
        guard let value = ViewEngine.value(of: item, field: field.id) else { return false }
        switch field.type {
        case .checkbox: return value.boolValue == true
        case .rating: return value.stars > 0
        default: return true
        }
    }

    /// The size of the fields' values one after another on one line.
    static func lineSize(_ item: BaseItem, fields: [FieldDefinition]) -> NSSize {
        let pieces = pieces(of: item, fields)
        guard !pieces.isEmpty else { return .zero }
        return NSSize(
            width: pieces.reduce(flowSpacing * CGFloat(pieces.count - 1)) { $0 + $1.width },
            height: pieces.map(\.height).max() ?? 0)
    }

    /// Draws a List line's values side by side, `flowSpacing` apart, as
    /// `compact` does, ending at the line's trailing edge, and returns where
    /// they start. What does not fit in `maxWidth` is left out for a "…"
    /// at the end, so a value is never dropped unseen.
    static func drawList(
        _ item: BaseItem, fields: [FieldDefinition], end: CGFloat, maxWidth: CGFloat, midY: CGFloat,
        model: AppModel, images: ImageLoads?, dark: Bool, links: LinkTargets?
    ) -> CGFloat {
        guard maxWidth > 0 else { return end }
        let all = pieces(of: item, fields, showsUnsetCheckboxes: true)
        var line = Array(flow(all, width: maxWidth).pieces.prefix { $0.line == 0 })
        var valuesEnd = end
        if line.count < all.count {
            // Room kept for the "…" at the end.
            let more = ceil(CellDrawing.width(of: Self.more, font: CellDrawing.body))
            let room = maxWidth - more - flowSpacing
            line = room > 0 ? Array(flow(all, width: room).pieces.prefix { $0.line == 0 }) : []
            let moreX = end - more
            _ = CellDrawing.text(Self.more, font: CellDrawing.body, color: .secondaryLabelColor, x: moreX, midY: midY, maxX: end)
            valuesEnd = moreX - flowSpacing
            if line.isEmpty { return moreX }
        }
        guard let last = line.last else { return end }
        let start = valuesEnd - last.x - last.piece.width
        for placed in line {
            let x = start + placed.x
            let width = placed.piece.width
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: x, y: midY - 12, width: width, height: 24)).addClip()
            drawCompact(placed.piece, item: item, x: x, midY: midY, maxX: x + width,
                        model: model, images: images, dark: dark, links: links)
            NSGraphicsContext.restoreGraphicsState()
        }
        return start
    }

    /// What ends a List line whose values do not all fit.
    private static let more = "…"

    private static func drawCompact(
        _ piece: Piece, item: BaseItem, x: CGFloat, midY: CGFloat, maxX: CGFloat,
        model: AppModel, images: ImageLoads?, dark: Bool, links: LinkTargets?
    ) {
        if let label = piece.label {
            CellDrawing.chip(label, color: model.tagBaseColor(label), dark: dark, x: x, midY: midY, maxX: maxX)
            return
        }
        var valueX = x
        if showsSymbol(piece.field.type) {
            CellDrawing.drawSymbol(
                piece.field.type.symbol, size: symbolSize, color: .secondaryLabelColor, x: x, midY: midY)
            valueX += symbolWidth
        }
        drawValue(
            piece.value, item: item, field: piece.field, model: model, images: images, dark: dark,
            x: valueX, midY: midY, maxX: maxX, namesBox: true, links: links)
    }

    // MARK: Values

    /// A value, as `CellDrawing.fieldValue` draws it; a date without its
    /// calendar, which the field's symbol already is; a checkbox with its
    /// field's name after it when `namesBox`, as nothing else names it.
    @discardableResult
    private static func drawValue(
        _ value: PropertyValue, item: BaseItem, field: FieldDefinition, model: AppModel, images: ImageLoads?, dark: Bool,
        x: CGFloat, midY: CGFloat, maxX: CGFloat, namesBox: Bool, links: LinkTargets?
    ) -> CGFloat {
        switch field.type {
        case .date:
            return CellDrawing.text(dateLabel(value), font: CellDrawing.body, color: .labelColor, x: x, midY: midY, maxX: maxX)
        case .checkbox where namesBox:
            let box = CellDrawing.checkbox(isOn: value.boolValue == true, x: x, midY: midY)
            return CellDrawing.text(
                field.name, font: CellDrawing.body, color: .secondaryLabelColor, x: box.maxX + boxSpacing, midY: midY, maxX: maxX)
        default:
            return CellDrawing.fieldValue(
                value, item: item, field: field, model: model, images: images, dark: dark,
                x: x, midY: midY, maxX: maxX, onCard: true, links: links)
        }
    }

    private static func dateLabel(_ value: PropertyValue) -> String {
        value.textValue.flatMap(DateParsing.parse)?.shortLabel ?? value.textValue ?? ""
    }

    /// The height of a value's line in `inline` and `compact`.
    private static func lineHeight(_ type: FieldType) -> CGFloat {
        max(16, CellDrawing.fieldHeight(type))
    }

    /// Whether a value shows after its type's symbol in `compact`: chips,
    /// stars and boxes say what they are.
    private static func showsSymbol(_ type: FieldType) -> Bool {
        switch type {
        case .select, .multiSelect, .rating, .checkbox: false
        default: true
        }
    }

    /// How wide a value is drawn, with its symbol in `compact`.
    private static func width(of value: PropertyValue, field: FieldDefinition) -> CGFloat {
        let symbol = showsSymbol(field.type) ? symbolWidth : 0
        switch field.type {
        case .select:
            return chipWidth(value.textValue ?? "")
        case .rating:
            let count = CGFloat(field.starCount)
            let star = CellDrawing.symbol("star.fill", size: CellDrawing.starSize)?.size.width ?? CellDrawing.starSize
            return ceil(count * star + (count - 1) * 2)
        case .checkbox:
            return Theme.boxSize + boxSpacing + CellDrawing.width(of: field.name, font: CellDrawing.body)
        case .date:
            return symbol + CellDrawing.width(of: dateLabel(value), font: CellDrawing.body)
        case .image:
            return symbol + 28 + CellDrawing.width(of: ImageSource.label(for: value.textValue ?? ""), font: CellDrawing.body)
        case .url:
            let text = value.textValue ?? ""
            return symbol + CellDrawing.width(of: PropertyLink.label(for: text), font: CellDrawing.body)
        default:
            return symbol + CellDrawing.width(of: value.textValue ?? "", font: CellDrawing.body)
        }
    }

    /// A chip's width, as `CellDrawing.chip` draws it.
    private static func chipWidth(_ text: String) -> CGFloat {
        CellDrawing.width(of: text, font: CellDrawing.smallMedium) + 16
    }

    // MARK: Compact

    /// A value of the `compact` line: a field's, or one option of a
    /// Multi-select, which wraps on its own.
    private struct Piece {
        var field: FieldDefinition
        var value: PropertyValue
        /// The option, for a Multi-select's.
        var label: String?
        var width: CGFloat
        var height: CGFloat
    }

    private static func pieces(
        of item: BaseItem, _ fields: [FieldDefinition], showsUnsetCheckboxes: Bool = false
    ) -> [Piece] {
        fields.flatMap { field -> [Piece] in
            let fallback: PropertyValue? = showsUnsetCheckboxes && field.type == .checkbox && item.kind != .locked ? .bool(false) : nil
            guard let value = ViewEngine.value(of: item, field: field.id) ?? fallback else { return [] }
            if field.type == .multiSelect {
                return value.listValue.map { Piece(field: field, value: value, label: $0, width: chipWidth($0), height: 20) }
            }
            return [Piece(field: field, value: value, width: ceil(width(of: value, field: field)), height: lineHeight(field.type))]
        }
    }

    /// The pieces laid out in lines of `width`: where each starts, and each
    /// line's height. One too wide for a line takes a line, cut at its end.
    private static func flow(
        _ pieces: [Piece], width: CGFloat
    ) -> (pieces: [(piece: Piece, x: CGFloat, line: Int)], lines: [CGFloat]) {
        var placed: [(piece: Piece, x: CGFloat, line: Int)] = []
        var lines: [CGFloat] = []
        var x: CGFloat = 0
        for var piece in pieces {
            piece.width = min(piece.width, width)
            if lines.isEmpty || (x > 0 && x + piece.width > width) {
                lines.append(0)
                x = 0
            }
            placed.append((piece: piece, x: x, line: lines.count - 1))
            lines[lines.count - 1] = max(lines[lines.count - 1], piece.height)
            x += piece.width + flowSpacing
        }
        return (pieces: placed, lines: lines)
    }
}
