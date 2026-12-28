import SwiftUI

extension String {
    /// Puts the text on the clipboard.
    func copyToClipboard() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(self, forType: .string)
        #else
        UIPasteboard.general.string = self
        #endif
    }
}

/// A card or a pill that gives a little under a press and comes back
/// to rest when let go, as in the Search app. Still with Reduce Motion.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Pressed(configuration: configuration)
    }

    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? Theme.pressScale : 1)
                .animation(configuration.isPressed ? Theme.quick : Theme.settle, value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

/// The app's checkbox, as `CellDrawing.box` draws it in the Mac's views:
/// checked, a box of the accent color with a white check; unchecked, a
/// gray outline.
struct CheckBox: View {
    let isOn: Bool
    var size = Theme.boxSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4 * size / 14, style: .continuous)
        let unit = size / 15
        ZStack {
            if isOn {
                shape.inset(by: 0.75).fill(Theme.accent)
                Path { path in
                    path.move(to: CGPoint(x: 4 * unit, y: size / 2 + 0.5 * unit))
                    path.addLine(to: CGPoint(x: 6.5 * unit, y: size / 2 + 3 * unit))
                    path.addLine(to: CGPoint(x: size - 3.5 * unit, y: size / 2 - 3 * unit))
                }
                .stroke(Theme.onAccent, style: StrokeStyle(lineWidth: 1.8 * unit, lineCap: .round, lineJoin: .round))
            } else {
                shape.strokeBorder(Theme.tertiaryText, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
    }
}

/// The title above a group of rows, as the sidebar's sections.
struct SectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(Theme.sectionTitle)
            .foregroundStyle(Theme.tertiaryText)
            .lineLimit(1)
    }
}

/// Under the option chosen in a segmented choice: a white capsule that
/// stands out by its shadow and a fine edge, as iOS's segmented control,
/// rather than by a gray a shade lighter, which vanished on Boring Mode's
/// white page and on a tinted one. In dark mode a lighter gray.
struct ChosenPill: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        Capsule()
            .fill(Theme.chosen)
            .overlay { Capsule().strokeBorder(Color.black.opacity(isDark ? 0 : 0.06), lineWidth: 0.5) }
            .shadow(color: .black.opacity(isDark ? 0.3 : 0.16), radius: 2, y: 1)
    }
}

/// A field to type in outside the content: gray, without a border. In the
/// content, inline editing keeps no background.
struct GrayFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        GrayField(field: configuration)
    }
}

extension TextFieldStyle where Self == GrayFieldStyle {
    static var gray: GrayFieldStyle { GrayFieldStyle() }
}

nonisolated private struct GrayField<Field: View>: View {
    let field: Field
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        field
            .textFieldStyle(.plain)
            .padding(.horizontal, padding)
            .frame(minHeight: height)
            .background(Theme.fill, in: .rect(cornerRadius: radius, style: .continuous))
    }

    #if os(macOS)
    private var padding: CGFloat { 8 }
    private var radius: CGFloat { Theme.controlRadius }
    private var height: CGFloat {
        switch controlSize {
        case .mini, .small: Theme.smallControlHeight
        case .large, .extraLarge: 30
        default: Theme.controlHeight
        }
    }
    #else
    private var padding: CGFloat { 12 }
    private var radius: CGFloat { Theme.cardRadius }
    private var height: CGFloat { Theme.buttonSize }
    #endif
}
