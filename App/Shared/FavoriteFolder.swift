import SwiftUI

// Home's favorite as a folder, drawn the same on Mac and iPhone: a tinted
// back with a long tab, light enough to stand out of a dark page, the
// base's last three notes standing out of it as small cards (the card is
// the platform's own), and a front of tinted glass that blurs them and, in
// the dark, lets their colors through, the count large in its corner. Ink's
// is dark in the light too. Open (under the pointer, or under a finger), the
// back rises, the front tips toward you, the cards rise and spread. A locked
// base's folder holds three blank cards instead, a lock in place of the
// count. 182 by 164 points.

/// A folder's measures, the same for every one.
enum FolderMetrics {
    static let size = CGSize(width: 182, height: 164)
    /// A card standing in a folder.
    static let card = CGSize(width: 74, height: 106)
    /// How a folder opens and closes, on Mac and iPhone.
    static let spring = Animation.spring(duration: 0.45, bounce: 0.2)
    /// The empty band over the back's tab, which a page may leave out.
    static let topInset: CGFloat = 22
}

struct FavoriteFolderArt<Card: View>: View {
    /// The base's note count; nil for a locked base.
    let count: String?
    let isOpen: Bool
    /// The shown notes' ids, newest first, three at most.
    let cardIDs: [String]
    /// The card of the note at an index, `FolderMetrics.card` large.
    @ViewBuilder let card: (Int) -> Card
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let frontTop: CGFloat = 69
        ZStack(alignment: .top) {
            inside
            // The front's glass shows what is behind it blurred: the same
            // back and cards, drawn again under it.
            // The count nearly white on dark glass, a hint of the icon's
            // light band in it, and the icon's core on light glass.
            let accent = AccentChoice.current
            FolderFront(count: count, color: accent.hasDarkFolders(in: colorScheme) ? Color.white.mix(with: accent.iconBand, by: 0.35) : accent.iconCore) {
                inside.offset(y: -frontTop)
            }
            .rotation3DEffect(.degrees(isOpen ? -18 : -6), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
            .offset(y: frontTop)
        }
        .frame(width: FolderMetrics.size.width, height: FolderMetrics.size.height, alignment: .top)
    }

    /// What the front covers: the back, then a locked base's blank cards
    /// or an open one's notes, the newest in the middle and in front.
    private var inside: some View {
        ZStack(alignment: .top) {
            FolderBack()
                .offset(y: isOpen ? -6 : 0)
            if count == nil {
                // Three blank cards where the notes would stand, moving as
                // they do: the two behind light, the front one dark and
                // written on.
                ForEach([1, -1, 0], id: \.self) { place in
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    let paper = place == 0 ? self.paper.mix(with: .black, by: 0.26) : self.paper
                    shape
                        .fill(paper)
                        .overlay { shape.strokeBorder(.black.opacity(0.15), lineWidth: 0.5) }
                        .overlay(alignment: .topLeading) {
                            if place == 0 { Self.writing(on: paper, width: FolderMetrics.card.width) }
                        }
                        .frame(width: FolderMetrics.card.width, height: FolderMetrics.card.height)
                        .modifier(CardPlace(place: CGFloat(place), isOpen: isOpen))
                }
            } else {
                ForEach(Array(cardIDs.prefix(3).enumerated().reversed()), id: \.element) { index, _ in
                    card(index)
                        .modifier(CardPlace(place: CGFloat([0, -1, 1][index]), isOpen: isOpen))
                }
            }
        }
        .frame(width: FolderMetrics.size.width, height: FolderMetrics.size.height, alignment: .top)
    }

    /// Blank paper: a warm gray with the theme's light band in it (neutral
    /// mineral gray for Ink, away from the back's).
    private var paper: Color {
        let accent = AccentChoice.current
        if accent.isMonochrome { return Color(.sRGB, white: 0.74) }
        return Color(.sRGB, red: 0x4A / 255, green: 0x45 / 255, blue: 0x42 / 255).mix(with: accent.iconBand, by: 0.74)
    }

    /// A few lines of a document on a dark card, to be guessed through the
    /// glass, nothing to read.
    private static func writing(on paper: Color, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach([0.82, 0.94, 0.7, 0.88, 0.5], id: \.self) { share in
                Capsule()
                    .fill(paper.mix(with: .white, by: 0.15))
                    .frame(width: (width - 24) * share, height: 2)
            }
        }
        .padding(.top, 16)
        .padding(.leading, 12)
    }
}

/// Where a card stands in a folder: in the middle (0), on the left (-1) or
/// on the right (1), tilted, higher and further apart when it opens.
private struct CardPlace: ViewModifier {
    let place: CGFloat
    let isOpen: Bool

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(Double(place) * (isOpen ? 9 : 4)))
            .offset(
                x: place * (isOpen ? 50 : 40),
                y: 42 + (place == 0 ? (isOpen ? -20 : -3) : (isOpen ? -18 : 0)))
    }
}

/// A folder's back: a long tab on the left sloping down into the body,
/// one shape in the theme's color, paler in the light.
struct FolderBack: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = AccentChoice.current
        let tint = Theme.accent
        let isDark = accent.hasDarkFolders(in: colorScheme)
        func tone(_ red: Double, _ green: Double, _ blue: Double, _ share: Double, mono: Double = 0) -> Color {
            if accent.isMonochrome { return Color(.sRGB, white: mono) }
            return Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255).mix(with: tint, by: share)
        }
        // In the dark, a mid-gray that stands out of a black page; in the
        // light, a pale glass of the theme's color, or Ink's deeper gray.
        let isInkInLight = isDark && colorScheme != .dark
        let stops: [Gradient.Stop] = isDark
            ? [
                .init(color: tone(0x99, 0x96, 0x94, 0.35, mono: isInkInLight ? 0.44 : 0.59), location: 0),
                .init(color: tone(0x73, 0x70, 0x6E, 0.3, mono: isInkInLight ? 0.36 : 0.44), location: 1),
            ]
            : [
                .init(color: tone(0xEF, 0xEB, 0xE8, 0.34).opacity(0.85), location: 0),
                .init(color: tone(0xE6, 0xE1, 0xDE, 0.24).opacity(0.75), location: 0.5),
                .init(color: tone(0xE2, 0xDD, 0xDA, 0.2).opacity(0.8), location: 1),
            ]
        let edge: Color = isDark ? .white : .black
        // Only the page stands behind the back: its glass is the tint on it.
        return FolderBackShape()
            .fill(Theme.page)
            .overlay {
                FolderBackShape().fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                FolderBackShape().stroke(LinearGradient(
                    stops: isDark
                        ? [
                            .init(color: edge.opacity(0.38), location: 0),
                            .init(color: edge.opacity(0.06), location: 0.35),
                            .init(color: edge.opacity(0.04), location: 1),
                        ]
                        : [
                            .init(color: .white.opacity(0.9), location: 0),
                            .init(color: edge.opacity(0.06), location: 0.35),
                            .init(color: edge.opacity(0.08), location: 1),
                        ],
                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }
}

/// A folder's back as one outline, drawn on 182 by 164: a tab nearly half
/// as wide as the folder, then a long soft slope down to the body's top.
struct FolderBackShape: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width / 182, y = rect.height / 164
        func p(_ px: CGFloat, _ py: CGFloat) -> CGPoint { CGPoint(x: rect.minX + px * x, y: rect.minY + py * y) }
        var path = Path()
        path.move(to: p(0, 50))
        path.addLine(to: p(0, 31))
        path.addQuadCurve(to: p(9, 22), control: p(0, 22))
        path.addLine(to: p(72, 22))
        path.addCurve(to: p(120, 36), control1: p(92, 22), control2: p(96, 36))
        path.addLine(to: p(168, 36))
        path.addQuadCurve(to: p(182, 50), control: p(182, 36))
        path.addLine(to: p(182, 143))
        path.addQuadCurve(to: p(168, 157), control: p(182, 157))
        path.addLine(to: p(14, 157))
        path.addQuadCurve(to: p(0, 143), control: p(0, 157))
        path.closeSubpath()
        return path
    }
}

/// A folder's front: tinted glass that blurs the notes behind it, a soft
/// light at its top, the count large in its corner, or a lock when the
/// base is locked.
struct FolderFront<Behind: View>: View {
    let count: String?
    let color: Color
    /// What stands behind the front, placed as it is behind it.
    @ViewBuilder let behind: Behind
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let accent = AccentChoice.current
        let isDark = accent.hasDarkFolders(in: colorScheme)
        // In the dark, clear glass the notes' colors come through, darker
        // toward the count, and sooner over the light's white cards; frosted
        // pale glass in the light.
        func tone(_ white: Double, _ share: Double) -> Color {
            let gray = Color(.sRGB, white: white)
            return accent.isMonochrome ? gray : gray.mix(with: Theme.accent, by: share)
        }
        let glass = isDark
            ? [tone(0.48, 0.25).opacity(0.36), tone(0.16, 0.25).opacity(0.74)]
            : [tone(0.96, 0.22).opacity(0.72)]
        // The same glass open or closed: the page and what stands behind,
        // blurred, under the tint. A material would blur nothing here: the
        // front turns in 3D, drawn apart from the window.
        return Theme.page
            .overlay(alignment: .top) {
                behind
                    .blur(radius: 9)
                    .saturation(isDark ? 1.6 : 1)
                    .brightness(isDark ? 0.05 : 0)
            }
            .clipShape(shape)
            .overlay {
                shape.fill(LinearGradient(
                    colors: glass, startPoint: .top, endPoint: UnitPoint(x: 0.5, y: colorScheme == .dark ? 1 : 0.78)))
            }
            .overlay {
                shape.fill(LinearGradient(
                    stops: [.init(color: .white.opacity(0.1), location: 0), .init(color: .white.opacity(0), location: 0.38)],
                    startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .top) {
                // A thin line of light along the top edge.
                shape.stroke(LinearGradient(
                    stops: [.init(color: .white.opacity(isDark ? 0.6 : 0.28), location: 0), .init(color: .white.opacity(0), location: 0.04)],
                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .overlay { shape.strokeBorder(isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.12), lineWidth: 1) }
            .overlay(alignment: .bottomLeading) {
                // The lock set as text, so it stands as tall as the
                // digits, on their line.
                (count.map { Text($0) } ?? Text(Image(systemName: "lock.fill")))
                    .font(.system(size: 26, weight: .bold))
                    .lineLimit(1)
                    .foregroundStyle(color)
                    .padding(.leading, 13)
                    .padding(.bottom, 8)
            }
            .frame(height: 88)
    }
}

/// A note without a picture: one of fifteen shapes in the accent and the
/// icon's core and band colors, picked from its title, and its title.
/// Drawn on a card 150 by 206, then fitted to the card's size.
struct FavoriteShape: View {
    let title: String

    var body: some View {
        let shape = Self.shape(of: title)
        let accent = AccentChoice.current
        GeometryReader { proxy in
            let scale = proxy.size.width / 150
            ZStack(alignment: shape.titleOnTop ? .topLeading : .bottomLeading) {
                Canvas { context, canvas in
                    // Its width fitted, its shape kept: a wider card shows
                    // the top of it.
                    context.scaleBy(x: canvas.width / 150, y: canvas.width / 150)
                    Self.draw(shape.index, in: &context, accent: Theme.accent, core: accent.iconCore, band: accent.iconBand)
                }
                Text(title)
                    .font(.system(size: 16 * scale, weight: .semibold))
                    .foregroundStyle(shape.index >= 8 ? AnyShapeStyle(Theme.onAccent) : AnyShapeStyle(.primary))
                    .lineLimit(3)
                    .padding(14 * scale)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: shape.titleOnTop ? .topLeading : .bottomLeading)
        }
    }

    /// The shape of a title, the same on every launch: not `hashValue`,
    /// which changes from one to the next.
    static func shape(of title: String) -> (index: Int, titleOnTop: Bool) {
        var hash: UInt32 = 7
        for scalar in title.unicodeScalars { hash = hash &* 31 &+ scalar.value }
        let index = Int(hash % 15)
        return (index, [3, 5, 9, 11, 13, 14].contains(index))
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }

    private static func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
    }

    private static func draw(_ index: Int, in context: inout GraphicsContext, accent: Color, core: Color, band: Color) {
        let whole = Path(CGRect(x: 0, y: 0, width: 150, height: 206))
        switch index {
        case 0: // Duo
            context.fill(circle(58, 76, 36), with: .color(accent))
            var screen = context
            screen.blendMode = .screen
            screen.fill(circle(92, 76, 36), with: .color(core))
        case 1: // Grid
            for row in 0..<3 {
                for column in 0..<3 {
                    let center = (CGFloat(45 + 30 * column), CGFloat(44 + 30 * row))
                    context.fill(circle(center.0, center.1, 10), with: .color((row + column) % 2 == 0 ? accent : core))
                }
            }
        case 2: // Bauhaus
            context.fill(Path(CGRect(x: 26, y: 40, width: 64, height: 64)), with: .color(core))
            context.fill(circle(92, 86, 34), with: .color(accent))
        case 3: // Half moons
            for i in 0..<3 {
                let center = CGPoint(x: 25 + 50 * CGFloat(i), y: 181)
                var top = Path()
                top.addRelativeArc(center: center, radius: 25, startAngle: .degrees(180), delta: .degrees(180))
                top.closeSubpath()
                var bottom = Path()
                bottom.addRelativeArc(center: center, radius: 25, startAngle: .degrees(0), delta: .degrees(180))
                bottom.closeSubpath()
                context.fill(top, with: .color(accent))
                context.fill(bottom, with: .color(core))
            }
        case 4: // Eclipse
            context.fill(circle(70, 80, 38), with: .color(accent))
            context.stroke(circle(86, 70, 38), with: .color(band), lineWidth: 2)
        case 5: // Mountains
            context.fill(polygon([(30, 206), (104, 96), (178, 206)]), with: .color(core))
            context.fill(polygon([(-28, 206), (46, 122), (120, 206)]), with: .color(accent))
        case 6: // Hourglass
            context.fill(polygon([(38, 26), (112, 26), (75, 80)]), with: .color(accent))
            context.fill(polygon([(75, 80), (112, 134), (38, 134)]), with: .color(core))
        case 7: // Rings
            context.stroke(circle(58, 78, 30), with: .color(core), lineWidth: 12)
            context.stroke(circle(92, 78, 30), with: .color(accent), lineWidth: 12)
        case 8: // Tone on tone
            context.fill(whole, with: .color(accent))
            context.fill(circle(104, 68, 58), with: .color(core))
            context.fill(circle(30, 34, 11), with: .color(core))
        case 9: // Quarter
            context.fill(whole, with: .color(accent))
            var quarter = Path()
            quarter.move(to: CGPoint(x: 150, y: 206))
            quarter.addRelativeArc(center: CGPoint(x: 150, y: 206), radius: 136, startAngle: .degrees(270), delta: .degrees(-90))
            quarter.closeSubpath()
            context.fill(quarter, with: .color(core))
        case 10: // Bands
            context.fill(whole, with: .color(accent))
            context.fill(polygon([(0, 70), (150, 20), (150, 46), (0, 96)]), with: .color(core))
            context.fill(polygon([(0, 112), (150, 62), (150, 88), (0, 138)]), with: .color(core))
        case 11: // Polka dots
            context.fill(whole, with: .color(accent))
            for x in [31, 75, 119] as [CGFloat] {
                for y in [128, 172] as [CGFloat] { context.fill(circle(x, y, 19), with: .color(core)) }
            }
        case 12: // Stripes
            context.fill(whole, with: .color(accent))
            for x in [7, 37, 67, 97, 127] as [CGFloat] {
                context.fill(Path(CGRect(x: x, y: 0, width: 15, height: 118)), with: .color(core))
            }
        case 13: // Checks
            context.fill(whole, with: .color(accent))
            for (x, y) in [(0, 156), (100, 156), (50, 106)] as [(CGFloat, CGFloat)] {
                context.fill(Path(CGRect(x: x, y: y, width: 50, height: 50)), with: .color(core))
            }
        default: // Summit
            context.fill(whole, with: .color(core))
            context.fill(polygon([(-10, 206), (75, 104), (160, 206)]), with: .color(accent))
        }
    }
}

extension AccentChoice {
    /// Whether Home's folders are of dark glass: in the dark, and in the
    /// light for Ink, whose pale gray would be lost on the page.
    func hasDarkFolders(in scheme: ColorScheme) -> Bool {
        scheme == .dark || isMonochrome
    }

    /// The deep tone of the accent's icon (docs/brand/colors.json).
    var iconCore: Color {
        switch self {
        case .apricot: Self.srgb(0xB73701)
        case .coral: Self.srgb(0xA91508)
        case .rose: Self.srgb(0xA61169)
        case .lilac: Self.srgb(0x5E0CB9)
        case .sky: Self.srgb(0x014BBC)
        case .mint: Self.srgb(0x037337)
        case .honey: Self.srgb(0xA27408)
        case .ash: Self.srgb(0x76594D)
        case .ink: Self.inkCore
        }
    }

    /// The light band of the accent's icon (docs/brand/colors.json).
    var iconBand: Color {
        switch self {
        case .apricot: Self.srgb(0xFFC0AD)
        case .coral: Self.srgb(0xFDB2A5)
        case .rose: Self.srgb(0xFEB0D2)
        case .lilac: Self.srgb(0xBEA9FD)
        case .sky: Self.srgb(0x9FC2FF)
        case .mint: Self.srgb(0xA0DEAF)
        case .honey: Self.srgb(0xEECC91)
        case .ash: Self.srgb(0xDDC9C1)
        case .ink: Self.srgb(0xD1D1D6)
        }
    }

    private static var inkCore: Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: "Agate.iconCore.ink") { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(srgbRed: dark ? 0xD1 / 255 : 0x2C / 255,
                           green: dark ? 0xD1 / 255 : 0x2C / 255,
                           blue: dark ? 0xD6 / 255 : 0x2E / 255, alpha: 1)
        })
        #else
        Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            return UIColor(red: dark ? 0xD1 / 255 : 0x2C / 255,
                           green: dark ? 0xD1 / 255 : 0x2C / 255,
                           blue: dark ? 0xD6 / 255 : 0x2E / 255, alpha: 1)
        })
        #endif
    }

    private static func srgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
