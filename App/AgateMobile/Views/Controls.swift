import SwiftUI
import UIKit
import VaultKit

// The app's small controls and surfaces, shared with the share sheet
// ("Agate" in Share), which has no model: nothing here reads it.

/// Under the option chosen in a segmented choice or the open tab: a
/// lighter capsule, with a faint shadow in light mode, as on the Mac.
struct ChosenCapsule: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        // Stands out by its shadow and a fine edge, as iOS's segmented
        // control, rather than by a gray a shade lighter, which vanished
        // on Boring Mode's white page and on a tinted one.
        Capsule()
            .fill(Theme.chosen)
            .overlay { Capsule().strokeBorder(Color.black.opacity(isDark ? 0 : 0.06), lineWidth: 0.5) }
            .shadow(color: .black.opacity(isDark ? 0.3 : 0.16), radius: 2, y: 1)
    }
}


/// A button that does not change as it is pressed: what it does shows at
/// once, as the properties opening under a note's title.
struct StillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

extension View {
    /// A flat gray surface with continuous corners: a card, a tile, a
    /// group of rows.
    func cardBackground(_ radius: CGFloat = Theme.cardRadius) -> some View {
        background(Theme.card, in: .rect(cornerRadius: radius, style: .continuous))
    }

    /// A card of content lifted off the page, as Home's: an opaque page
    /// under it casts a soft shadow, since the card's own gray is
    /// translucent and would cast almost none.
    func lifted(_ radius: CGFloat = Theme.cardRadius) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.page)
                .shadow(color: .black.opacity(0.1), radius: 7, y: 3)
        }
    }

    /// The accent outline of a card or a tile that is the one chosen, inside
    /// its edge.
    func choiceOutline(_ isChosen: Bool, cornerRadius: CGFloat = Theme.cardRadius) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.accent, lineWidth: 2)
                .opacity(isChosen ? 1 : 0)
        }
    }

    /// A form or a list on the page's own color, as Settings; its rows
    /// take the gray of cards through `listRowBackground(Theme.card)`.
    func pageBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.page)
    }
}

/// The ✕ that closes a sheet of settings: Settings, an icon, an
/// import's report. A sheet that makes something has Cancel and its
/// action instead.
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
        }
        .accessibilityLabel("Close")
    }
}

/// Icons and titles in the text's color, for the rows of a sheet, as in the
/// menus: the accent is kept for what is chosen or on.
struct RowLabelStyle: LabelStyle {
    /// Red on a line that takes something away, as its words.
    var iconColor = Color.primary

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(iconColor)
        }
    }
}

extension LabelStyle where Self == RowLabelStyle {
    static var row: RowLabelStyle { RowLabelStyle() }
}

// MARK: Controls

/// A field to type in: gray, without a border, as on the Mac.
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

    var body: some View {
        field
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.buttonSize)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// A toggle as a row of a form: its label, then the app's checkbox.
struct BoxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                CheckBox(isOn: configuration.isOn)
            }
            .contentShape(.rect)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == BoxToggleStyle {
    static var box: BoxToggleStyle { BoxToggleStyle() }
}

/// The system's switch in the accent color: iOS draws it green otherwise.
/// Set once on the whole app, so the bars' buttons keep their own color.
struct AccentSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        AccentSwitch(configuration: configuration)
    }
}

private struct AccentSwitch: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Ink is white in dark mode, where the system's white knob would
        // not show: the knob is black there.
        if AccentChoice.current.isMonochrome, colorScheme == .dark {
            HStack(spacing: 8) {
                // Only the label is a labeled content, for its title and
                // subtitle: with the switch in it, a form puts the switch
                // under a label of two lines.
                LabeledContent {
                    EmptyView()
                } label: {
                    configuration.label
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                WhiteSwitch(isOn: configuration.$isOn)
                    // As the system's, it doesn't make its row taller.
                    .padding(.vertical, -4)
            }
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        } else {
            Toggle(configuration)
                .toggleStyle(.switch)
                .tint(Theme.switchTint)
        }
    }
}

/// The system's switch, white with a black knob once on: SwiftUI doesn't
/// color the knob.
private struct WhiteSwitch: UIViewRepresentable {
    @Binding var isOn: Bool

    func makeUIView(context: Context) -> UISwitch {
        let view = UISwitch()
        view.onTintColor = .white
        view.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .valueChanged)
        return view
    }

    func updateUIView(_ view: UISwitch, context: Context) {
        context.coordinator.isOn = $isOn
        view.isEnabled = context.environment.isEnabled
        if view.isOn != isOn { view.setOn(isOn, animated: !context.transaction.disablesAnimations) }
        guard isOn, context.coordinator.isShown else {
            view.thumbTintColor = isOn ? .black : nil
            context.coordinator.isShown = true
            return
        }
        // The knob takes its color on the way: black at once, it shows on
        // the gray it is leaving.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            view.thumbTintColor = view.isOn ? .black : nil
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISwitch, context: Context) -> CGSize? {
        uiView.intrinsicContentSize
    }

    func makeCoordinator() -> Coordinator { Coordinator(isOn: $isOn) }

    @MainActor
    final class Coordinator: NSObject {
        var isOn: Binding<Bool>
        /// Its first state is drawn at once, without the way there.
        var isShown = false

        init(isOn: Binding<Bool>) { self.isOn = isOn }

        @objc func changed(_ sender: UISwitch) { isOn.wrappedValue = sender.isOn }
    }
}

extension ToggleStyle where Self == AccentSwitchStyle {
    static var accentSwitch: AccentSwitchStyle { AccentSwitchStyle() }
}

/// One of a few options, as the view tabs show it: a gray capsule, the
/// option chosen on a lighter one that slides to the next.
struct CapsulePicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    @Namespace private var namespace

    init(_ options: [Value], selection: Binding<Value>, title: @escaping (Value) -> String) {
        self.options = options
        _selection = selection
        self.title = title
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button {
                    withAnimation(Theme.motion) { selection = option }
                } label: {
                    Text(title(option))
                        .monospacedDigit()
                        .lineLimit(1)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOn ? Color.primary : Theme.secondaryText)
                        .padding(.horizontal, 10)
                        .frame(minHeight: Theme.pillHeight - 4)
                        .background {
                            if isOn {
                                ChosenCapsule()
                                    .matchedGeometryEffect(id: "chosen", in: namespace)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.fill, in: .capsule)
    }
}

