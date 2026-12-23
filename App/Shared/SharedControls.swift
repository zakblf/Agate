import SwiftUI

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
        let shape = RoundedRectangle(cornerRadius: 4 * size / 14)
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
