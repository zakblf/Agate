#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Shiki

/// Colors a code block's text by its language, with Shiki's grammars, in
/// GitHub's light and dark themes at once: one color per token that
/// follows the appearance, so a change of mode colors nothing again.
///
/// A small block in a language already used highlights as the note is
/// styled, so typing in it never flashes; anything else highlights away
/// from the main thread and posts `didHighlight`, and the editor styles its
/// code blocks again from the cache.
@MainActor
final class CodeHighlighter {
    static let shared = CodeHighlighter()
    static let didHighlight = Notification.Name("AgateCodeDidHighlight")

    /// One colored stretch of a block, in UTF-16 offsets from its start.
    struct Run: Sendable {
        let location: Int
        let length: Int
        let color: UInt64?
        let italic: Bool
        let bold: Bool
    }

    /// Above this, a block highlights in the background even in a language
    /// already loaded; above the limit, not at all.
    private static let synchronousLimit = 4_000
    private static let highlightLimit = 100_000
    private static let cacheLimit = 300
    private nonisolated static let themes = [
        ShikiThemeVariant(colorName: "light", themeName: "github-light"),
        ShikiThemeVariant(colorName: "dark", themeName: "github-dark"),
    ]

    /// Made on the first block to color: the grammars load as they are
    /// needed, never at launch.
    private lazy var engine: ShikiHighlighter? = try? ShikiHighlighter(defaultTheme: "github-light")
    /// Every language id and alias Shiki knows, lowercased.
    private lazy var languages: Set<String> = Set(BundledShikiAssets.shared.languages.flatMap { [$0.id] + $0.aliases }.map { $0.lowercased() })
    private var cache: [String: [Run]] = [:]
    private var pending: Set<String> = []
    /// Languages whose grammar is compiled: their small blocks color at once.
    private var warmed: Set<String> = []
    private var colors: [UInt64: PlatformColor] = [:]

    private init() {}

    /// The fence's language, if Shiki has its grammar.
    func language(_ name: Substring) -> String? {
        let name = name.lowercased()
        guard !name.isEmpty, !["text", "txt", "plain", "plaintext", "math", "mermaid"].contains(name) else { return nil }
        return languages.contains(name) ? name : nil
    }

    /// The colors of `code`, or nil while they are being worked out.
    func runs(for code: String, language: String) -> [Run]? {
        let length = code.utf16.count
        guard length > 0, length <= Self.highlightLimit, let engine else { return [] }
        let key = language + "\u{1}" + code
        if let cached = cache[key] { return cached }
        if warmed.contains(language), pending.isEmpty, length <= Self.synchronousLimit {
            let runs = Self.tokenize(engine, code: code, language: language)
            store(runs, for: key)
            return runs
        }
        guard pending.insert(key).inserted else { return nil }
        Task.detached(priority: .userInitiated) {
            let runs = Self.tokenize(engine, code: code, language: language)
            await MainActor.run {
                let highlighter = CodeHighlighter.shared
                highlighter.pending.remove(key)
                highlighter.warmed.insert(language)
                highlighter.store(runs, for: key)
                NotificationCenter.default.post(name: Self.didHighlight, object: nil)
            }
        }
        return nil
    }

    /// The color of a run, light and dark, made once per pair.
    func color(_ pair: UInt64) -> PlatformColor {
        if let color = colors[pair] { return color }
        let light = Self.color(UInt32(pair >> 32)), dark = Self.color(UInt32(pair & 0xFFFF_FFFF))
        #if os(macOS)
        let color = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
        #else
        let color = UIColor { $0.userInterfaceStyle == .dark ? dark : light }
        #endif
        colors[pair] = color
        return color
    }

    private func store(_ runs: [Run], for key: String) {
        if cache.count >= Self.cacheLimit { cache.removeAll(keepingCapacity: true) }
        cache[key] = runs
    }

    /// 0xRRGGBBAA as a color.
    private nonisolated static func color(_ rgba: UInt32) -> PlatformColor {
        let red = CGFloat(rgba >> 24 & 0xFF) / 255, green = CGFloat(rgba >> 16 & 0xFF) / 255
        let blue = CGFloat(rgba >> 8 & 0xFF) / 255, alpha = CGFloat(rgba & 0xFF) / 255
        #if os(macOS)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    /// `#rgb`, `#rrggbb` or `#rrggbbaa` as 0xRRGGBBAA.
    private nonisolated static func rgba(_ hex: String?) -> UInt32? {
        guard var digits = hex.map({ $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }) else { return nil }
        if digits.count == 3 || digits.count == 4 { digits = digits.map { "\($0)\($0)" }.joined() }
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        return digits.count == 6 ? value << 8 | 0xFF : value
    }

    private nonisolated static func tokenize(_ engine: ShikiHighlighter, code: String, language: String) -> [Run] {
        guard let lines = try? engine.codeToTokensWithThemes(code, language: language, themes: themes) else { return [] }
        var runs: [Run] = []
        for line in lines {
            for token in line {
                let length = token.content.utf16.count
                guard length > 0, let light = token.variants["light"] else { continue }
                let dark = token.variants["dark"]
                let style = light.fontStyle.flatMap { $0 == .notSet ? nil : $0 } ?? []
                let color = rgba(light.color).map { light in UInt64(light) << 32 | UInt64(rgba(dark?.color) ?? light) }
                guard color != nil || !style.isEmpty else { continue }
                runs.append(Run(location: token.offset, length: length, color: color,
                                italic: style.contains(.italic), bold: style.contains(.bold)))
            }
        }
        return runs
    }
}
