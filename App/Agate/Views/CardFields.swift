import AppKit
import VaultKit

/// A note's fields on its card, in the view's style, drawn the same on
/// cards and on the board's cards (a List's lines have `ListPill`):
/// - `detailed`: each field's symbol and name, its value under them;
/// - `inline`: each value on its own line, after its field's symbol;
/// - `compact`: the values one after another, onto the next line when
///   the card is full.
/// A field the note has no value for keeps its place, a dash in light gray
/// for its value; a checkbox shows its empty box. The start of
/// the note's text (`ShownFields.content`) is a field too, in lines of its
/// own. Nothing is drawn past the card's edge.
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

    /// The start of the text, at the size of a value.
    static let textFont = CellDrawing.body
    private static let textLineSpacing: CGFloat = 3

    /// The fields the note's card shows, in order: all those of a note that
    /// can have values, its text when it takes any line.
    static func shown(_ item: BaseItem, _ fields: [FieldDefinition], textLines: Int) -> [FieldDefinition] {
        fields.filter { field in
            if isText(field) { return textLines > 0 }
            return item.takesValues || ViewEngine.value(of: item, field: field.id) != nil
        }
    }

    static func isText(_ field: FieldDefinition) -> Bool { field.id == ShownFields.content.id }

    private static func textHeight(_ lines: Int) -> CGFloat {
        CGFloat(lines) * CellDrawing.lineHeight(textFont) + textLineSpacing * CGFloat(max(0, lines - 1))
    }

    /// How tall the fields are, in `width`. `fields` are those the card
    /// shows (`shown`), the text on `textLines` lines.
    static func height(
        _ item: BaseItem, fields: [FieldDefinition], textLines: Int, style: FieldStyle, width: CGFloat
    ) -> CGFloat {
        guard !fields.isEmpty else { return 0 }
        let rows: [CGFloat]
        switch style {
        case .detailed:
            let name = CellDrawing.lineHeight(CellDrawing.small) + nameSpacing
            rows = fields.map { isText($0) ? textHeight(textLines) : name + CellDrawing.fieldHeight($0.type) }
        case .inline:
            rows = fields.map { isText($0) ? textHeight(textLines) : lineHeight($0.type) }
        case .compact:
            rows = flow(pieces(of: item, fields, textLines: textLines), width: width).lines
        }
        return rows.reduce(0, +) + spacing(style) * CGFloat(rows.count - 1)
    }

    /// Draws the fields from the top left corner `x`, `y`, within `width`.
    static func draw(
        _ item: BaseItem, fields: [FieldDefinition], textLines: Int, style: FieldStyle,
        x: CGFloat, y: CGFloat, width: CGFloat,
        model: AppModel, dark: Bool, links: LinkTargets?
    ) {
        let maxX = x + width
        let gap = spacing(style)
        var y = y
        func drawText() {
            text(of: item, lines: textLines, in: NSRect(x: x, y: y, width: width, height: textHeight(textLines)))
        }

        switch style {
        case .detailed:
            let nameHeight = CellDrawing.lineHeight(CellDrawing.small)
            for field in fields {
                if isText(field) {
                    drawText()
                    y += textHeight(textLines) + gap
                    continue
                }
                let nameMid = y + nameHeight / 2
                CellDrawing.drawSymbol(field.symbol, size: symbolSize, color: Palette.secondaryText, x: x, midY: nameMid)
                CellDrawing.text(
                    field.name, font: CellDrawing.small, color: Palette.secondaryText, x: x + symbolWidth, midY: nameMid, maxX: maxX)
                y += nameHeight + nameSpacing
                let height = CellDrawing.fieldHeight(field.type)
                if let value = cardValue(of: item, field) {
                    drawValue(
                        value, field: field, model: model, dark: dark,
                        x: x, midY: y + height / 2, maxX: maxX, namesBox: false, links: links)
                } else {
                    drawDash(x: x, midY: y + height / 2, maxX: maxX)
                }
                y += height + gap
            }
        case .inline:
            for field in fields {
                if isText(field) {
                    drawText()
                    y += textHeight(textLines) + gap
                    continue
                }
                let height = lineHeight(field.type)
                let midY = y + height / 2
                // A checkbox stands where the symbol is, its name after it.
                if let value = cardValue(of: item, field) {
                    drawAfterSymbol(
                        value, field: field, shows: field.type != .checkbox, model: model, dark: dark,
                        x: x, midY: midY, maxX: maxX, links: links)
                } else {
                    drawMissing(field, x: x, midY: midY, maxX: maxX)
                }
                y += height + gap
            }
        case .compact:
            let laid = flow(pieces(of: item, fields, textLines: textLines), width: width)
            var lineTop = y
            for (index, height) in laid.lines.enumerated() {
                let midY = lineTop + height / 2
                for placed in laid.pieces where placed.line == index {
                    let start = x + placed.x
                    if isText(placed.piece.field) {
                        text(of: item, lines: textLines, in: NSRect(x: x, y: lineTop, width: width, height: height))
                        continue
                    }
                    drawCompact(
                        placed.piece, x: start, midY: midY, maxX: min(start + placed.piece.width, maxX),
                        model: model, dark: dark, links: links)
                }
                lineTop += height + gap
            }
        }
    }

    /// A value of the `compact` line.
    private static func drawCompact(
        _ piece: Piece, x: CGFloat, midY: CGFloat, maxX: CGFloat,
        model: AppModel, dark: Bool, links: LinkTargets?
    ) {
        if let label = piece.label {
            CellDrawing.chip(label, color: model.tagBaseColor(label), dark: dark, x: x, midY: midY, maxX: maxX)
            return
        }
        guard let value = piece.value else {
            drawMissing(piece.field, x: x, midY: midY, maxX: maxX)
            return
        }
        drawAfterSymbol(
            value, field: piece.field, shows: showsSymbol(piece.field.type), model: model, dark: dark,
            x: x, midY: midY, maxX: maxX, links: links)
    }

    /// A value on a line of its own, or among others: after its field's
    /// symbol, if it shows.
    private static func drawAfterSymbol(
        _ value: PropertyValue, field: FieldDefinition, shows symbol: Bool, model: AppModel, dark: Bool,
        x: CGFloat, midY: CGFloat, maxX: CGFloat, links: LinkTargets?
    ) {
        if symbol {
            CellDrawing.drawSymbol(field.symbol, size: symbolSize, color: Palette.secondaryText, x: x, midY: midY)
        }
        drawValue(
            value, field: field, model: model, dark: dark,
            x: symbol ? x + symbolWidth : x, midY: midY, maxX: maxX, namesBox: true, links: links)
    }

    /// A field without a value: its symbol, then a dash.
    private static func drawMissing(_ field: FieldDefinition, x: CGFloat, midY: CGFloat, maxX: CGFloat) {
        CellDrawing.drawSymbol(field.symbol, size: symbolSize, color: Palette.secondaryText, x: x, midY: midY)
        drawDash(x: x + symbolWidth, midY: midY, maxX: maxX)
    }

    private static func drawDash(x: CGFloat, midY: CGFloat, maxX: CGFloat) {
        CellDrawing.text(FieldDefinition.noValue, font: CellDrawing.body, color: Palette.tertiaryText, x: x, midY: midY, maxX: maxX)
    }

    /// The start of the note's text. Drawing adds line spacing the measured
    /// height leaves out, and drops a line that does not fit: hence the room
    /// under it.
    private static func text(of item: BaseItem, lines: Int, in rect: NSRect) {
        var rect = rect
        rect.size.height += NoteCard.textSlack
        CellDrawing.paragraph(
            item.plainExcerpt, font: textFont, color: Palette.secondaryText, in: rect, lineSpacing: textLineSpacing)
    }

    // MARK: Values

    /// The value a card draws: a checkbox without one is not checked.
    private static func cardValue(of item: BaseItem, _ field: FieldDefinition) -> PropertyValue? {
        shownValue(of: item, field) ?? (field.type == .checkbox ? .bool(false) : nil)
    }

    /// A value, as `CellDrawing.fieldValue` draws it; a date without its
    /// calendar, which the field's symbol already is; a checkbox with its
    /// field's name after it when `namesBox`, as nothing else names it.
    @discardableResult
    private static func drawValue(
        _ value: PropertyValue, field: FieldDefinition, model: AppModel, dark: Bool,
        x: CGFloat, midY: CGFloat, maxX: CGFloat, namesBox: Bool, links: LinkTargets?
    ) -> CGFloat {
        switch field.type {
        case .date:
            return CellDrawing.text(dateLabel(value), font: CellDrawing.body, color: .labelColor, x: x, midY: midY, maxX: maxX)
        case .checkbox where namesBox:
            let box = CellDrawing.checkbox(isOn: value.boolValue == true, x: x, midY: midY)
            return CellDrawing.text(
                field.name, font: CellDrawing.body, color: Palette.secondaryText, x: box.maxX + boxSpacing, midY: midY, maxX: maxX)
        default:
            return CellDrawing.fieldValue(
                value, field: field, model: model, dark: dark,
                x: x, midY: midY, maxX: maxX, textColor: .labelColor, links: links)
        }
    }

    /// The note's value; when it was made or last changed, in the words of
    /// `compactLabel`, as on the iPhone.
    static func shownValue(of item: BaseItem, _ field: FieldDefinition) -> PropertyValue? {
        guard field.type == .date, BaseConfig.noteDates.contains(field.id), !item.isClosed else {
            return ViewEngine.value(of: item, field: field.id)
        }
        return .text((field.id == "created" ? item.created : item.modified).compactLabel)
    }

    static func dateLabel(_ value: PropertyValue) -> String {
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
            return symbol + CellDrawing.width(of: ImageSource.label(for: value.textValue ?? ""), font: CellDrawing.body)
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
        /// Nil for the text, and for a field without one.
        var value: PropertyValue?
        /// The option, for a Multi-select's.
        var label: String?
        var width: CGFloat
        var height: CGFloat
    }

    private static func pieces(of item: BaseItem, _ fields: [FieldDefinition], textLines: Int) -> [Piece] {
        fields.flatMap { field -> [Piece] in
            // The text takes whole lines.
            if isText(field) { return [Piece(field: field, width: .infinity, height: textHeight(textLines))] }
            guard let value = cardValue(of: item, field) else {
                let width = symbolWidth + CellDrawing.width(of: FieldDefinition.noValue, font: CellDrawing.body)
                return [Piece(field: field, width: ceil(width), height: lineHeight(field.type))]
            }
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
