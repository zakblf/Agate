import AppKit
import VaultKit

// What the toolbar's tabs and views are made of: a bar follows the pointer
// over its segments, each an icon and a name.

/// What a segment shows: a tab, a view, a kind of notes or a collection.
struct BarItem: Equatable, Identifiable {
    let id: String
    let name: String
    let icon: IconChoice?
}

/// A bar of segments, the one under the pointer lit.
@MainActor
class SegmentBar: NSView {
    private(set) weak var hovered: BarSegment?
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }

    func segment(at point: NSPoint) -> BarSegment? {
        subviews.lazy.compactMap { $0 as? BarSegment }.first { $0.frame.contains(point) }
    }

    func segment(under event: NSEvent) -> BarSegment? {
        segment(at: convert(event.locationInWindow, from: nil))
    }

    func hover(_ segment: BarSegment?) {
        guard segment !== hovered else { return }
        hovered?.isHovered = false
        hovered = segment
        segment?.isHovered = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // `.inVisibleRect` follows the bar as it grows and narrows: the
        // area is made once.
        if let tracking, trackingAreas.contains(tracking) { return }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { hover(segment(under: event)) }
    override func mouseEntered(with event: NSEvent) { hover(segment(under: event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }
}

/// A tab or a view: its icon, if it has one, and its name in the middle;
/// under the pointer or pressed, on a faint capsule. The capsule under the one
/// open is its bar's (`ChosenCapsule`).
@MainActor
class BarSegment: NSView {
    var item: BarItem? {
        didSet {
            guard item != oldValue, let item else { return }
            title.stringValue = item.name
            icon.image = item.icon.flatMap(BarIcon.image)
            toolTip = item.name
            setAccessibilityLabel(item.name)
            measureTitle()
        }
    }
    var isActive = false { didSet { if isActive != oldValue { restyle() } } }
    var isHovered = false { didSet { if isHovered != oldValue { restyle() } } }
    var isPressed = false { didSet { if isPressed != oldValue { restyle() } } }
    /// Off, its icon stands alone.
    var showsTitle = true { didSet { if showsTitle != oldValue { needsLayout = true } } }
    /// Opens it, for VoiceOver: a click goes to the bar.
    var press: (() -> Void)?

    let capsule = CALayer()
    let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    /// The title's own width: a label cut short asks for no more than it
    /// was given.
    private var titleWidth: CGFloat = 0

    private static let iconSide = BarIcon.side
    private static let spacing: CGFloat = 6
    private static let padding: CGFloat = 11
    /// A segment of its icon alone.
    private static let iconWidth: CGFloat = 34
    /// A title is cut short past this width.
    private static let longestTitle: CGFloat = 140

    /// The icon and the name are as black open or not, as in the Finder: the
    /// capsule alone says which one is open.
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        // The name is cut at the edge as a view grows or narrows.
        layer?.masksToBounds = true
        capsule.cornerCurve = .continuous
        layer?.addSublayer(capsule)
        icon.imageScaling = .scaleProportionallyDown
        icon.contentTintColor = Palette.barText
        title.textColor = Palette.barText
        title.font = .systemFont(ofSize: NSFont.systemFontSize)
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.cell?.truncatesLastVisibleLine = true
        addSubview(icon)
        addSubview(title)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Clicks go to the bar.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }

    /// Before the title: the icon and the space after it.
    private var titleStart: CGFloat { icon.image == nil ? 0 : Self.iconSide + Self.spacing }

    /// Its width with all it shows.
    var idealWidth: CGFloat {
        guard showsTitle || icon.image == nil else { return Self.iconWidth }
        return Self.padding * 2 + titleStart + min(titleWidth, Self.longestTitle)
    }

    private func measureTitle() {
        guard let font = title.font else { return }
        titleWidth = ceil((title.stringValue as NSString).size(withAttributes: [.font: font]).width) + 4
        needsLayout = true
    }

    /// The icon and the title in the middle; the title cut short once the
    /// segment is narrow, then the icon alone: three letters at least, or the
    /// whole of a shorter title, never an ellipsis alone.
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsule.frame = bounds
        capsule.cornerRadius = bounds.height / 2
        CATransaction.commit()
        let side = Self.iconSide
        let room = bounds.width - Self.padding * 2
        let hasTitle = icon.image == nil || (showsTitle && room - titleStart >= min(titleWidth, 24))
        let width = hasTitle ? min(titleStart + titleWidth, room) : side
        let x = floor((bounds.width - width) / 2)
        icon.frame = NSRect(x: x, y: floor((bounds.height - side) / 2), width: side, height: side)
        let height = ceil(title.intrinsicContentSize.height)
        title.frame = NSRect(
            x: x + titleStart, y: floor((bounds.height - height) / 2), width: max(0, width - titleStart), height: height)
        title.alphaValue = hasTitle ? 1 : 0
    }

    func restyle() {
        setAccessibilityValue(isActive)
        updateCapsule()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateCapsule()
    }

    /// Drawn again when Boring Mode or the accent changes
    /// (`AccentChoice.redrawWindows`): the capsule takes the new white.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { updateCapsule() }

    func updateCapsule() {
        let fill: NSColor = isActive ? .clear : isPressed ? Palette.pressed : isHovered ? Palette.card : .clear
        capsule.backgroundColor = effectiveAppearance.resolved(fill).cgColor
    }
}

/// Under the open view and the tab in front, as in the Finder: a soft gray, no
/// shadow. Never glass over the bar's, which mirrors the name along its edge.
@MainActor
final class ChosenCapsule: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = newSize.height / 2
        CATransaction.commit()
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = effectiveAppearance.resolved(Palette.barChosen).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// An icon picked for a base, a view or a vault, at the size of the toolbar's
/// symbols.
@MainActor
enum BarIcon {
    static let side: CGFloat = 20

    static func image(_ choice: IconChoice) -> NSImage? {
        switch choice {
        case .symbol(let name): symbol(name) ?? symbol(IconChoice.baseDefault.text)
        case .emoji(let emoji): MenuIcon.emoji(emoji, size: 16)
        }
    }

    /// Drawn into an image of its own, no wider than a segment's icon: a
    /// button makes a symbol larger than the bar does.
    private static func symbol(_ name: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .regular)) else { return nil }
        let scale = min(1, side / max(symbol.size.width, symbol.size.height))
        let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        let image = NSImage(size: size, flipped: false) { rect in
            symbol.draw(in: rect)
            return true
        }
        image.isTemplate = true
        return image
    }
}
