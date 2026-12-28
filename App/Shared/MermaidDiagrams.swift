#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CoreText
import JavaScriptCore
import WebKit

/// Mermaid diagrams, drawn by Pele, Obsidian's renderer (MIT, App/Shared/Pele):
/// a ```mermaid block shows its diagram off the line being edited, the same
/// on the Mac and the iPhone.
///
/// Pele turns the source into SVG in a JavaScriptCore context of its own,
/// away from the main thread and with no web page, measuring its labels
/// with the system font through Core Text; a web view only shows the SVG
/// (`MermaidView`). A diagram is drawn once per source, then cached; once
/// ready, `didRender` is posted and the editor styles its code blocks again.
@MainActor
final class MermaidDiagrams {
    static let shared = MermaidDiagrams()
    static let didRender = Notification.Name("AgateMermaidDidRender")

    struct Diagram {
        let svg: String
        /// Its natural size, scaled down to the column when wider.
        let size: CGSize
    }

    private static let cacheLimit = 100
    private var cache: [String: Diagram?] = [:]
    private var pending: Set<String> = []

    private init() {}

    /// The diagram of `source`, or nil while it is drawn or when Pele
    /// cannot read it: the block then shows as code.
    func diagram(for source: String) -> Diagram? {
        if let cached = cache[source] { return cached }
        guard source.utf16.count <= 50_000, pending.insert(source).inserted else { return nil }
        PeleEngine.shared.render(source) { svg, width, height in
            Task { @MainActor in
                let diagrams = MermaidDiagrams.shared
                diagrams.pending.remove(source)
                if diagrams.cache.count >= Self.cacheLimit { diagrams.cache.removeAll(keepingCapacity: true) }
                // A source Pele cannot read is remembered too, as nil.
                diagrams.cache[source] = .some(svg.map { Diagram(svg: $0, size: CGSize(width: width, height: height)) })
                NotificationCenter.default.post(name: Self.didRender, object: nil)
            }
        }
        return nil
    }

    /// Its size in a column `width` wide.
    static func size(of diagram: Diagram, in width: CGFloat) -> CGSize {
        guard diagram.size.width > width, diagram.size.width > 0 else { return diagram.size }
        return CGSize(width: width, height: (diagram.size.height * width / diagram.size.width).rounded(.up))
    }

    /// The page a web view shows a diagram in, in the editor's own colors
    /// and accent, its boxes rounded as the app's controls (8 points), light
    /// and dark: Pele draws with CSS variables,
    /// so the appearance changes without drawing the diagram again.
    static func page(for svg: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        :root { color-scheme: light dark; }
        html, body { margin: 0; padding: 0; background: transparent; overflow: hidden; -webkit-user-select: none; }
        svg.pele { display: block; margin: 0 auto; max-width: 100%; height: auto;
          --pele-radius: 8px; --pele-font: -apple-system, system-ui, sans-serif; \(variables(dark: false)) }
        @media (prefers-color-scheme: dark) { svg.pele { \(variables(dark: true)) } }
        </style></head><body>\(svg)</body></html>
        """
    }

    private static func variables(dark: Bool) -> String {
        // The page under the labels set on a line, as "Yes" on an arrow:
        // the line stops at the label instead of crossing it.
        #if os(macOS)
        let page: PlatformColor = Palette.page
        #else
        let page: PlatformColor = Theme.pageColor
        #endif
        return [("bg", page), ("fg", Palette.text), ("muted", Palette.secondaryText), ("line", Palette.secondaryText),
         ("surface", MarkdownStyler.codeBackground), ("surface-alt", Palette.border),
         ("border", Palette.tertiaryText), ("accent", MarkdownStyler.accentColor)]
            .map { "--pele-\($0.0): \(css($0.1, dark: dark));" }
            .joined(separator: " ")
    }

    /// A color of the app as CSS, in the light or dark appearance.
    private static func css(_ color: PlatformColor, dark: Bool) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 1
        #if os(macOS)
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            color.usingColorSpace(.sRGB)?.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        }
        #else
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #endif
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return "rgba(\(channel(red)), \(channel(green)), \(channel(blue)), \(String(format: "%.3f", alpha)))"
    }

    /// One configuration for every diagram's web view: one web process.
    static let webConfiguration: WKWebViewConfiguration = {
        let configuration = WKWebViewConfiguration()
        // The SVG is static: no script runs in its page.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        return configuration
    }()
}

/// Pele's JavaScript, loaded on the first diagram, never at launch, and
/// used only on its own queue.
private final class PeleEngine: @unchecked Sendable {
    static let shared = PeleEngine()

    private let queue = DispatchQueue(label: "Agate.Pele", qos: .userInitiated)
    private var context: JSContext?
    private var renderFunction: JSValue?
    private var fonts: [Int: CTFont] = [:]

    func render(_ source: String, then done: @escaping @Sendable (String?, CGFloat, CGFloat) -> Void) {
        queue.async { [self] in
            guard let render = load(),
                  let result = render.call(withArguments: [source]), result.isObject,
                  let svg = result.forProperty("svg")?.toString(), svg.hasPrefix("<svg") else {
                done(nil, 0, 0)
                return
            }
            done(svg, CGFloat(result.forProperty("width")?.toDouble() ?? 0), CGFloat(result.forProperty("height")?.toDouble() ?? 0))
        }
    }

    private func load() -> JSValue? {
        if let renderFunction { return renderFunction }
        guard context == nil else { return nil }
        guard let url = Bundle.main.url(forResource: "pele.global", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8),
              let context = JSContext() else { return nil }
        self.context = context
        context.name = "Pele"
        context.evaluateScript(script, withSourceURL: url)
        // Labels measured as the system font draws them in the web view.
        let measure: @convention(block) (String, Double, Int) -> Double = { [unowned self] text, size, style in
            width(of: text, size: size, style: style)
        }
        context.setObject(unsafeBitCast(measure, to: AnyObject.self), forKeyedSubscript: "agateMeasure" as NSString)
        context.evaluateScript("""
            var agateRender = function (source) {
              try {
                var r = pele.render(source, {
                  measurer: { width: function (t, s, f) { return agateMeasure(t, s, f); } },
                  fontFamily: '-apple-system, system-ui, sans-serif', fontFamilyMono: 'Menlo, monospace',
                  responsive: false, links: false, images: false
                });
                return { svg: r.svg, width: r.width, height: r.height };
              } catch (e) { return null; }
            };
            """)
        renderFunction = context.objectForKeyedSubscript("agateRender")
        return renderFunction?.isObject == true ? renderFunction : nil
    }

    /// Pele's styles: 1 bold, 2 italic, 4 monospaced.
    private func width(of text: String, size: Double, style: Int) -> Double {
        let key = Int(size * 100) << 3 | (style & 7)
        let font: CTFont
        if let cached = fonts[key] {
            font = cached
        } else {
            let base = style & 4 != 0
                ? CTFontCreateWithName("Menlo" as CFString, size, nil)
                : CTFontCreateUIFontForLanguage(style & 1 != 0 ? .emphasizedSystem : .system, size, nil)
                    ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            var traits: CTFontSymbolicTraits = []
            if style & 1 != 0, style & 4 != 0 { traits.insert(.traitBold) }
            if style & 2 != 0 { traits.insert(.traitItalic) }
            font = traits.isEmpty ? base : CTFontCreateCopyWithSymbolicTraits(base, size, nil, traits, traits) ?? base
            fonts[key] = font
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }
}

/// A diagram over its folded code, in the editor: its SVG in a web view
/// that runs no script and takes no click. A click or tap edits the code.
/// VoiceOver reads "Diagram" from the text, not this view.
#if os(macOS)
@MainActor
final class MermaidView: NSView {
    private let webView = WKWebView(frame: .zero, configuration: MermaidDiagrams.webConfiguration)
    private var page = ""
    /// Where the block is in the text, which a click edits.
    var location = 0
    var edit: ((Int) -> Void)?

    init() {
        super.init(frame: .zero)
        webView.setValue(false, forKey: "drawsBackground")
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !isHidden && frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        edit?(location)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { nil }
}
#else
@MainActor
final class MermaidView: UIView {
    private let webView = WKWebView(frame: .zero, configuration: MermaidDiagrams.webConfiguration)
    private var page = ""
    var location = 0
    var edit: ((Int) -> Void)?

    init() {
        super.init(frame: .zero)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(webView)
        accessibilityElementsHidden = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped() {
        edit?(location)
    }
}
#endif

extension MermaidView {
    /// Loads the page again only when the diagram or the app's colors
    /// (its accent) changed.
    func show(_ svg: String) {
        let page = MermaidDiagrams.page(for: svg)
        guard page != self.page else { return }
        self.page = page
        webView.loadHTMLString(page, baseURL: nil)
    }
}

/// The diagrams of a text on screen, a view for each, kept from one layout
/// to the next.
@MainActor
final class DiagramViews {
    #if os(macOS)
    typealias Page = NSView
    #else
    typealias Page = UIView
    #endif
    private var views: [MermaidView] = []

    /// A view on `page` for each diagram of `storage`, in the middle of the
    /// text's column; `edit` is given the place of one clicked.
    func layout(_ storage: NSTextStorage, on page: Page, left: CGFloat, width: CGFloat, edit: @escaping (Int) -> Void) {
        var blocks: [(location: Int, source: String)] = []
        if storage.length > 0, MarkdownScan.of(storage).contains(.mermaid) {
            storage.enumerateAttribute(.markdownDiagram, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if let source = value as? String { blocks.append((range.location, source)) }
            }
        }
        while views.count > blocks.count { views.removeLast().removeFromSuperview() }
        for (index, block) in blocks.enumerated() {
            if index >= views.count {
                let view = MermaidView()
                view.edit = edit
                page.addSubview(view)
                views.append(view)
            }
            let view = views[index]
            view.location = block.location
            guard let diagram = MermaidDiagrams.shared.diagram(for: block.source) else {
                view.isHidden = true
                continue
            }
            view.show(diagram.svg)
            let size = MermaidDiagrams.size(of: diagram, in: width)
            view.frame = CGRect(x: left + (width - size.width) / 2, y: view.frame.minY, width: size.width, height: size.height)
        }
    }

    /// Each diagram under the first line of its block, whose `top` is nil
    /// while it is folded or not laid out.
    func place(_ storage: NSTextStorage, top: (Int) -> CGFloat?) {
        for view in views where view.frame.width > 0 {
            guard view.location < storage.length, let top = top(view.location) else {
                view.isHidden = true
                continue
            }
            if view.frame.minY != top + 6 { view.frame.origin.y = top + 6 }
            view.isHidden = false
        }
    }
}
