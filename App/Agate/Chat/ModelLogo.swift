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
/// and in the list's filter: `isLight` thins it there, beside the system's
/// star. The key is the system's; the prompt and the chip are drawn, as the
/// system's have lines too fine for the disc's eight points.
struct KindSymbol: View {
    let kind: ModelSource.Kind
    let size: CGFloat
    var isLight = false

    var body: some View {
        Group {
            if kind == .api {
                Image(systemName: isLight ? "key" : "key.fill")
                    .font(.system(size: size * (isLight ? 0.71 : 0.85), weight: isLight ? .regular : .semibold))
            } else {
                KindDrawing(kind: kind, isLight: isLight)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct KindDrawing: Shape {
    let kind: ModelSource.Kind
    let isLight: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // On a grid of twenty.
        let line = StrokeStyle(lineWidth: isLight ? 1.6 : 2.7, lineCap: .round, lineJoin: .round)
        switch kind {
        case .app:
            path.move(to: CGPoint(x: 4.5, y: 5.5))
            path.addLine(to: CGPoint(x: 9, y: 10))
            path.addLine(to: CGPoint(x: 4.5, y: 14.5))
            path.move(to: CGPoint(x: 10.5, y: 15))
            path.addLine(to: CGPoint(x: 16, y: 15))
            path = path.strokedPath(line)
        case .api:
            break
        case .local:
            for pin in [7.6, 12.4] {
                path.move(to: CGPoint(x: pin, y: 2.6))
                path.addLine(to: CGPoint(x: pin, y: 17.4))
                path.move(to: CGPoint(x: 2.6, y: pin))
                path.addLine(to: CGPoint(x: 17.4, y: pin))
            }
            let body = Path(roundedRect: CGRect(x: 4.6, y: 4.6, width: 10.8, height: 10.8), cornerRadius: 2.5)
            let core = isLight
                ? Path(roundedRect: CGRect(x: 6.2, y: 6.2, width: 7.6, height: 7.6), cornerRadius: 1.3)
                : Path(roundedRect: CGRect(x: 7.9, y: 7.9, width: 4.2, height: 4.2), cornerRadius: 1.1)
            path = path.strokedPath(StrokeStyle(lineWidth: isLight ? 1.5 : 1.9, lineCap: .round)).union(body).subtracting(core)
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20).translatedBy(x: rect.minX, y: rect.minY))
    }
}
