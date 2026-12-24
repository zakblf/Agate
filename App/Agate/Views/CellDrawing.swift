import AppKit
import CoreText
import VaultKit

/// What the AppKit table and list draw with: the tokens of `Theme` as
/// AppKit colors and fonts, and small drawing routines for values. Cells
/// draw their content in one pass instead of holding a view per value, so
/// a row costs a few microseconds.
@MainActor
enum CellDrawing {
    // MARK: Colors

    /// Black in dark mode, as on the iPhone.
    static let well = Palette.page
    /// The lines between table cells, clear enough to follow a row on
    /// white or on black, as `Theme.gridLine`.
    static let gridLine = NSColor(name: "Agate.gridLine") { appearance in
        appearance.isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.12)
    }
    /// Under the pointer, as `Theme.hover`.
    static let hover = Palette.hover
    static let quietFill = Palette.quiet
    /// As `Theme.accent`: the accent color chosen in Settings.
    static var accent: NSColor { AccentChoice.current.color }
    /// As `Theme.onAccent`: ink drawn on top of an accent-filled surface.
    static var onAccent: NSColor { AccentChoice.current.onAccentColor }
    /// As `Theme.accentFill`: an open row, where a drop will land.
    static var accentFill: NSColor { AccentChoice.current.fillColor }
    static let star = NSColor.labelColor
    static let emptyStar = NSColor.tertiaryLabelColor

    // MARK: Fonts

    static let body = NSFont.systemFont(ofSize: 13)
    static let bodyMedium = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let bodySemibold = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let small = NSFont.systemFont(ofSize: 11)
    static let smallMedium = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let smallNumber = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    // MARK: Lines

    /// One physical pixel.
    static func hairline(in view: NSView) -> CGFloat {
        1 / max(view.window?.backingScaleFactor ?? 2, 1)
    }

    static func fill(_ rect: NSRect, _ color: NSColor) {
        color.setFill()
        // Blended as `NSBezierPath.fill()` does, without making a path.
        if let context = NSGraphicsContext.current?.cgContext {
            context.fill(rect)
        } else {
            NSBezierPath(rect: rect).fill()
        }
    }

    // MARK: Text

    /// Draws one line of text vertically centered on `midY`, cut with "…"
    /// before `maxX`, struck through when asked. Returns where the text
    /// ends.
    @discardableResult
    static func text(
        _ string: String, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, maxX: CGFloat,
        struckThrough: Bool = false
    ) -> CGFloat {
        guard maxX > x, !string.isEmpty else { return x }
        if !struckThrough, let context = NSGraphicsContext.current, let line = coreTextLine(string, font: font) {
            return draw(line, font: font, color: color, x: x, midY: midY, maxX: maxX, in: context)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
        if struckThrough {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = color
        }
        let attributed = NSAttributedString(string: string, attributes: attributes)
        let size = attributed.size()
        let width = min(ceil(size.width), maxX - x)
        let height = ceil(size.height)
        attributed.draw(with: NSRect(x: x, y: midY - height / 2, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        return x + width
    }

    /// A line set by Core Text, which draws it a few times faster than the
    /// text system; nil when the font lacks a character, as for an emoji,
    /// which the text system then draws from another font, on a line of
    /// its own height.
    private static func coreTextLine(_ string: String, font: NSFont) -> CTLine? {
        let set = typeset(string, font: font)
        return set.hasAllGlyphs ? set.line : nil
    }

    private struct LineKey: Hashable {
        let string: String
        let font: ObjectIdentifier
    }

    /// Lines set once, for their length and for drawing: a row measures
    /// its values to place them, then draws them, and scrolling back
    /// shows the same ones. Kept with their font, so that its identifier
    /// is not reused by another while here.
    private static var typesetLines: [LineKey: (font: NSFont, line: CTLine, hasAllGlyphs: Bool)] = [:]

    /// The line of a text in a font, in the color set on the context, and
    /// whether the font has all its characters.
    private static func typeset(_ string: String, font: NSFont) -> (line: CTLine, hasAllGlyphs: Bool) {
        let key = LineKey(string: string, font: ObjectIdentifier(font))
        if let known = typesetLines[key] { return (known.line, known.hasAllGlyphs) }
        let characters = Array(string.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        let hasAllGlyphs = CTFontGetGlyphsForCharacters(font as CTFont, characters, &glyphs, characters.count)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font, fromContext: true]))
        if typesetLines.count > 4000 { typesetLines = [:] }
        typesetLines[key] = (font, line, hasAllGlyphs)
        return (line, hasAllGlyphs)
    }

    /// The text takes the color set on the context.
    private static let fromContext = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)

    /// Draws a line as `text` would: in a box the height of the font's line,
    /// centered on `midY`, its baseline where the text system puts it.
    private static func draw(
        _ line: CTLine, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, maxX: CGFloat, in context: NSGraphicsContext
    ) -> CGFloat {
        let available = maxX - x
        var line = line
        var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if width > available {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: [.font: font, fromContext: true]))
            if let cut = CTLineCreateTruncatedLine(line, Double(available), .end, ellipsis) {
                line = cut
                width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            }
        }
        let metrics = lineMetrics(font)
        let cg = context.cgContext
        cg.saveGState()
        color.setFill()
        cg.setShouldSubpixelPositionFonts(true)
        cg.setShouldSubpixelQuantizeFonts(true)
        // The line's top is where the text system starts it; in a flipped
        // context, the text matrix also sets the glyphs upright.
        if context.isFlipped {
            cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            cg.textPosition = CGPoint(x: x, y: midY - metrics.height / 2 + metrics.baseline)
        } else {
            cg.textMatrix = .identity
            cg.textPosition = CGPoint(x: x, y: midY + metrics.height / 2 - metrics.baseline)
        }
        CTLineDraw(line, cg)
        cg.restoreGState()
        return x + min(ceil(width), available)
    }

    /// A one-point line two points under the baseline of text drawn by
    /// `text` on `midY`, flipped context or not.
    private static func underline(from x: CGFloat, to end: CGFloat, font: NSFont, midY: CGFloat, color: NSColor) {
        guard end > x, let context = NSGraphicsContext.current else { return }
        let metrics = lineMetrics(font)
        let top = context.isFlipped
            ? midY - metrics.height / 2 + metrics.baseline + 2
            : midY + metrics.height / 2 - metrics.baseline - 3
        color.setFill()
        NSRect(x: x, y: top.rounded(), width: end - x, height: 1).fill()
    }

    private struct LineMetrics {
        /// The height of one line, as `NSAttributedString.size()` gives it.
        let height: CGFloat
        /// The baseline below the top of the line.
        let baseline: CGFloat
    }

    private static var knownMetrics: [ObjectIdentifier: (font: NSFont, metrics: LineMetrics)] = [:]

    /// Where the text system sets a line of a font, measured once.
    private static func lineMetrics(_ font: NSFont) -> LineMetrics {
        if let known = knownMetrics[ObjectIdentifier(font)] { return known.metrics }
        let storage = NSTextStorage(string: "X", attributes: [.font: font])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 1000, height: 1000))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        let fragment = manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let metrics = LineMetrics(
            height: ceil(storage.size().height), baseline: fragment.minY + manager.location(forGlyphAt: 0).y)
        knownMetrics[ObjectIdentifier(font)] = (font, metrics)
        return metrics
    }

    /// Text over several lines, cut with "…" after the last one.
    static func paragraph(_ string: String, font: NSFont, color: NSColor, in rect: NSRect, lineSpacing: CGFloat = 0) {
        let paragraph = wrapping.mutableCopy() as! NSMutableParagraphStyle
        paragraph.lineSpacing = lineSpacing
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Wraps by words as SwiftUI's Text does: a line gives up a word
    /// rather than leave one alone on the last line.
    private static let wrapping: NSParagraphStyle = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineBreakStrategy = .standard
        return paragraph
    }()

    /// How many lines a text takes at a width, up to `limit`. Only its
    /// start is measured: past a few lines, the rest is cut anyway.
    ///
    /// Its length on one line settles most texts without laying them out:
    /// a text no longer than the width takes one line, and one longer than
    /// the lines before the last can hold takes them all. That length is
    /// first estimated from its characters' widths, then measured with
    /// Core Text when the estimate is too close to call. Only the texts
    /// neither settles are wrapped.
    static func lines(of string: String, font: NSFont, width: CGFloat, limit: Int) -> Int {
        guard !string.isEmpty, width > 0, limit > 0 else { return 0 }
        guard limit > 1 else { return 1 }
        // A line can hold a little more than its width: the space where it
        // breaks hangs past the edge.
        let full = limit == 2 ? width : CGFloat(limit - 1) * (width + font.pointSize)
        if let estimate = CharacterWidths.estimate(string, font: font, until: full * 1.06) {
            if estimate > full * 1.06 { return limit }
            if estimate < width * 0.94 { return 1 }
        }
        let start = string.utf16.count > 400 ? String(string.prefix(400)) : string
        if !start.unicodeScalars.contains(where: isLineBreak) {
            let length = lineWidth(start, font: font)
            if length <= width { return 1 }
            if length > full { return limit }
        }
        let height = NSAttributedString(string: start, attributes: [.font: font, .paragraphStyle: wrapping])
            .boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
            .height
        return min(limit, max(1, Int((height / lineHeight(font)).rounded())))
    }

    private static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\n", "\r", "\u{0B}", "\u{0C}", "\u{85}", "\u{2028}", "\u{2029}": true
        default: false
        }
    }

    static func width(of string: String, font: NSFont) -> CGFloat {
        ceil(lineWidth(string, font: font))
    }

    /// The length of a text set on one line, from Core Text, which skips
    /// the text system's layout.
    static func lineWidth(_ string: String, font: NSFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(typeset(string, font: font).line, nil, nil, nil))
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    // MARK: Symbols

    private struct SymbolKey: Hashable {
        let name: String
        let size: CGFloat
        let weight: CGFloat
    }

    /// A symbol painted in a color at a scale. Not a string: making one
    /// wrote eight numbers out each time a symbol was drawn.
    private struct PaintedKey: Hashable {
        let symbol: SymbolKey
        let scale: CGFloat
        let color: NSColor
    }

    private static var symbols: [SymbolKey: NSImage] = [:]
    private static var painted: [PaintedKey: NSImage] = [:]

    /// An SF Symbol at a size and weight, kept once made.
    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSImage? {
        let key = SymbolKey(name: name, size: size, weight: weight.rawValue)
        if let image = symbols[key] { return image }
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight))
        if symbols.count > 400 { symbols = [:] }
        symbols[key] = image
        return image
    }

    /// Draws a symbol from `x`, centered on `midY`. Returns where it ends.
    ///
    /// The symbol is painted in one color, as SwiftUI does, so its cut-outs
    /// (the check of a filled circle) stay see-through and a faded color
    /// fades once. Each symbol, color and scale is painted once into a
    /// bitmap, then placed on whole pixels.
    @discardableResult
    static func drawSymbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor, x: CGFloat, midY: CGFloat) -> CGFloat {
        guard let symbol = symbol(name, size: size, weight: weight), let context = NSGraphicsContext.current?.cgContext else { return x }
        let rect = NSRect(x: x, y: midY - symbol.size.height / 2, width: symbol.size.width, height: symbol.size.height)
        let scale = deviceScale(of: context)
        let resolved = color.usingColorSpace(.sRGB) ?? color
        let key = PaintedKey(symbol: SymbolKey(name: name, size: size, weight: weight.rawValue), scale: scale, color: resolved)
        let image: NSImage
        if let cached = painted[key] {
            image = cached
        } else {
            let canvas = NSSize(width: ceil(symbol.size.width * scale) / scale, height: ceil(symbol.size.height * scale) / scale)
            guard let made = bitmap(size: canvas, scale: scale, draw: {
                symbol.draw(in: NSRect(origin: .zero, size: symbol.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                resolved.set()
                NSRect(origin: .zero, size: canvas).fill(using: .sourceIn)
            }) else { return rect.maxX }
            if painted.count > 400 { painted = [:] }
            painted[key] = made
            image = made
        }
        let device = context.convertToDeviceSpace(rect.origin)
        let origin = context.convertToUserSpace(CGPoint(x: device.x.rounded(), y: device.y.rounded()))
        image.draw(in: NSRect(origin: origin, size: image.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        return rect.maxX
    }

    /// How many device pixels a point covers in `context`.
    private static func deviceScale(of context: CGContext) -> CGFloat {
        let transform = context.userSpaceToDeviceSpaceTransform
        return max(1, (hypot(transform.a, transform.b) * 2).rounded() / 2)
    }

    /// An image of `size` points at `scale` pixels per point, drawn by
    /// `draw` in a flipped context.
    private static func bitmap(size: NSSize, scale: CGFloat, draw: () -> Void) -> NSImage? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { NSImage(cgImage: $0, size: size) }
    }

    // MARK: Kinds

    private static let badgeFont = NSFont.systemFont(ofSize: 9, weight: .semibold)

    private static func lockSymbol(_ item: BaseItem) -> String {
        item.isClosed ? "lock.fill" : "lock.open"
    }

    /// How much room `kindMark` takes after a title, gap included: none
    /// for a note.
    static func kindMarkWidth(_ item: BaseItem) -> CGFloat {
        if item.isLocked { return 5 + (symbol(lockSymbol(item), size: 10)?.size.width ?? 10) }
        if let badge = item.fileBadge { return 5 + width(of: badge, font: badgeFont) + 8 }
        return 0
    }

    /// What sets an item apart after its title: a small "PDF" on a PDF,
    /// its extension on an image ("PNG", "JPG"), a padlock on a locked
    /// note, closed until it is opened. Notes have none. Returns where it
    /// ends.
    @discardableResult
    static func kindMark(_ item: BaseItem, color: NSColor, x: CGFloat, midY: CGFloat) -> CGFloat {
        if item.isLocked {
            return drawSymbol(lockSymbol(item), size: 10, color: color, x: x + 5, midY: midY)
        }
        guard let badge = item.fileBadge else { return x }
        let badgeWidth = width(of: badge, font: badgeFont) + 8
        let rect = NSRect(x: x + 5, y: midY - 7, width: badgeWidth, height: 14)
        color.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        text(badge, font: badgeFont, color: color, x: rect.minX + 4, midY: midY, maxX: rect.maxX)
        return rect.maxX
    }

    // MARK: Values

    static func isDark(_ view: NSView) -> Bool {
        view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// A value of a Select or Multi-select field: a soft capsule of its
    /// color, with the text in a deeper shade of it. Returns where it ends.
    @discardableResult
    static func chip(_ text: String, color: BaseColor, dark: Bool, x: CGFloat, midY: CGFloat, maxX: CGFloat) -> CGFloat {
        guard maxX - x > 20 else { return x }
        let base = color.platformColor
        let ink = (dark ? base.blended(withFraction: 0.45, of: .white) : base.blended(withFraction: 0.42, of: .black)) ?? base
        let width = min(CellDrawing.width(of: text, font: smallMedium) + 16, maxX - x)
        let rect = NSRect(x: x, y: midY - 10, width: width, height: 20)
        base.withAlphaComponent(dark ? 0.22 : 0.16).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
        CellDrawing.text(text, font: smallMedium, color: ink, x: x + 8, midY: midY, maxX: rect.maxX - 8)
        return rect.maxX
    }

    /// Stars from `x`; returns the frame of each, for clicks.
    @discardableResult
    static func stars(_ value: Int, max: Int, size: CGFloat, x: CGFloat, midY: CGFloat) -> [NSRect] {
        var rects: [NSRect] = []
        var x = x
        for star in 1...Swift.max(1, max) {
            let end = drawSymbol("star.fill", size: size, color: star <= value ? CellDrawing.star : emptyStar, x: x, midY: midY)
            rects.append(NSRect(x: x, y: midY - size, width: end - x, height: size * 2))
            x = end + 2
        }
        return rects
    }

    /// A small rounded picture, or a quiet sign when it cannot be shown.
    /// No border, as the thumbnail of the Image field.
    static func thumbnail(_ image: NSImage?, failed: Bool, in rect: NSRect, sign: String = "photo") {
        let path = NSBezierPath(roundedRect: rect, xRadius: Theme.cellRadius, yRadius: Theme.cellRadius)
        quietFill.setFill()
        path.fill()
        if let image {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let scale = max(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            let target = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        } else if failed {
            drawSymbol(sign, size: rect.width * 0.42, color: .tertiaryLabelColor, x: rect.midX - rect.width * 0.27, midY: rect.midY)
        }
    }

    /// A group's title, as in grouped views: its value drawn as in the
    /// cells, then its number of notes. Returns where it ends.
    @discardableResult
    static func groupTitle(
        _ value: String?, field: FieldDefinition, count: Int, model: AppModel?, dark: Bool, x: CGFloat, midY: CGFloat, maxX: CGFloat
    ) -> CGFloat {
        var end = x
        if let value {
            switch field.type {
            case .select, .multiSelect:
                end = chip(value, color: model?.tagBaseColor(value) ?? .blue, dark: dark, x: x, midY: midY, maxX: maxX)
            case .checkbox:
                let isOn = value == "true"
                let boxEnd = checkbox(isOn: isOn, x: x, midY: midY).maxX
                end = text(isOn ? String(localized: "Checked") : String(localized: "Unchecked"), font: bodySemibold, color: .labelColor, x: boxEnd + 6, midY: midY, maxX: maxX)
            case .rating:
                end = stars(PropertyValue.stars(Double(value)), max: field.starCount, size: starSize, x: x, midY: midY).last?.maxX ?? x
            default:
                end = text(value, font: bodySemibold, color: .labelColor, x: x, midY: midY, maxX: maxX)
            }
        } else {
            end = text(String(localized: "No \(field.name.lowercased())"), font: bodySemibold, color: .secondaryLabelColor, x: x, midY: midY, maxX: maxX)
        }
        return text("\(count)", font: smallNumber, color: .tertiaryLabelColor, x: end + 8, midY: midY, maxX: maxX)
    }

    /// A field's value as cards, the board and the checklist show it: a
    /// chip, stars, a box, a date or a line of text. The picture of an
    /// Image value comes from `images`. On a card (`onCard`), text is in
    /// the label's color, under its gray name. A link is kept in `links`,
    /// to be clicked. Returns where it ends.
    @discardableResult
    static func fieldValue(
        _ value: PropertyValue, item: BaseItem, field: FieldDefinition, model: AppModel, images: ImageLoads?, dark: Bool,
        x: CGFloat, midY: CGFloat, maxX: CGFloat, onCard: Bool = false, links: LinkTargets? = nil
    ) -> CGFloat {
        func option(_ label: String, at x: CGFloat) -> CGFloat {
            chip(label, color: model.tagBaseColor(label), dark: dark, x: x, midY: midY, maxX: maxX)
        }
        if let line = value.nestedLine {
            return text(line, font: body, color: .secondaryLabelColor, x: x, midY: midY, maxX: maxX)
        }
        let textColor: NSColor = onCard ? .labelColor : .secondaryLabelColor
        switch field.type {
        case .select:
            guard let label = value.textValue else { return x }
            return option(label, at: x)
        case .multiSelect:
            var position = x
            for label in value.listValue.prefix(3) {
                position = option(label, at: position) + 4
            }
            return position - 4
        case .rating:
            return stars(value.stars, max: field.starCount, size: starSize, x: x, midY: midY).last?.maxX ?? x
        case .checkbox:
            return checkbox(isOn: value.boolValue == true, x: x, midY: midY).maxX
        case .date:
            let label = value.textValue.flatMap(DateParsing.parse)?.shortLabel ?? value.textValue ?? ""
            let end = drawSymbol("calendar", size: 11, color: .secondaryLabelColor, x: x, midY: midY)
            return text(label, font: body, color: textColor, x: end + 4, midY: midY, maxX: maxX)
        case .image:
            guard let raw = value.textValue else { return x }
            let url = model.imageURL(for: raw, in: item.url.deletingLastPathComponent())
            let picture = url.flatMap { images?.image($0, maxPixel: 200) }
            let failed = url.map { CoverCache.shared.hasFailed($0) } ?? true
            thumbnail(picture, failed: failed, in: NSRect(x: x, y: midY - 10, width: 20, height: 20))
            return text(ImageSource.label(for: raw), font: body, color: .secondaryLabelColor, x: x + 28, midY: midY, maxX: maxX)
        case .url:
            return link(value.textValue ?? "", font: body, color: textColor, x: x, midY: midY, maxX: maxX, links: links)
        default:
            return text(value.textValue ?? "", font: body, color: textColor, x: x, midY: midY, maxX: maxX)
        }
    }

    /// A URL field's value: its host in the accent color, kept in `links`
    /// so that a click opens it. Text that is no address is drawn in
    /// `color`, as any text. Returns where it ends.
    @discardableResult
    static func link(
        _ value: String, font: NSFont, color: NSColor, x: CGFloat, midY: CGFloat, maxX: CGFloat, links: LinkTargets?
    ) -> CGFloat {
        guard let url = PropertyLink.url(for: value) else {
            return text(value, font: font, color: color, x: x, midY: midY, maxX: maxX)
        }
        let end = text(
            PropertyLink.label(for: value), font: font, color: accent, x: x, midY: midY, maxX: maxX)
        // Underlined as a note's links are, in a lighter accent: in Ink,
        // where the accent is the text's own color, that tells it apart.
        underline(from: x, to: end, font: font, midY: midY, color: accent.withAlphaComponent(MarkdownStyler.linkUnderlineOpacity))
        links?.add(NSRect(x: x, y: midY - 9, width: end - x, height: 18), url)
        return end
    }

    /// A URL field's value in a cell where it is edited: the site's name as
    /// any text, which a click edits, and at the end an arrow, kept in
    /// `links`, which opens it.
    static func editableLink(_ value: String, font: NSFont, x: CGFloat, midY: CGFloat, maxX: CGFloat, links: LinkTargets) {
        var end = maxX
        if let url = PropertyLink.url(for: value), maxX - x > 40 {
            let arrow = NSRect(x: maxX - 14, y: midY - 7, width: 14, height: 14)
            drawSymbol(PropertyLink.symbol, size: 11, color: .secondaryLabelColor, x: arrow.minX + 2, midY: midY)
            links.add(arrow.insetBy(dx: -4, dy: -4), url)
            end = arrow.minX - 8
        }
        text(PropertyLink.label(for: value), font: font, color: .labelColor, x: x, midY: midY, maxX: end)
    }

    /// The size of a Rating value's stars in every view: the table, the
    /// list, cards, the board and group titles.
    static let starSize: CGFloat = 11

    /// The height of a value's line in `fieldValue`: chips and pictures
    /// are a little taller than text.
    static func fieldHeight(_ type: FieldType) -> CGFloat {
        switch type {
        case .select, .multiSelect, .image: 20
        case .rating: ceil(symbol("star.fill", size: starSize)?.size.height ?? 12)
        default: 16
        }
    }

    // MARK: Controls

    /// Draws a checkbox from `x`, centered on `midY`, and returns its
    /// frame, for clicks.
    @discardableResult
    static func checkbox(isOn: Bool, size: CGFloat = Theme.boxSize, x: CGFloat, midY: CGFloat) -> NSRect {
        let rect = NSRect(x: x, y: (midY - size / 2).rounded(), width: size, height: size)
        box(isOn: isOn, in: rect)
        return rect
    }

    /// The app's checkbox, the same in the views, a note's fields and its
    /// to-do items (`CheckBox` in SwiftUI): checked, a box of the accent
    /// color with a white check; unchecked, a gray outline. Drawn as paths,
    /// so a column of thousands costs no more than their text.
    static func box(isOn: Bool, in rect: NSRect) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), xRadius: Theme.cellRadius, yRadius: Theme.cellRadius)
        guard isOn else {
            NSColor.tertiaryLabelColor.setStroke()
            path.lineWidth = 1.5
            path.stroke()
            return
        }
        accent.setFill()
        path.fill()
        // Drawn for a box of 15 points, and scaled; `down` points down the
        // view, flipped or not.
        let unit = rect.width / 15
        let down: CGFloat = NSGraphicsContext.current?.isFlipped == false ? -1 : 1
        let check = NSBezierPath()
        check.move(to: NSPoint(x: rect.minX + 4 * unit, y: rect.midY + 0.5 * unit * down))
        check.line(to: NSPoint(x: rect.minX + 6.5 * unit, y: rect.midY + 3 * unit * down))
        check.line(to: NSPoint(x: rect.maxX - 3.5 * unit, y: rect.midY - 3 * unit * down))
        check.lineWidth = 1.8 * unit
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        onAccent.setStroke()
        check.stroke()
    }
}

/// The links a view drew and where, in its own coordinates, so that a
/// click on one opens it rather than the note. Emptied before each
/// drawing.
@MainActor
final class LinkTargets {
    private var targets: [(rect: NSRect, url: URL)] = []

    func removeAll() {
        targets.removeAll(keepingCapacity: true)
    }

    func add(_ rect: NSRect, _ url: URL) {
        guard rect.width > 0 else { return }
        targets.append((rect, url))
    }

    func url(at point: NSPoint) -> URL? {
        targets.last { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }?.url
    }
}

/// A row or cell that keeps the links it drew.
@MainActor
protocol DrawsLinks: NSView {
    var links: LinkTargets { get }
}

extension NSTableView {
    /// The link drawn under a point of the table, by its row or the cell
    /// there.
    func drawnLink(at point: NSPoint) -> URL? {
        let row = self.row(at: point)
        guard row >= 0 else { return nil }
        var views: [NSView] = []
        // The row, the cell, and the cards in them.
        func add(_ view: NSView) {
            views.append(view)
            view.subviews.forEach(add)
        }
        if let rowView = rowView(atRow: row, makeIfNecessary: false) { add(rowView) }
        let column = self.column(at: point)
        if column >= 0, let cell = view(atColumn: column, row: row, makeIfNecessary: false), !views.contains(cell) { add(cell) }
        for case let view as any DrawsLinks in views {
            if let url = view.links.url(at: view.convert(point, from: self)) { return url }
        }
        return nil
    }

    /// Opens the link under a click, if there is one; returns whether it
    /// did.
    func openDrawnLink(for event: NSEvent) -> Bool {
        guard let url = drawnLink(at: convert(event.locationInWindow, from: nil)) else { return false }
        NSWorkspace.shared.open(url)
        return true
    }

    /// The pointing hand over a link, the arrow again past it.
    func updateLinkCursor(for event: NSEvent?) {
        let isOnLink = event.map { drawnLink(at: convert($0.locationInWindow, from: nil)) != nil } ?? false
        if isOnLink {
            NSCursor.pointingHand.set()
        } else if NSCursor.current == NSCursor.pointingHand {
            NSCursor.arrow.set()
        }
    }
}

/// The widths of characters set alone, per font, to estimate how long a
/// text is on one line without setting it. Kerning makes the estimate a
/// little long, so callers leave it a margin.
@MainActor
private enum CharacterWidths {
    private final class Table {
        let font: NSFont
        /// Indexed by code point: -1 not measured yet, -2 not estimated.
        var widths: [CGFloat]

        init(font: NSFont, count: Int) {
            self.font = font
            widths = [CGFloat](repeating: -1, count: count)
        }
    }

    /// Latin, Greek, Cyrillic and the common punctuation; texts with other
    /// characters are measured instead.
    private static let range = 0x2100
    private static var tables: [ObjectIdentifier: Table] = [:]

    /// The estimated length of `string` on one line, counted until it
    /// passes `until`, or nil when it holds a character with no estimate,
    /// such as a line break or an emoji.
    static func estimate(_ string: String, font: NSFont, until: CGFloat) -> CGFloat? {
        let table = table(for: font)
        var total: CGFloat = 0
        for scalar in string.unicodeScalars {
            let index = Int(scalar.value)
            guard index < range else { return nil }
            var width = table.widths[index]
            if width == -1 {
                width = measure(scalar, font: font)
                table.widths[index] = width
            }
            guard width >= 0 else { return nil }
            total += width
            if total > until { return total }
        }
        return total
    }

    private static func table(for font: NSFont) -> Table {
        if let table = tables[ObjectIdentifier(font)] { return table }
        if tables.count > 16 { tables = [:] }
        let table = Table(font: font, count: range)
        tables[ObjectIdentifier(font)] = table
        return table
    }

    private static func measure(_ scalar: Unicode.Scalar, font: NSFont) -> CGFloat {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark, .format: 0
        case .control, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned, .privateUse: -2
        default: CellDrawing.lineWidth(String(Character(scalar)), font: font)
        }
    }
}

/// The image a dragged note shows under the pointer: its icon and title on
/// a raised card with a soft shadow, like `DragPreview`.
@MainActor
enum DragImage {
    /// The room around the card for its shadow.
    static let margin: CGFloat = 12

    static func make(title: String, systemImage: String) -> NSImage {
        let textWidth = min(CellDrawing.width(of: title, font: CellDrawing.bodyMedium), 280)
        let size = NSSize(width: textWidth + 52 + margin * 2, height: Theme.controlHeight + 4 + margin * 2)
        return NSImage(size: size, flipped: true) { rect in
            let card = rect.insetBy(dx: margin, dy: margin)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
            shadow.shadowBlurRadius = 8
            shadow.shadowOffset = NSSize(width: 0, height: -3)
            shadow.set()
            Palette.raised.setFill()
            NSBezierPath(roundedRect: card, xRadius: Theme.cardRadius, yRadius: Theme.cardRadius).fill()
            NSGraphicsContext.restoreGraphicsState()
            let end = CellDrawing.drawSymbol(systemImage, size: 13, color: .secondaryLabelColor, x: card.minX + 12, midY: card.midY)
            CellDrawing.text(title, font: CellDrawing.bodyMedium, color: .labelColor, x: end + 8, midY: card.midY, maxX: card.maxX - 12)
            return true
        }
    }
}

/// The pictures of Image values in cells, decoded off the main thread and
/// redrawn once ready.
@MainActor
final class CellThumbnail {
    private(set) var url: URL?
    private(set) var image: NSImage?
    private(set) var failed = false
    private var task: Task<Void, Never>?

    /// Points at another image; `ready` runs when it is decoded.
    func show(_ url: URL?, ready: @escaping @MainActor () -> Void) {
        guard url != self.url else { return }
        task?.cancel()
        self.url = url
        image = nil
        failed = url == nil
        guard let url else { return }
        if let cached = CoverCache.shared.cached(url, maxPixel: 200) {
            image = cached
            return
        }
        task = Task { [weak self] in
            let loaded = await CoverCache.shared.load(url, maxPixel: 200)
            guard let self, !Task.isCancelled, self.url == url else { return }
            self.image = loaded
            self.failed = loaded == nil
            ready()
        }
    }
}

extension NSView {
    /// Has the layer AppKit draws this view's `draw` into, under its own
    /// layer, keep eight bits a channel. Left to choose, it takes sixteen
    /// on a screen with headroom for bright colors (most Mac laptops):
    /// twice the memory for Core Animation to clear and fill each time a
    /// row is shown, for colors that are all sRGB. The view's own layer is
    /// eight bits already; asking it changes nothing.
    func keepsDrawingInEightBits() {
        guard let layer, let sublayers = layer.sublayers else { return }
        for sublayer in sublayers where sublayer.contentsFormat != .RGBA8Uint
            && !subviews.contains(where: { $0.layer === sublayer }) {
            sublayer.contentsFormat = .RGBA8Uint
        }
    }
}
