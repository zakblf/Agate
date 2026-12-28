import SwiftUI

// Home's favorite as a folder, drawn the same on Mac and iPhone: a tinted
// back with a long tab, light enough to stand out of a dark page, the
// base's last three notes standing out of it as small cards, and a front of tinted glass that blurs them and, in
// the dark, lets their colors through, the count large in its corner. Ink's
// is dark in the light too. Open (under the pointer, or under a finger), the
// back rises, the front tips toward you, the cards rise and spread. A locked
// base's folder holds three sheets instead, a padlock hung on its front in
// place of the count, which says no as the folder opens. 182 by 164 points.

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

struct FavoriteFolderArt: View {
    let folder: FolderContent
    let isOpen: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let frontTop: CGFloat = 69
        ZStack(alignment: .top) {
            inside
            // The front's glass shows what is behind it blurred: the same
            // back and cards, drawn again under it.
            // The count nearly white on dark glass, a hint of the icon's
            // light band in it, and the icon's core, deepened, on light glass.
            let accent = folder.accent
            FolderFront(count: folder.count, accent: accent, color: accent.hasDarkFolders(in: colorScheme) ? Color.white.mix(with: accent.iconBand, by: 0.35) : accent.iconCore.mix(with: .black, by: 0.25)) {
                inside.offset(y: -frontTop)
            }
            .overlay(alignment: .top) {
                // On the front, so it tips with it, its shackle over the edge.
                if folder.count == nil {
                    FolderLock(accent: accent, isOpen: isOpen)
                        .offset(y: 13 - FolderLock.bodyTop)
                }
            }
            .rotation3DEffect(.degrees(isOpen ? -18 : -6), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
            .offset(y: frontTop)
        }
        .frame(width: FolderMetrics.size.width, height: FolderMetrics.size.height, alignment: .top)
    }

    /// What the front covers: the back, then a locked base's sheets or an
    /// open one's notes, the newest in the middle and in front.
    private var inside: some View {
        ZStack(alignment: .top) {
            FolderBack(accent: folder.accent)
                .offset(y: isOpen ? -6 : 0)
            if folder.count == nil {
                ForEach([2, 1, 0], id: \.self) { index in
                    FolderPaper(index: index)
                        .modifier(CardPlace(index: index, isOpen: isOpen))
                }
            } else {
                ForEach(Array(folder.cards.enumerated().reversed()), id: \.element.id) { index, card in
                    HomeFolderCard(card: card, index: index)
                        .modifier(CardPlace(index: index, isOpen: isOpen))
                }
            }
        }
        .frame(width: FolderMetrics.size.width, height: FolderMetrics.size.height, alignment: .top)
    }
}

/// Where a card stands in a folder: the first in the middle, the second on
/// the left, the third on the right, tilted, higher and further apart when
/// it opens.
private struct CardPlace: ViewModifier {
    let index: Int
    let isOpen: Bool

    func body(content: Content) -> some View {
        let place: CGFloat = [0, -1, 1][index]
        content
            .rotationEffect(.degrees(Double(place) * (isOpen ? 9 : 4)))
            .offset(
                x: place * (isOpen ? 50 : 40),
                y: 42 + (place == 0 ? (isOpen ? -20 : -3) : (isOpen ? -18 : 0)))
    }
}

/// A folder's back: a long tab on the left sloping down into the body,
/// one shape in its color, the theme's or its base's.
struct FolderBack: View {
    let accent: AccentChoice
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tint = Color(platform: accent.color)
        let isDark = accent.hasDarkFolders(in: colorScheme)
        // About half the color, in a warm gray that softens it.
        func tone(_ red: Double, _ green: Double, _ blue: Double, _ color: Color, _ share: Double, mono: Double = 0) -> Color {
            if accent.isMonochrome { return Color(.sRGB, white: mono) }
            return Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255).mix(with: color, by: share, in: .device)
        }
        // For Ink, a mid-gray that stands out of a black page, deeper in the
        // light.
        let isInkInLight = isDark && colorScheme != .dark
        let colors = isDark
            ? [
                tone(0x99, 0x96, 0x94, tint, 0.55, mono: isInkInLight ? 0.44 : 0.59),
                tone(0x73, 0x70, 0x6E, tint.mix(with: accent.iconCore, by: 0.35, in: .device), 0.5, mono: isInkInLight ? 0.36 : 0.44),
            ]
            : [tone(0xF1, 0xEE, 0xEB, tint, 0.5), tone(0xE8, 0xE4, 0xE1, tint, 0.38)]
        let edge: Color = isDark ? .white : .black
        return FolderBackShape()
            .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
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
/// light at its top, the count large in its corner, if it has one.
struct FolderFront<Behind: View>: View {
    let count: String?
    let accent: AccentChoice
    /// The count's.
    let color: Color
    /// What stands behind the front, placed as it is behind it.
    @ViewBuilder let behind: Behind
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        let isDark = accent.hasDarkFolders(in: colorScheme)
        // In the dark, clear glass the notes' colors come through, darker
        // toward the count, and sooner over the light's white cards; frosted
        // glass in the light.
        func tone(_ white: Double, _ color: Color, _ share: Double) -> Color {
            let gray = Color(.sRGB, white: white)
            return accent.isMonochrome ? gray : gray.mix(with: color, by: share, in: .device)
        }
        let tint = Color(platform: accent.color)
        let glass = isDark
            ? [
                tone(0.48, tint, 0.45).opacity(accent.isMonochrome ? 0.36 : 0.4),
                tone(0.16, tint.mix(with: .black, by: 0.1, in: .device), 0.45).opacity(0.74),
            ]
            : [tone(0.96, tint, 0.36).opacity(0.74), tone(0.96, tint, 0.4).opacity(0.74)]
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
                if let count {
                    Text(count)
                        .font(.system(size: 26, weight: .bold))
                        .lineLimit(1)
                        .foregroundStyle(color)
                        .padding(.leading, 13)
                        .padding(.bottom, 8)
                }
            }
            .frame(height: 88)
    }
}

/// The padlock of a locked base's folder: a soft body of brushed metal in
/// the accent, black for Ink and white in the dark, a polished steel
/// shackle, a sunk keyhole. It says no as the folder opens, swinging from
/// the top of its shackle.
private struct FolderLock: View {
    /// Where its body starts, under its shackle.
    nonisolated static let bodyTop: CGFloat = 27
    let accent: AccentChoice
    let isOpen: Bool
    @State private var refusals = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let paint = Paint(accent: accent, isDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack(alignment: .top) {
            shackle
            shape
                .fill(LinearGradient(colors: paint.body, startPoint: .top, endPoint: .bottom))
                .overlay { shape.fill(Self.brushed(shine: paint.shine)) }
                .overlay {
                    // Light on its edge, from above.
                    shape.strokeBorder(LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.85), location: 0), .init(color: .white.opacity(0.15), location: 0.3),
                            .init(color: .white.opacity(0.25), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
                .overlay { keyhole(paint) }
                .frame(height: 49)
                .padding(.top, Self.bodyTop)
        }
        .frame(width: 56, height: Self.bodyTop + 49)
        .compositingGroup()
        .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
        .keyframeAnimator(initialValue: 0.0, trigger: refusals) { lock, swing in
            lock
                .rotationEffect(.degrees(swing), anchor: .top)
                .offset(x: swing * -0.72)
        } keyframes: { _ in
            CubicKeyframe(-7, duration: 0.07)
            CubicKeyframe(5.8, duration: 0.14)
            CubicKeyframe(-4.2, duration: 0.14)
            CubicKeyframe(2.7, duration: 0.14)
            CubicKeyframe(-1.4, duration: 0.14)
            CubicKeyframe(0, duration: 0.14)
        }
        .onChange(of: isOpen) { if isOpen, !reducesMotion { refusals += 1 } }
    }

    /// Polished steel: a gray tube, dark at its edges, lit along its outside.
    private var shackle: some View {
        ZStack {
            Shackle(radius: 15)
                .stroke(
                    LinearGradient(colors: [gray(0.56), gray(0.43)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.4)),
                    lineWidth: 6.8)
            Shackle(radius: 15)
                .stroke(gray(0.73), lineWidth: 5.4)
            Shackle(radius: 15.6)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.15), location: 0), .init(color: .white, location: 0.28),
                            .init(color: .white.opacity(0.45), location: 0.5), .init(color: .white.opacity(0.95), location: 0.74),
                            .init(color: .white.opacity(0.2), location: 1),
                        ],
                        startPoint: UnitPoint(x: 0.18, y: 0.36), endPoint: UnitPoint(x: 0.82, y: 0.28)),
                    lineWidth: 2.6)
            Shackle(radius: 12.7)
                .stroke(.black.opacity(0.28), lineWidth: 0.7)
        }
    }

    /// Metal brushed in circles around the keyhole: two beams of light
    /// across it, a little shade between them.
    private static func brushed(shine: Double) -> AngularGradient {
        let stops = (0...24).map { step in
            let light = cos(Double(step) * .pi / 6)
            let color: Color = light > 0 ? .white.opacity(pow(light, 3) * shine) : .black.opacity(light * light * 0.12)
            return Gradient.Stop(color: color, location: Double(step) / 24)
        }
        return AngularGradient(stops: stops, center: .center, angle: .degrees(-40))
    }

    /// A keyhole in a round hollow, shaded at its top, in a ring of light.
    private func keyhole(_ paint: Paint) -> some View {
        ZStack {
            Circle()
                .fill(.white.opacity(0.28))
                .frame(width: 23.2, height: 23.2)
            Circle()
                .fill(LinearGradient(colors: paint.hollow, startPoint: .top, endPoint: .bottom))
                .frame(width: 21.4, height: 21.4)
            Circle()
                .fill(paint.floor)
                .frame(width: 19.8, height: 19.8)
                .offset(y: 0.6)
            ZStack(alignment: .top) {
                Circle()
                    .frame(width: 8.4, height: 8.4)
                Capsule()
                    .frame(width: 3.6, height: 14.2)
            }
            .foregroundStyle(paint.key)
            .offset(y: 0.4)
        }
    }

    /// Its colors, from the top down.
    @MainActor
    private struct Paint {
        let body: [Color]
        /// How bright the light on its metal is.
        let shine: Double
        let hollow: [Color]
        let floor: Color
        let key: Color

        init(accent: AccentChoice, isDark: Bool) {
            if !accent.isMonochrome {
                let color = Color(platform: accent.color), core = accent.iconCore
                body = [color.mix(with: .white, by: 0.17), color, color.mix(with: core, by: 0.7)]
                shine = 0.42
                hollow = [core.mix(with: .black, by: 0.12), color.mix(with: .white, by: 0.3)]
                floor = color.mix(with: core, by: 0.62)
                key = .white
            } else if isDark {
                body = [gray(0.97), gray(0.93), gray(0.77)]
                shine = 0.75
                hollow = [gray(0.53), gray(0.83)]
                floor = gray(0.87)
                key = gray(0.3)
            } else {
                body = [gray(0.3), gray(0.19), gray(0.08)]
                shine = 0.42
                hollow = [.black, gray(0.36)]
                floor = gray(0.14)
                key = .white
            }
        }
    }

    /// Down into the body on both sides, half a circle at its top.
    private struct Shackle: Shape {
        let radius: CGFloat

        func path(in rect: CGRect) -> Path {
            let center = CGPoint(x: rect.midX, y: rect.minY + 19)
            let foot = rect.minY + FolderLock.bodyTop + 8
            var path = Path()
            path.move(to: CGPoint(x: center.x - radius, y: foot))
            path.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            path.addLine(to: CGPoint(x: center.x + radius, y: foot))
            return path
        }
    }
}

private func gray(_ white: Double) -> Color { Color(.sRGB, white: white) }

/// A sheet standing in a folder, `FolderMetrics.card` large: light paper, in
/// the dark too, a few gray lines at its top, the only part seen over the
/// front, that stand for writing.
struct FolderPaper: View {
    /// Its place among the folder's, so that no two are written the same.
    let index: Int

    private static let shares: [CGFloat] = [0.98, 0.87, 0.95, 0.64]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.coverRadius, style: .continuous)
        let size = FolderMetrics.card
        shape
            .fill(gray(0.96))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(0..<8) { line in
                        Capsule()
                            .fill(gray(0.79))
                            .frame(width: (size.width - 20) * Self.shares[(line + index) % Self.shares.count], height: 2.5)
                    }
                }
                .padding(.top, 12)
                .padding(.leading, 10)
            }
            .overlay { shape.strokeBorder(.black.opacity(0.15), lineWidth: 0.5) }
            .frame(width: size.width, height: size.height)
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

    private static let inkCore = Color(platform: .adaptive(light: .rgb(0x2C2C2E), dark: .rgb(0xD1D1D6)))

    private static func srgb(_ hex: UInt32) -> Color { Color(platform: .rgb(hex)) }
}
