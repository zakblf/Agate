import SwiftUI

/// The logo of an app or a provider the chat answers with, on its own
/// tile; a plain server for one of the person's that has none. With its
/// kind, a small disc in its corner says where the answers come from.
struct ModelLogo: View {
    let source: ModelSource
    var size: CGFloat = 26
    var showsKind = false

    var body: some View {
        if showsKind {
            let side = size * 0.56
            let gap = size * 0.055
            // Cut out of the logo, so the panel shows between the two.
            tile
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .frame(width: side + gap * 2, height: side + gap * 2)
                        .offset(x: size * 0.13 + gap, y: size * 0.13 + gap)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .overlay(alignment: .bottomTrailing) {
                    KindDisc(kind: source.kind, side: side)
                        .offset(x: size * 0.13, y: size * 0.13)
                }
        } else {
            tile
        }
    }

    @ViewBuilder
    private var tile: some View {
        if let name = Self.asset(of: source) {
            Image(name)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "server.rack")
                .font(.system(size: size * 0.46))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: size, height: size)
                .background(Theme.fill, in: .rect(cornerRadius: size * 0.27, style: .continuous))
        }
    }

    private static func asset(of source: ModelSource) -> String? {
        switch source.id {
        case "claude-code", "codex", "gemini-cli", "copilot", "opencode", "anthropic", "openai", "google", "mistral", "openrouter": "model-" + source.id
        default:
            // A server is named by the person, or after what it runs.
            ["ollama", "lm studio"].first { source.name.localizedCaseInsensitiveContains($0) }
                .map { "model-" + $0.replacingOccurrences(of: " ", with: "-") }
        }
    }
}

/// Where a model's answers come from: a prompt for an app of this Mac, a
/// key for a service, a chip for a server of the person's. The one place
/// with several colors, as the logos it goes with: the soft and the deep
/// tones of Agate's Lilac, Honey and Ash.
private struct KindDisc: View {
    let kind: ModelSource.Kind
    let side: CGFloat

    var body: some View {
        Circle()
            .fill(tones.soft)
            .overlay {
                KindSymbol(kind: kind, size: side * 0.7)
                    .foregroundStyle(tones.deep)
            }
            .frame(width: side, height: side)
    }

    private var tones: (soft: Color, deep: Color) {
        let color: AccentChoice = switch kind {
        case .app: .lilac
        case .api: .honey
        case .local: .ash
        }
        return (color.iconBand, color.iconCore)
    }
}

/// The symbol of where a model comes from, the same in the disc on a logo
/// and in the list's filter, where `isLight` thins it beside the star. The
/// key and the chip are the system's; it has no prompt without its window,
/// too fine for the disc, so that one is drawn.
struct KindSymbol: View {
    let kind: ModelSource.Kind
    let size: CGFloat
    var isLight = false

    var body: some View {
        Group {
            switch kind {
            case .app: Prompt(lineWidth: isLight ? 1.6 : 2.7)
            case .api: symbol("key")
            case .local: symbol("cpu")
            }
        }
        .frame(width: size, height: size)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * (isLight ? 0.71 : 0.85), weight: isLight ? .regular : .bold))
    }
}

/// `>_`, on a grid of twenty.
private struct Prompt: Shape {
    let lineWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 4.5, y: 5.5))
        path.addLine(to: CGPoint(x: 9, y: 10))
        path.addLine(to: CGPoint(x: 4.5, y: 14.5))
        path.move(to: CGPoint(x: 10.5, y: 15))
        path.addLine(to: CGPoint(x: 16, y: 15))
        return path.strokedPath(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20).translatedBy(x: rect.minX, y: rect.minY))
    }
}
