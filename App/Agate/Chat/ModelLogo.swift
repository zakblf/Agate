import AppKit
import SwiftUI

/// The logo of an app or a provider the chat answers with, on its own
/// tile; a plain server for one of the person's that has none.
struct ModelLogo: View {
    let source: ModelSource
    var size: CGFloat = 26

    var body: some View {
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

    /// The logo as a menu shows it, which draws an image at its own size.
    static func menuImage(of source: ModelSource) -> Image {
        guard let name = asset(of: source), let image = NSImage(named: name)?.copy() as? NSImage else {
            return Image(systemName: "server.rack")
        }
        image.size = NSSize(width: 16, height: 16)
        return Image(nsImage: image)
    }
}
