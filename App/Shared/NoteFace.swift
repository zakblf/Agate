import SwiftUI
import VaultKit

/// What a card shows in the place of a cover, for a note without one: the
/// start of the note on a sheet, as those standing in Home's folders; its
/// base's icon for a note without text; a padlock for a locked one, whose
/// text never shows, even open for now.
enum NoteFace: Hashable {
    case page([NotePreview.Line])
    case icon(IconChoice)
    case locked

    /// `icon` is the base's, as `base.json` keeps it.
    init(_ item: BaseItem, icon: String?) {
        if item.isLocked {
            self = .locked
            return
        }
        var lines = item.preview.map(NotePreview.lines) ?? [NotePreview.Line(.text, item.plainExcerpt)]
        // Written at the top of its text too, the title is under the sheet already.
        if let first = lines.first, first.kind == .heading, first.text.localizedCaseInsensitiveCompare(item.title) == .orderedSame {
            lines.removeFirst()
        }
        lines.removeAll { $0.text.isEmpty }
        self = lines.isEmpty ? .icon(IconChoice(icon) ?? .baseDefault) : .page(lines)
    }
}

/// A `NoteFace` on the gray of a cover's place, filling it.
struct NoteFaceView: View {
    let face: NoteFace
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Theme.fill
            .overlay {
                Canvas { context, size in
                    context.withCGContext { cgContext in
                        let rect = CGRect(origin: .zero, size: size)
                        #if os(macOS)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: true)
                        face.draw(in: rect, context: cgContext, isDark: isDark)
                        NSGraphicsContext.restoreGraphicsState()
                        #else
                        UIGraphicsPushContext(cgContext)
                        face.draw(in: rect, context: cgContext, isDark: isDark)
                        UIGraphicsPopContext()
                        #endif
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: Drawing

#if os(macOS)
private typealias FaceFont = NSFont
#else
private typealias FaceFont = UIFont
#endif

/// Drawn by hand, the same on both devices: the Mac's cards are drawn in one
/// pass, and a sheet of a dozen texts would cost the iPhone as many views.
extension NoteFace {
    /// Draws in a flipped context, over the gray of the cover's place.
    func draw(in rect: CGRect, context: CGContext, isDark: Bool) {
        guard rect.width > 0, rect.height > 0 else { return }
        // At its size on a card of two columns of an iPhone, and larger on a
        // larger card, up to a point.
        let scale = min(max(rect.width / 168, 1), 1.7)
        context.saveGState()
        context.clip(to: rect)
        switch self {
        case .page(let lines):
            Sheet(rect: rect, context: context, scale: scale, isDark: isDark).draw(lines)
        case .icon(.emoji(let emoji)):
            let text = NSAttributedString(string: emoji, attributes: [.font: FaceFont.systemFont(ofSize: 34 * scale)])
            let size = text.size()
            text.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        case .icon(.symbol(let name)):
            Self.symbol(name, size: 28 * scale, in: rect, isDark: isDark)
        case .locked:
            Self.symbol("lock.fill", size: 24 * scale, in: rect, isDark: isDark)
        }
        context.restoreGState()
    }

    private static func symbol(_ name: String, size: CGFloat, in rect: CGRect, isDark: Bool) {
        let color = PlatformColor(white: isDark ? 1 : 0, alpha: 0.4)
        func place(_ size: CGSize) -> CGRect {
            CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        }
        #if os(macOS)
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .regular).applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
        image.draw(in: place(image.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        #else
        let look = UIImage.SymbolConfiguration(pointSize: size, weight: .regular).applying(UIImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = UIImage(systemName: name, withConfiguration: look) else { return }
        image.draw(in: place(image.size))
        #endif
    }
}

#if os(macOS)
/// The faces drawn of late, as pictures: the cards on screen are drawn
/// again as the page scrolls, and setting a dozen texts each time showed.
@MainActor
enum NoteFaceCache {
    private final class Key: NSObject {
        let face: NoteFace
        let width: Int
        let height: Int
        let isDark: Bool

        init(face: NoteFace, width: Int, height: Int, isDark: Bool) {
            self.face = face
            self.width = width
            self.height = height
            self.isDark = isDark
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(face)
            hasher.combine(width)
            hasher.combine(height)
            hasher.combine(isDark)
            return hasher.finalize()
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return width == other.width && height == other.height && isDark == other.isDark && face == other.face
        }
    }

    /// A few screens of cards.
    private static let images: NSCache<Key, NSImage> = {
        let cache = NSCache<Key, NSImage>()
        cache.totalCostLimit = 48_000_000
        return cache
    }()

    static func draw(_ face: NoteFace, in rect: CGRect, context: CGContext, isDark: Bool) {
        let scale = max(abs(context.convertToDeviceSpace(CGSize(width: 1, height: 1)).width), 1)
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        let key = Key(face: face, width: width, height: height, isDark: isDark)
        guard let image = images.object(forKey: key) ?? picture(key, scale: scale) else {
            return face.draw(in: rect, context: context, isDark: isDark)
        }
        image.draw(
            in: CGRect(origin: rect.origin, size: image.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
            hints: nil)
    }

    /// Lets them go, when the vault locks.
    static func removeAll() { images.removeAllObjects() }

    private static func picture(_ key: Key, scale: CGFloat) -> NSImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: key.width, height: key.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let size = CGSize(width: CGFloat(key.width) / scale, height: CGFloat(key.height) / scale)
        context.translateBy(x: 0, y: CGFloat(key.height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        key.face.draw(in: CGRect(origin: .zero, size: size), context: context, isDark: key.isDark)
        NSGraphicsContext.restoreGraphicsState()
        guard let drawn = context.makeImage() else { return nil }
        let image = NSImage(cgImage: drawn, size: size)
        images.setObject(image, forKey: key, cost: key.width * key.height * 4)
        return image
    }
}
#endif

/// The start of a note on a sheet that goes on under the cover's place,
/// which cuts it.
private struct Sheet {
    let rect: CGRect
    let context: CGContext
    let scale: CGFloat
    let isDark: Bool

    func draw(_ lines: [NotePreview.Line]) {
        let sheet = CGRect(
            x: rect.minX + 20 * scale, y: rect.minY + min(20 * scale, rect.height * 0.15),
            width: rect.width - 40 * scale, height: rect.height)
        let radius = 9 * scale
        fill(sheet, radius: radius, ground)
        // A thin line, as the folders' sheets.
        context.addPath(path(sheet.insetBy(dx: 0.25, dy: 0.25), radius: radius - 0.25))
        context.setStrokeColor(ink(isDark ? 0.14 : 0.15).cgColor)
        context.setLineWidth(0.5)
        context.strokePath()

        let padding = 13 * scale
        let x = sheet.minX + padding, width = sheet.width - padding * 2
        guard width > 0 else { return }
        var y = sheet.minY + padding
        var index = 0
        while index < lines.count, y < rect.maxY {
            let line = lines[index]
            if line.kind == .code {
                let end = lines[index...].firstIndex { $0.kind != .code } ?? lines.endIndex
                y += code(lines[index..<end].map(\.text), x: x, y: y, width: width) + 6 * scale
                index = end
                continue
            }
            switch line.kind {
            case .heading:
                y += text(line.text, font: .systemFont(ofSize: 11.5 * scale, weight: .semibold), color: ink(0.88), x: x, y: y, width: width)
            case .todo, .done:
                let isDone = line.kind == .done
                let indent = 15 * scale
                let height = text(
                    line.text, font: body, color: ink(isDone ? 0.4 : 0.7), isCut: true, x: x + indent, y: y, width: width - indent)
                box(CGRect(x: x, y: y + (height - 9 * scale) / 2, width: 9 * scale, height: 9 * scale), isDone: isDone)
                y += height
            case .bullet:
                let indent = 9 * scale
                text("•", font: body, color: ink(0.4), x: x, y: y, width: indent)
                y += text(line.text, font: body, color: ink(0.7), x: x + indent, y: y, width: width - indent)
            case .text, .code:
                y += text(line.text, font: body, color: ink(0.7), x: x, y: y, width: width)
            }
            y += 4 * scale
            index += 1
        }
    }

    private var body: FaceFont { .systemFont(ofSize: 9.5 * scale) }
    private var ground: PlatformColor { isDark ? PlatformColor(white: 0.16, alpha: 1) : PlatformColor(white: 1, alpha: 1) }

    private func ink(_ alpha: CGFloat) -> PlatformColor { PlatformColor(white: isDark ? 1 : 0, alpha: alpha) }

    private func path(_ rect: CGRect, radius: CGFloat) -> CGPath {
        RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
    }

    private func fill(_ rect: CGRect, radius: CGFloat, _ color: PlatformColor) {
        context.addPath(path(rect, radius: radius))
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    /// Draws a text, whole or cut to one line, and returns its height.
    @discardableResult
    private func text(
        _ string: String, font: FaceFont, color: PlatformColor, isCut: Bool = false, x: CGFloat, y: CGFloat, width: CGFloat
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 1.5 * scale
        style.lineBreakMode = isCut ? .byTruncatingTail : .byWordWrapping
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let height = text.boundingRect(with: size, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height.rounded(.up)
        text.draw(
            with: CGRect(x: x, y: y, width: width, height: height + 2 * scale), options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil)
        return height
    }

    /// The lines of a code block on their gray, each cut at its edge.
    private func code(_ lines: [String], x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let font = FaceFont.monospacedSystemFont(ofSize: 8.5 * scale, weight: .regular)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byClipping
        style.minimumLineHeight = 12.5 * scale
        style.maximumLineHeight = 12.5 * scale
        let inset = 6 * scale
        let block = CGRect(x: x, y: y, width: width, height: CGFloat(lines.count) * 12.5 * scale + inset * 2)
        fill(block, radius: 5 * scale, ink(isDark ? 0.07 : 0.05))
        let text = NSAttributedString(
            string: lines.joined(separator: "\n"), attributes: [.font: font, .foregroundColor: ink(0.65), .paragraphStyle: style])
        text.draw(
            with: block.insetBy(dx: inset, dy: inset), options: [.usesLineFragmentOrigin], context: nil)
        return block.height
    }

    /// The app's checkbox, small and in gray.
    private func box(_ box: CGRect, isDone: Bool) {
        let radius = 2.5 * scale
        guard isDone else {
            context.addPath(path(box.insetBy(dx: 0.5, dy: 0.5), radius: radius))
            context.setStrokeColor(ink(0.35).cgColor)
            context.setLineWidth(1)
            context.strokePath()
            return
        }
        fill(box, radius: radius, ink(0.35))
        let unit = box.width / 15
        context.move(to: CGPoint(x: box.minX + 4 * unit, y: box.midY + 0.5 * unit))
        context.addLine(to: CGPoint(x: box.minX + 6.5 * unit, y: box.midY + 3 * unit))
        context.addLine(to: CGPoint(x: box.maxX - 3.5 * unit, y: box.midY - 3 * unit))
        context.setStrokeColor(ground.cgColor)
        context.setLineWidth(1.8 * unit)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }
}
