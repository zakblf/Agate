import AppKit
import SwiftUI

@MainActor @Observable
final class FormatBarModel {
    var block: MarkdownFormat.Block = .text
    var active: Set<MarkdownFormat.Inline> = []
    @ObservationIgnored var setBlock: (MarkdownFormat.Block) -> Void = { _ in }
    @ObservationIgnored var toggle: (MarkdownFormat.Inline) -> Void = { _ in }
    @ObservationIgnored var link: (_ toNote: Bool) -> Void = { _ in }
}

/// The bar over selected text, as in Notion: what the lines are, bold,
/// italic, strikethrough, code, highlight and links.
@MainActor
final class FormatBar {
    static let size = NSSize(width: 340, height: 38)

    private let model = FormatBarModel()
    private var host: OverlayHostingView<FormatBarView>?
    private weak var textView: MarkdownTextView?

    init(textView: MarkdownTextView) {
        self.textView = textView
        model.setBlock = { [weak self] block in
            guard let textView = self?.textView else { return }
            MarkdownFormat.set(block, in: textView)
            self?.update()
        }
        model.toggle = { [weak self] style in
            guard let textView = self?.textView else { return }
            MarkdownFormat.toggle(style, in: textView)
            self?.update()
        }
        model.link = { [weak self] toNote in
            guard let textView = self?.textView else { return }
            MarkdownFormat.link(toNote: toNote, in: textView)
            self?.hide()
        }
    }

    func hide() {
        host?.removeFromSuperview()
        host = nil
    }

    /// Shows the bar over the selection, or hides it when nothing is,
    /// and places it again once the text is laid out.
    func update() {
        show()
        DispatchQueue.main.async { [weak self] in
            if self?.host != nil { self?.show() }
        }
    }

    private func show() {
        guard let textView, let scrollView = textView.enclosingScrollView, let window = textView.window else { return }
        func rect(at location: Int) -> NSRect? {
            textView.rect(for: NSRange(location: location, length: 1)).map { scrollView.convert(textView.lineRect($0), from: textView) }
        }
        let selection = textView.selectedRange()
        guard selection.length > 0, window.firstResponder === textView,
              !(textView.string as NSString).substring(with: selection).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return hide() }
        model.block = MarkdownFormat.block(at: selection.location, in: textView.string as NSString)
        model.active = Set(MarkdownFormat.Inline.allCases.filter { MarkdownFormat.isSet($0, in: textView) })
        let host = self.host ?? {
            let host = OverlayHostingView(rootView: FormatBarView(model: model))
            scrollView.addSubview(host)
            self.host = host
            return host
        }()
        // Over the selection's first line, or under its last when the top
        // of the editor is in the way.
        guard let first = rect(at: selection.location) else { return hide() }
        let bounds = scrollView.bounds
        let last = rect(at: NSMaxRange(selection) - 1) ?? first
        let x = min(max(first.minX - 12, bounds.minX + 8), bounds.maxX - Self.size.width - 8)
        host.frame = overlayFrame(Self.size, x: x, above: first, below: last, preferAbove: true, in: scrollView)
    }
}

struct FormatBarView: View {
    let model: FormatBarModel

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(MarkdownFormat.Block.allCases, id: \.self) { block in
                    Button {
                        model.setBlock(block)
                    } label: {
                        Label(block.title, systemImage: block.symbol)
                    }
                }
            } label: {
                Text(model.block.title)
                    .font(.callout.weight(.medium))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.visible)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: 26)
            .modifier(HoverBackground())
            .help("Turn Into")

            separator
            ForEach(MarkdownFormat.Inline.allCases, id: \.self) { style in
                button(style.symbol, help: style.title + shortcut(style), isOn: model.active.contains(style)) {
                    model.toggle(style)
                }
            }
            separator
            button("link", help: String(localized: "Link")) { model.link(false) }
            button("doc.text", help: String(localized: "Link to Note")) { model.link(true) }
        }
        .padding(.horizontal, 6)
        .frame(height: FormatBar.size.height)
        .fixedSize(horizontal: true, vertical: false)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var separator: some View {
        Rectangle().fill(Theme.border).frame(width: 1, height: 18).padding(.horizontal, 3)
    }

    private func shortcut(_ style: MarkdownFormat.Inline) -> String {
        switch style {
        case .bold: " (⌘B)"
        case .italic: " (⌘I)"
        case .strikethrough: " (⇧⌘X)"
        case .code: " (⌘E)"
        case .highlight: " (⇧⌘M)"
        }
    }

    private func button(_ symbol: String, help: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.bodyMedium)
                .frame(width: 28, height: 26)
                .foregroundStyle(isOn ? Theme.accent : Color.primary)
                .contentShape(.rect)
        }
        .buttonStyle(FormatButtonStyle(isOn: isOn))
        .help(help)
    }
}

/// A frame of `size` above `above` or below `below`, on the side asked for
/// unless there is no room there, in `view` whether it is flipped or not.
@MainActor
func overlayFrame(_ size: NSSize, x: CGFloat, above: NSRect, below: NSRect, preferAbove: Bool, in view: NSView) -> NSRect {
    let bounds = view.bounds
    let gap: CGFloat = 6
    // From the top, down.
    func top(_ rect: NSRect) -> CGFloat { view.isFlipped ? rect.minY - bounds.minY : bounds.maxY - rect.maxY }
    let aboveY = top(above) - gap - size.height
    let belowY = top(below) + below.height + gap
    let fitsAbove = aboveY >= 4, fitsBelow = belowY + size.height <= bounds.height - 4
    var y = preferAbove ? (fitsAbove || !fitsBelow ? aboveY : belowY) : (fitsBelow || !fitsAbove ? belowY : aboveY)
    y = min(max(4, y), max(4, bounds.height - size.height - 4))
    let originY = view.isFlipped ? bounds.minY + y : bounds.maxY - y - size.height
    return NSRect(x: x, y: originY, width: size.width, height: size.height)
}

/// A button of the bar: a soft fill under the pointer, the accent when on.
struct FormatButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(HoverBackground(isOn: isOn, isPressed: configuration.isPressed))
    }
}

struct HoverBackground: ViewModifier {
    var isOn = false
    var isPressed = false
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(fill, in: .capsule)
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if isOn { return Theme.accent.opacity(isPressed ? 0.24 : 0.14) }
        if isPressed { return Color.primary.opacity(0.14) }
        return isHovered ? Theme.hover : .clear
    }
}

/// Holds the bar or the "/" menu over the text, with the arrow pointer
/// rather than the text view's I-beam.
/// Marks the views over the text that keep the arrow pointer.
protocol EditorOverlay: NSView {}

final class OverlayHostingView<Content: View>: NSHostingView<Content>, EditorOverlay {
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        NSCursor.arrow.set()
    }
}
