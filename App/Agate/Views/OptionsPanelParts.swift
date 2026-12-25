import AppKit
import SwiftUI
import VaultKit

// MARK: Parts of a page

extension View {
    /// The margins and width of a page of lines.
    func panelPage() -> some View {
        padding(8)
            .frame(width: Theme.panelWidth, alignment: .topLeading)
    }

    /// A field to type in, on a quiet fill.
    func panelBox() -> some View {
        padding(.horizontal, 8)
            .frame(height: 26)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

/// A page's top: back to the page before, and the page's name.
struct PanelHeader: View {
    let back: String
    let title: String
    let goBack: () -> Void

    var body: some View {
        ZStack {
            Text(title)
                .font(Theme.bodySemibold)
                .lineLimit(1)
                .padding(.horizontal, 40)
            HStack {
                // A round gray button, as the system's back button in a
                // popover: the accent is kept for what acts or chooses.
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 26, height: 26)
                        .background(Theme.fill, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back to \(back)")
                .accessibilityLabel("Back to \(back)")
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 6)
        // As wide as the page under it, whatever the length of the title.
        .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
    }
}

/// A small title over a group of lines.
struct PanelSection: View {
    let title: String

    var body: some View {
        SectionTitle(title)
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }
}

/// A group of lines laid straight on the panel's glass, as in a system
/// menu: a hairline above it sets it apart from the group before. No
/// gray card: on glass it read as a box inside a box.
struct PanelGroup<Content: View>: View {
    /// The panel's first group, with nothing above it to set apart from.
    var isFirst = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isFirst {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 0.5)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PanelDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }
}

/// A line of explanation under a page's lines.
struct PanelHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
    }
}

/// A label over what it names.
struct PanelField<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            content
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}

/// Lines that scroll once there are too many for the panel.
struct PanelScroll<Content: View>: View {
    let isLong: Bool
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if isLong {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
            }
            .scrollEdgeEffectHidden(true, for: .all)
            .frame(height: height)
        } else {
            VStack(alignment: .leading, spacing: 0) { content }
        }
    }
}

extension View {
    func panelReorderPosition(_ id: String, drag: PanelReorder) -> some View {
        let isDragged = drag.id == id
        // The gap is drawn behind the row, where the row is laid out, which
        // the offset does not move: it stays in place while the row
        // follows the pointer over it.
        return offset(y: isDragged ? drag.offset : 0)
            .background {
                if isDragged {
                    Theme.rowShape
                        .fill(Theme.accentFill)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .zIndex(isDragged ? 1 : 0)
    }
}

/// A symbol, then what follows it, on one line.
struct PanelLine<Content: View>: View {
    let symbol: String?
    var isDestructive = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(Theme.secondaryText))
                    .frame(width: 18)
            }
            content
        }
        .frame(maxWidth: .infinity, minHeight: Theme.panelLineHeight, alignment: .leading)
    }
}

/// A line that does something or opens a page: its title, what it is set
/// to, and a chevron when it opens a page. A destructive one is red, with
/// the trash as its symbol (DESIGN.md, "Destructive actions").
struct PanelRow: View {
    let title: String
    var symbol: String?
    var value: String?
    var opensPage = false
    var isDestructive = false
    var isEnabled = true
    var accessory: AnyView?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PanelLine(symbol: symbol ?? (isDestructive ? "trash" : nil), isDestructive: isDestructive) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let accessory { accessory }
                if opensPage {
                    Image(systemName: "chevron.right")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
            .foregroundStyle(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
        }
        .buttonStyle(PanelButtonStyle())
        .menuItem(opensPage: opensPage, action)
        .disabled(!isEnabled)
    }
}

/// A line with a switch.
struct PanelToggle: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        PanelLine(symbol: symbol) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            InspectorSwitch(isOn: isOn)
        }
        .padding(.horizontal, 8)
        .contentShape(.rect)
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A choice among others, checked on the left when it is the one made,
/// as in a menu, with its shortcut on the right if it has one.
struct CheckRow: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    var shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(Theme.glyph)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 12)
                    .opacity(isOn ? 1 : 0)
                PanelLine(symbol: symbol) {
                    Text(title)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let shortcut {
                        Text(shortcut)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(PanelButtonStyle())
        .menuItem(action)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A line's fill under the pointer and while pressed.
struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelButton(configuration: configuration)
    }
}

struct PanelButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    /// Reached with Tab: the same gray as under the pointer, in place of
    /// macOS's ring.
    @Environment(\.isFocused) private var isFocused
    /// Lit by the pointer or the keys, on a line said to be one.
    @Environment(\.menuItemLit) private var lit
    @State private var isHovered = false

    var body: some View {
        let showsFocus = isFocused && KeyboardFocus.shared.isShown
        configuration.label
            .padding(.horizontal, 8)
            .contentShape(.rect)
            .background(
                isEnabled && ((lit ?? isHovered) || showsFocus || configuration.isPressed) ? Theme.hover : .clear,
                in: Theme.rowShape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { if lit == nil { isHovered = $0 } }
    }
}

/// Agate's slider, as Text Size's in Settings: small, in the accent, with
/// no ticks under its track; a value picked snaps to the nearest `step`.
struct AgateSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double?
    var width: CGFloat = 130
    let set: (Double) -> Void

    var body: some View {
        // Without a step, macOS draws no tick under the track: the value
        // snaps here instead.
        Slider(value: Binding(get: { value }, set: { picked in
            let snapped = step.map { step in
                min(range.upperBound, range.lowerBound + ((picked - range.lowerBound) / step).rounded() * step)
            } ?? picked
            if snapped != value { set(snapped) }
        }), in: range)
        .labelsHidden()
        .controlSize(.small)
        // Without it, macOS fills the track with its nearest system
        // color, a brighter orange than Apricot.
        .accentTint()
        .frame(width: width)
    }
}

// MARK: Reordering

/// Reordering for the Options rows, the views' and the fields', as the
/// sidebar moves a base: the dragged row is lifted and follows the
/// pointer, the others slide aside on `Theme.motion`, and
/// the gap left where it will land takes the light accent
/// (`Theme.accentFill`), as every place a drag will land does.
struct PanelReorder {
    private(set) var id: String?
    private(set) var order: [String] = []
    private(set) var offset: CGFloat = 0
    private var startIndex: Int?
    private var index: Int?

    var didMove: Bool { startIndex != index }

    mutating func begin(_ id: String, in order: [String]) {
        guard let index = order.firstIndex(of: id) else { return }
        self.id = id
        self.order = order
        self.startIndex = index
        self.index = index
    }

    mutating func update(translation: CGFloat, step: CGFloat) {
        guard let index, let startIndex else { return }
        let target = min(max(startIndex + Int((translation / step).rounded()), 0), order.count - 1)
        if target != index {
            withAnimation(Theme.motion) {
                order.insert(order.remove(at: index), at: target)
                self.index = target
            }
        }
        offset = translation - CGFloat(target - startIndex) * step
    }
}
