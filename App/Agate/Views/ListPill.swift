import AppKit
import VaultKit

/// One value of a List's line, in its pill, as the iPhone's `ValuePill`: a
/// choice in its color, as everywhere, and any other in an outline. A value
/// that says nothing, an unchecked box or no star, has none.
@MainActor
struct ListPill {
    private enum Look {
        case option
        case outline(symbol: String?, symbolColor: NSColor, name: String?, url: URL?)
    }

    private let look: Look
    private let text: String
    /// Said on the gray line of a large row rather than in a pill.
    let plainText: String?
    /// 0 for a plain text whose width nobody asked for.
    let width: CGFloat

    static let height: CGFloat = 20
    static let spacing: CGFloat = 6
    private static let inset: CGFloat = 8
    private static let innerSpacing: CGFloat = 4
    private static let symbolSize: CGFloat = 9
    private static let font = CellDrawing.smallMedium

    private init(option: String) {
        look = .option
        text = option
        plainText = nil
        width = ceil(CellDrawing.width(of: option, font: Self.font)) + Self.inset * 2
    }

    private init(
        _ shown: String, symbol: String? = nil, symbolColor: NSColor = Palette.secondaryText, name: String? = nil,
        url: URL? = nil, isPlain: Bool = false, isMeasured: Bool = true
    ) {
        look = .outline(symbol: symbol, symbolColor: symbolColor, name: name, url: url)
        // A long text would push the others away.
        text = shown.count > 40 ? shown.prefix(38) + "…" : shown
        plainText = isPlain ? shown : nil
        guard isMeasured else {
            width = 0
            return
        }
        var width = CellDrawing.width(of: text, font: Self.font) + Self.inset * 2
        if let symbol {
            width += (CellDrawing.symbol(symbol, size: Self.symbolSize, weight: .medium)?.size.width ?? 0) + Self.innerSpacing
        }
        if let name { width += CellDrawing.width(of: name, font: Self.font) + Self.innerSpacing }
        self.width = ceil(width)
    }

    // MARK: Values

    /// The pills of a note, in the fields' order. The plain texts are
    /// measured only when they are to be pills too, as on a compact line:
    /// a view asks for all its notes.
    static func pills(of item: BaseItem, _ fields: [FieldDefinition], measuresPlain: Bool = true) -> [ListPill] {
        fields.flatMap { pills(of: item, $0, measuresPlain: measuresPlain) }
    }

    private static func pills(of item: BaseItem, _ field: FieldDefinition, measuresPlain: Bool) -> [ListPill] {
        func plain(_ text: String, symbol: String? = nil) -> [ListPill] {
            [ListPill(text, symbol: symbol, isPlain: true, isMeasured: measuresPlain)]
        }
        guard let value = CardFields.shownValue(of: item, field) else { return [] }
        if let line = value.nestedLine { return plain(line) }
        let text = value.textValue ?? ""
        switch field.type {
        case .multiSelect:
            return value.listValue.map { ListPill(option: $0) }
        case .rating:
            return value.stars > 0 ? [ListPill("\(value.stars)", symbol: "star.fill", symbolColor: CellDrawing.star)] : []
        case .checkbox:
            return value.boolValue == true ? [ListPill(field.name, symbol: "checkmark")] : []
        case _ where text.isEmpty:
            return []
        case .select:
            return [ListPill(option: text)]
        case .number:
            return [ListPill(text, name: field.name)]
        case .url:
            guard let url = PropertyLink.url(for: text) else { return plain(text) }
            return [ListPill(PropertyLink.label(for: text), symbol: "link", url: url)]
        case .date:
            return plain(CardFields.dateLabel(value), symbol: "calendar")
        case .image:
            return plain(ImageSource.label(for: text))
        case .text, .link:
            return plain(text)
        }
    }

    // MARK: Lines

    /// How wide the pills are on one line.
    static func lineWidth(_ pills: [ListPill]) -> CGFloat {
        pills.isEmpty ? 0 : pills.reduce(spacing * CGFloat(pills.count - 1)) { $0 + $1.width }
    }

    /// How tall they are, wrapped in `width`.
    static func totalHeight(_ pills: [ListPill], width: CGFloat) -> CGFloat {
        guard let last = places(pills, width: width).last else { return 0 }
        return CGFloat(last.line + 1) * (height + spacing) - spacing
    }

    /// Where each pill starts, and on which line, wrapped in `width`.
    private static func places(_ pills: [ListPill], width: CGFloat) -> [(x: CGFloat, line: Int)] {
        var x: CGFloat = 0
        var line = 0
        return pills.map { pill in
            if x > 0, x + pill.width > width {
                x = 0
                line += 1
            }
            defer { x += pill.width + spacing }
            return (x, line)
        }
    }

    // MARK: Drawing

    /// Draws the pills from the top left corner `x`, `y`, wrapped in `width`.
    static func draw(
        _ pills: [ListPill], x: CGFloat, y: CGFloat, width: CGFloat, model: AppModel, dark: Bool, links: LinkTargets?
    ) {
        for (pill, place) in zip(pills, places(pills, width: width)) {
            pill.draw(
                x: x + place.x, midY: y + CGFloat(place.line) * (height + spacing) + height / 2, maxX: x + width,
                model: model, dark: dark, links: links)
        }
    }

    /// Draws a compact line's pills side by side, ending at the line's
    /// trailing edge, and returns where they start. What does not fit in
    /// `maxWidth` is left out for a "…" at the end, so a value is never
    /// dropped unseen.
    static func drawLine(
        _ pills: [ListPill], end: CGFloat, maxWidth: CGFloat, midY: CGFloat, model: AppModel, dark: Bool, links: LinkTargets?
    ) -> CGFloat {
        guard maxWidth > 0, !pills.isEmpty else { return end }
        var shown = pills
        var pillsEnd = end
        if lineWidth(pills) > maxWidth {
            // Room kept for the "…" at the end.
            let more = ceil(CellDrawing.width(of: Self.more, font: CellDrawing.body))
            let room = maxWidth - more - spacing
            shown = Array(zip(pills, places(pills, width: room)).prefix { $1.line == 0 && $1.x + $0.width <= room }.map(\.0))
            CellDrawing.text(Self.more, font: CellDrawing.body, color: Palette.secondaryText, x: end - more, midY: midY, maxX: end)
            pillsEnd = end - more - spacing
            if shown.isEmpty { return end - more }
        }
        let start = pillsEnd - lineWidth(shown)
        var x = start
        for pill in shown {
            pill.draw(x: x, midY: midY, maxX: pillsEnd, model: model, dark: dark, links: links)
            x += pill.width + spacing
        }
        return start
    }

    /// What ends a line whose pills do not all fit.
    private static let more = "…"

    private func draw(x: CGFloat, midY: CGFloat, maxX: CGFloat, model: AppModel, dark: Bool, links: LinkTargets?) {
        switch look {
        case .option:
            CellDrawing.chip(text, color: model.tagBaseColor(text), dark: dark, x: x, midY: midY, maxX: maxX)
        case .outline(let symbol, let symbolColor, let name, let url):
            let rect = NSRect(x: x, y: midY - Self.height / 2, width: min(width, maxX - x), height: Self.height)
            guard rect.width > Self.height else { return }
            let half = Theme.lineWidth / 2
            let line = NSBezierPath(
                roundedRect: rect.insetBy(dx: half, dy: half), xRadius: rect.height / 2 - half, yRadius: rect.height / 2 - half)
            line.lineWidth = Theme.lineWidth
            // On the page's color, whatever the line is tinted with.
            Palette.page.setFill()
            line.fill()
            Palette.border.setStroke()
            line.stroke()
            let end = rect.maxX - Self.inset
            var start = x + Self.inset
            if let symbol {
                start = CellDrawing.drawSymbol(symbol, size: Self.symbolSize, weight: .medium, color: symbolColor, x: start, midY: midY)
                    + Self.innerSpacing
            }
            if let name {
                start = CellDrawing.text(name, font: Self.font, color: Palette.tertiaryText, x: start, midY: midY, maxX: end)
                    + Self.innerSpacing
            }
            CellDrawing.text(text, font: Self.font, color: Palette.secondaryText, x: start, midY: midY, maxX: end)
            if let url { links?.add(rect, url) }
        }
    }
}
