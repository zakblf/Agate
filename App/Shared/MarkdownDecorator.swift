#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Draws what `MarkdownStyler` marks over the Markdown it hides: bullets,
/// task boxes, quote bars, lines across the page and images under their
/// line; tables have their own editor (`TableEditor`). The same drawing on the Mac and the iPhone; each
/// text view says where its characters are and draws its own box.
@MainActor
struct MarkdownDecorator {
    let storage: NSTextStorage
    /// Where the characters of a range are drawn, in the view.
    let rect: (NSRange) -> CGRect?
    /// The visual rect of the line at a location, once TextKit has laid
    /// it out (never triggering layout).
    let laidOutLineRect: (Int) -> CGRect?
    /// The left and right edges of the text column.
    let left: CGFloat
    let right: CGFloat
    /// The size of the image whose link starts at a location.
    let imageSize: (Int) -> CGSize?
    /// A task's box, done or not.
    let drawBox: (CGRect, Bool) -> Void
    /// Whether the chevron of an unfolded heading at a location shows: on
    /// the Mac, only under the pointer. A folded one always shows.
    var showsOpenChevron: (Int) -> Bool = { _ in true }

    /// Draws the marks of `range`.
    func draw(in range: NSRange) {
        storage.enumerateAttribute(.markdownDecoration, in: range) { value, range, _ in
            guard let kind = value as? String else { return }
            switch kind {
            case "bullet": drawBullet(range)
            case "todo", "done": if let box = boxRect(for: range) { drawBox(box, kind == "done") }
            case "quote": drawQuoteBar(range, color: Palette.tertiaryText)
            case "callout": drawQuoteBar(range, color: Palette.secondaryText)
            case "rule": drawRule(range)
            default: break
            }
        }
        storage.enumerateAttribute(.markdownImage, in: range) { value, range, _ in
            guard let image = value as? PlatformImage else { return }
            drawImage(image, below: range)
        }
        storage.enumerateAttribute(.markdownMath, in: range) { value, range, _ in
            guard let math = value as? MathBlock else { return }
            drawMath(math, at: range)
        }
        storage.enumerateAttribute(.markdownFoldable, in: range) { value, range, _ in
            guard value != nil, let chevron = chevron(at: range.location) else { return }
            drawChevron(in: chevron.rect, folded: chevron.folded)
        }
    }

    // MARK: Code blocks

    /// The rounded cards behind the code blocks meeting `range`. A tall
    /// block's goes past `clip`, its corners off screen, where its start or
    /// its end is far or not laid out yet.
    func codeBlockCards(in range: NSRange, clip: CGRect) -> [CGRect] {
        guard range.length > 0, right > left else { return [] }
        let full = NSRange(location: 0, length: storage.length)
        let bleed = Theme.cardRadius * 2
        var cards: [CGRect] = []
        storage.enumerateAttribute(.markdownCodeBlock, in: range) { value, run, _ in
            guard let block = value as? MarkdownCodeBlock else { return }
            var whole = NSRange()
            guard storage.attribute(.markdownCodeBlock, at: run.location, longestEffectiveRange: &whole, in: full) != nil,
                  whole.length > 0,
                  storage.attribute(.markdownFoldedAway, at: whole.location, effectiveRange: nil) == nil else { return }
            let startRect = laidOutLineRect(whole.location)
            let endRect = laidOutLineRect(NSMaxRange(whole) - 1)
            let endBottom = endRect.map { min($0.maxY, $0.minY + MarkdownStyler.codeFenceHeight) }
            if let startRect, startRect.minY >= clip.maxY { return }
            if let endBottom, endBottom <= clip.minY { return }
            if startRect == nil, endBottom == nil {
                let probes = [run.location + run.length / 2, run.location, max(run.location, NSMaxRange(run) - 1)]
                guard probes.contains(where: { laidOutLineRect($0).map { $0.maxY > clip.minY && $0.minY < clip.maxY } == true })
                else { return }
            }
            let top = max(startRect?.minY ?? (clip.minY - bleed), clip.minY - bleed)
            let bottom = min(endBottom ?? (clip.maxY + bleed), clip.maxY + bleed)
            let x = left + block.leadingInset
            guard bottom > top, right > x else { return }
            cards.append(CGRect(x: x, y: top, width: right - x, height: bottom - top))
        }
        return cards
    }

    /// Draws the rounded card behind each code block in `range`, under text
    /// and selection.
    func drawCodeBlocks(in range: NSRange, clip: CGRect) {
        Palette.card.setFill()
        for card in codeBlockCards(in: range, clip: clip) {
            Self.roundedPath(card, radius: Theme.cardRadius).fill()
        }
    }

    /// Where the first and last lines of `range` are, to tell later whether
    /// TextKit has moved the text since the marks were drawn: it replaces
    /// its estimates as it lays out more.
    func places(of range: NSRange) -> DrawnPlaces {
        DrawnPlaces(
            range: range, top: range.length > 0 ? laidOutLineRect(range.location)?.minY : nil,
            bottom: range.length > 0 ? laidOutLineRect(NSMaxRange(range) - 1)?.minY : nil)
    }

    struct DrawnPlaces: Equatable {
        let range: NSRange
        let top, bottom: CGFloat?
    }

    /// The visual rect of the line holding `location`, offset by `origin`,
    /// once TextKit has laid it out; nil while its place is only estimated.
    static func laidOutLineRect(at location: Int, in manager: NSTextLayoutManager?, origin: CGPoint) -> CGRect? {
        guard let manager, let content = manager.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: location),
              let fragment = manager.textLayoutFragment(for: start),
              fragment.state == .layoutAvailable, fragment.rangeInElement.contains(start) else { return nil }
        let top = fragment.layoutFragmentFrame.origin
        let offset = content.offset(from: fragment.rangeInElement.location, to: start)
        let line = fragment.textLineFragments.first { NSLocationInRange(offset, $0.characterRange) }
            ?? fragment.textLineFragments.last
        let frame = line.map { $0.typographicBounds.offsetBy(dx: top.x, dy: top.y) }
            ?? fragment.layoutFragmentFrame
        return frame.offsetBy(dx: origin.x, dy: origin.y)
    }

    // MARK: Folds

    /// The chevron left of a heading or a `<details>` summary, in the
    /// margin, and whether its fold is folded; nil when it does not show.
    func chevron(at owner: Int) -> (rect: CGRect, folded: Bool)? {
        guard owner < storage.length,
              let kind = (storage.attribute(.markdownFoldable, at: owner, effectiveRange: nil) as? String)
                .flatMap(MarkdownFolds.Kind.init(rawValue:)), kind != .diagram else { return nil }
        let folded = (storage.attribute(.markdownFolded, at: owner, effectiveRange: nil) as? Bool) ?? (kind == .details)
        guard folded || kind != .heading || showsOpenChevron(owner) else { return nil }
        // Beside the first character shown of the title's line.
        let text = storage.string as NSString
        let line = MarkdownFolds.titleLine(of: owner, in: text)
        var contentsEnd = 0
        text.getLineStart(nil, end: nil, contentsEnd: &contentsEnd, for: line)
        var shown = line.location
        storage.enumerateAttribute(.markdownHidden, in: NSRange(location: line.location, length: contentsEnd - line.location)) { value, run, stop in
            guard value == nil else { return }
            shown = run.location
            stop.pointee = true
        }
        guard shown < text.length, let rect = rect(NSRange(location: shown, length: 1)) else { return nil }
        let font = (storage.attribute(.font, at: shown, effectiveRange: nil) as? PlatformFont) ?? MarkdownStyler.bodyFont
        // In the margin, however narrow: 16 points on the iPhone.
        let size = min((MarkdownStyler.bodyFont.pointSize * 0.75).rounded(), max(8, left - 4))
        let midY = rect.minY + (font.ascender - font.descender) / 2
        return (CGRect(x: max(2, left - size - 6), y: midY - size / 2, width: size, height: size), folded)
    }

    private func drawChevron(in rect: CGRect, folded: Bool) {
        let path = PlatformBezierPath()
        let inset = rect.width * 0.25
        let points = folded
            ? [CGPoint(x: rect.minX + inset * 1.4, y: rect.minY + inset * 0.6), CGPoint(x: rect.maxX - inset * 1.2, y: rect.midY),
               CGPoint(x: rect.minX + inset * 1.4, y: rect.maxY - inset * 0.6)]
            : [CGPoint(x: rect.minX + inset * 0.6, y: rect.minY + inset * 1.4), CGPoint(x: rect.midX, y: rect.maxY - inset * 1.2),
               CGPoint(x: rect.maxX - inset * 0.6, y: rect.minY + inset * 1.4)]
        path.move(to: points[0])
        #if os(macOS)
        path.line(to: points[1])
        path.line(to: points[2])
        #else
        path.addLine(to: points[1])
        path.addLine(to: points[2])
        #endif
        path.lineWidth = 1.6
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        (folded ? Palette.secondaryText : Palette.tertiaryText).setStroke()
        path.stroke()
    }

    /// Math in its line, on the line's baseline, or a block of its own,
    /// centered in the room its first line keeps.
    private func drawMath(_ math: MathBlock, at range: NSRange) {
        guard let rect = rect(NSRange(location: range.location, length: 1)) else { return }
        if math.isBlock {
            let frame = CGRect(x: left, y: rect.minY + 8, width: right - left, height: rect.height)
            math.text.draw(with: frame, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        } else {
            // Without `usesLineFragmentOrigin`, the point is the baseline.
            let baseline = rect.minY + MarkdownStyler.bodyFont.ascender
            math.text.draw(with: CGRect(x: rect.minX, y: baseline, width: 10_000, height: 0), options: [], context: nil)
        }
    }

    /// The middle of the text's first line, where marks sit: the line's
    /// segment includes the spacing under it.
    private func textMidY(_ rect: CGRect) -> CGFloat {
        rect.minY + MarkdownStyler.bodyLineHeight / 2 + 1
    }

    private func drawBullet(_ range: NSRange) {
        guard let rect = rect(range) else { return }
        let size: CGFloat = (MarkdownStyler.bodyFont.pointSize * 0.37).rounded(.toNearestOrEven)
        let dot = CGRect(x: rect.midX - size / 2, y: textMidY(rect) - size / 2, width: size, height: size)
        Palette.secondaryText.setFill()
        PlatformBezierPath(ovalIn: dot).fill()
    }

    /// The box over a task's marker.
    func boxRect(for range: NSRange) -> CGRect? {
        guard let rect = rect(NSRange(location: range.location, length: 1)) else { return nil }
        let size = MarkdownStyler.taskMarkerWidth - 4
        return CGRect(x: rect.minX, y: textMidY(rect) - size / 2, width: size, height: size)
    }

    /// A bar down the quote's line, reaching the next line's, so the bars
    /// of a quote of several lines join.
    private func drawQuoteBar(_ range: NSRange, color: PlatformColor) {
        guard let rect = rect(range) else { return }
        // Down to the next line of the quote, so the bars of two lines
        // touch without overlapping, which would show a darker dot; the
        // last line's bar ends one line's pitch under its last row.
        let text = storage.string as NSString
        var end = 0, next = 0
        text.getLineStart(nil, end: &next, contentsEnd: &end, for: range)
        var bottom: CGFloat
        if next < text.length, text.character(at: next) == 62 /* > */, let below = self.rect(NSRange(location: next, length: 1)) {
            // Down to the next quote line, whatever the spacing between.
            bottom = below.minY
        } else {
            let lastRow = end > NSMaxRange(range) ? self.rect(NSRange(location: end - 1, length: 1)) : nil
            let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let pitch = style.flatMap { $0.maximumLineHeight > 0 ? $0.maximumLineHeight : nil }
                ?? (MarkdownStyler.bodyLineHeight + MarkdownStyler.paragraphStyle.lineSpacing + MarkdownStyler.paragraphStyle.paragraphSpacing)
            bottom = max(rect.minY, lastRow?.minY ?? rect.minY) + pitch
        }
        // A table's lines are as tall as its rows: the bar goes down
        // beside the table.
        if storage.attribute(.markdownTable, at: range.location, effectiveRange: nil) != nil,
           let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle {
            bottom = max(bottom, rect.minY + style.maximumLineHeight)
        }
        let bar = CGRect(x: rect.minX + 1, y: rect.minY, width: 3, height: bottom - rect.minY)
        color.setFill()
        Self.roundedPath(bar, radius: 0).fill()
    }

    private func drawRule(_ range: NSRange) {
        guard let rect = rect(range) else { return }
        Palette.border.setFill()
        Self.roundedPath(CGRect(x: left, y: textMidY(rect).rounded() - 0.5, width: right - left, height: 1), radius: 0).fill()
    }

    private func drawImage(_ image: PlatformImage, below range: NSRange) {
        guard let rect = rect(range), let size = imageSize(range.location) else { return }
        let lineBottom = rect.minY + min(rect.height, MarkdownStyler.bodyLineHeight + 2)
        let frame = CGRect(x: left, y: lineBottom + 6, width: size.width, height: size.height)
        Self.withSavedState {
            Self.roundedPath(frame, radius: Theme.cardRadius).addClip()
            #if os(macOS)
            image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            #else
            image.draw(in: frame)
            #endif
        }
    }

    // MARK: Drawing

    static func roundedPath(_ rect: CGRect, radius: CGFloat) -> PlatformBezierPath {
        #if os(macOS)
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        #else
        UIBezierPath(roundedRect: rect, cornerRadius: radius)
        #endif
    }

    static func withSavedState(_ body: () -> Void) {
        #if os(macOS)
        NSGraphicsContext.saveGraphicsState()
        body()
        NSGraphicsContext.restoreGraphicsState()
        #else
        UIGraphicsGetCurrentContext()?.saveGState()
        body()
        UIGraphicsGetCurrentContext()?.restoreGState()
        #endif
    }
}
