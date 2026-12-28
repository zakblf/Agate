import SwiftUI

/// With no model yet: whose it can be. The button to connect one is where
/// the field will be.
struct ConnectModel: View {
    #if os(macOS)
    private static let titleFont = Font.system(size: 16, weight: .semibold)
    private static var whose: String { String(localized: "An app you have, an API key or a local model.") }
    #else
    private static let titleFont = Font.title3.weight(.semibold)
    private static var whose: String { String(localized: "An API key or a local model.") }
    #endif

    var body: some View {
        VStack(spacing: 6) {
            LogoFan()
                .padding(.bottom, 18)
            Text("Bring Your Own AI")
                .font(Self.titleFont)
            Text(Self.whose)
                .font(Theme.chatSmall)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
    }
}

/// A few logos held as cards, each cut out of the one before it.
private struct LogoFan: View {
    #if os(macOS)
    private static let first = "claude-code"
    #else
    private static let first = "anthropic"
    #endif
    private static let cards: [(logo: String, angle: Double, drop: CGFloat)] = [
        (first, -10, 5), ("openai", -3, 0), ("google", 4, 0), ("ollama", 11, 6),
    ]
    private static let size: CGFloat = 44
    private static let gap: CGFloat = 3

    var body: some View {
        HStack(spacing: -8) {
            ForEach(Self.cards, id: \.logo) { card in
                ZStack {
                    RoundedRectangle(cornerRadius: Self.size * 0.27 + Self.gap, style: .continuous)
                        .frame(width: Self.size + Self.gap * 2, height: Self.size + Self.gap * 2)
                        .rotationEffect(.degrees(card.angle))
                        .offset(y: card.drop)
                        .blendMode(.destinationOut)
                    Image("model-" + card.logo)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.size, height: Self.size)
                        .rotationEffect(.degrees(card.angle))
                        .offset(y: card.drop)
                }
                .frame(width: Self.size, height: Self.size)
            }
        }
        // Room for what the angles take past the frames.
        .padding(12)
        .compositingGroup()
        .padding(-12)
        .accessibilityHidden(true)
    }
}

/// Agate's stone, in the three tones of the accent; in Ink, one color with
/// its band cut out.
struct Stone: View {
    let size: CGFloat

    var body: some View {
        let accent = AccentChoice.current
        ZStack {
            layer("stone").foregroundStyle(Theme.accent)
            layer("stone-band").foregroundStyle(accent.iconBand)
                // Whatever is behind shows through: a page or glass.
                .blendMode(accent.isMonochrome ? .destinationOut : .normal)
            layer("stone-core").foregroundStyle(accent.isMonochrome ? Theme.accent : accent.iconCore)
        }
        .compositingGroup()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func layer(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
    }
}
