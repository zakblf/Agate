import SwiftUI

/// The logo of an app or a provider the chat answers with, on its own
/// tile; a plain server for one of the person's that has none. With its
/// kind, a small tile in its corner says where the answers come from.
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
                    RoundedRectangle(cornerRadius: side * 0.31 + gap, style: .continuous)
                        .frame(width: side + gap * 2, height: side + gap * 2)
                        .offset(x: size * 0.13 + gap, y: size * 0.13 + gap)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .overlay(alignment: .bottomTrailing) {
                    KindTile(kind: source.kind, side: side)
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
/// cloud for a service, a Mac for a server of the person's. The one place
/// with colors of its own, as the logos it goes with.
private struct KindTile: View {
    let kind: ModelSource.Kind
    let side: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.31, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            .overlay {
                KindSymbol(kind: kind)
                    .fill(.white)
                    .frame(width: side * 0.68, height: side * 0.68)
            }
            .frame(width: side, height: side)
    }

    private var colors: [Color] {
        switch kind {
        case .app: [Color(red: 0.56, green: 0.55, blue: 1), Color(red: 0.35, green: 0.34, blue: 0.84)]
        case .api: [Color(red: 0.35, green: 0.78, blue: 0.98), Color(red: 0.04, green: 0.48, blue: 1)]
        case .local: [Color(red: 0.42, green: 0.89, blue: 0.54), Color(red: 0.16, green: 0.65, blue: 0.27)]
        }
    }
}

/// Drawn for eight points, where a system symbol's lines are too fine.
private struct KindSymbol: Shape {
    let kind: ModelSource.Kind

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // On a grid of twenty.
        switch kind {
        case .app:
            path.move(to: CGPoint(x: 4.5, y: 5.5))
            path.addLine(to: CGPoint(x: 9, y: 10))
            path.addLine(to: CGPoint(x: 4.5, y: 14.5))
            path.move(to: CGPoint(x: 10.5, y: 15))
            path.addLine(to: CGPoint(x: 16, y: 15))
            path = path.strokedPath(StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round))
        case .api:
            path.addEllipse(in: CGRect(x: 1.3, y: 7.4, width: 8.8, height: 8.8))
            path.addEllipse(in: CGRect(x: 4.8, y: 3.7, width: 11, height: 11))
            path.addEllipse(in: CGRect(x: 11.1, y: 8.4, width: 7.8, height: 7.8))
            path.addRect(CGRect(x: 5.7, y: 10, width: 9.3, height: 6.2))
        case .local:
            path.addRoundedRect(in: CGRect(x: 4, y: 4, width: 12, height: 8.8), cornerSize: CGSize(width: 1.9, height: 1.9))
            path.addRoundedRect(in: CGRect(x: 1.5, y: 14.6, width: 17, height: 2.1), cornerSize: CGSize(width: 1.05, height: 1.05))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 20, y: rect.height / 20).translatedBy(x: rect.minX, y: rect.minY))
    }
}
