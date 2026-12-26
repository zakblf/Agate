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

/// The system's segmented control, each option's symbol before its name:
/// a segment shows only one of the two, so they are drawn as one picture.
struct SegmentPicker<Value: Hashable>: UIViewRepresentable {
    let options: [Value]
    @Binding var selection: Value
    let symbol: (Value) -> String
    let title: (Value) -> String

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .valueChanged)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.picker = self
        let size = UIContentSizeCategory(context.environment.dynamicTypeSize)
        if context.coordinator.drawn != size {
            context.coordinator.drawn = size
            control.removeAllSegments()
            for (index, option) in options.enumerated() {
                control.insertSegment(with: picture(option, size: size), at: index, animated: false)
            }
        }
        let index = options.firstIndex(of: selection) ?? UISegmentedControl.noSegment
        if control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: Theme.buttonSize)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private func picture(_ option: Value, size: UIContentSizeCategory) -> UIImage {
        let traits = UITraitCollection(preferredContentSizeCategory: size)
        let points = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).pointSize
        let font = UIFont.systemFont(ofSize: points, weight: .medium)
        let text = NSAttributedString(string: title(option), attributes: [.font: font])
        let mark = UIImage(systemName: symbol(option), withConfiguration: UIImage.SymbolConfiguration(font: font))
        let markSize = mark?.size ?? .zero, textSize = text.size()
        let gap: CGFloat = 6
        let whole = CGSize(
            width: ceil(markSize.width + gap + textSize.width), height: ceil(max(markSize.height, textSize.height)))
        let picture = UIGraphicsImageRenderer(size: whole).image { _ in
            mark?.draw(at: CGPoint(x: 0, y: (whole.height - markSize.height) / 2))
            text.draw(at: CGPoint(x: markSize.width + gap, y: (whole.height - textSize.height) / 2))
        }.withRenderingMode(.alwaysTemplate)
        picture.accessibilityLabel = title(option)
        return picture
    }

    @MainActor
    final class Coordinator: NSObject {
        var picker: SegmentPicker
        /// The text size its pictures were drawn at.
        var drawn: UIContentSizeCategory?

        init(_ picker: SegmentPicker) { self.picker = picker }

        @objc func changed(_ control: UISegmentedControl) {
            guard picker.options.indices.contains(control.selectedSegmentIndex) else { return }
            picker.selection = picker.options[control.selectedSegmentIndex]
        }
    }
}

// MARK: Values

/// A Select or Multi-select value or a tag, as on the Mac: a soft fill of
/// its color, the text in a deeper shade of it.
struct TagChip: View {
    @Environment(\.colorScheme) private var scheme
    let tag: String
    let color: Color

    var body: some View {
        let dark = scheme == .dark
        Text(tag)
            .font(.caption.weight(.medium))
            .foregroundStyle(Self.ink(color, dark: dark))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(minHeight: 22)
            .background(color.opacity(dark ? 0.22 : 0.16), in: .capsule)
    }

    /// The color blended toward black in light mode, toward white in dark
    /// mode, so it reads on its own tint.
    static func ink(_ color: Color, dark: Bool) -> Color {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return color }
        let fraction: CGFloat = dark ? 0.45 : 0.42
        let target: CGFloat = dark ? 1 : 0
        func mix(_ value: CGFloat) -> CGFloat { value + (target - value) * fraction }
        return Color(red: mix(red), green: mix(green), blue: mix(blue))
    }
}

/// After a note's title, what sets it apart, as on the Mac: a small "PDF"
/// on a PDF, its extension on an image ("PNG", "JPG"), a padlock on a
/// locked note. Notes have none.
struct KindMark: View {
    let item: BaseItem

    var body: some View {
        if item.isLocked {
            Image(systemName: item.isClosed ? "lock.fill" : "lock.open")
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Locked")
        } else if let badge = item.fileBadge {
            Text(verbatim: badge)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Theme.fill, in: .capsule)
        }
    }
}

struct StarsView: View {
    let value: Int
    let max: Int
    /// At the default text size; the stars grow with the text.
    var size: CGFloat = 12
    var onSet: ((Int?) -> Void)?
    @ScaledMetric private var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: onSet == nil ? 2 : 6) {
            ForEach(1...Swift.max(1, max), id: \.self) { star in
                Image(systemName: "star.fill")
                    .font(.system(size: size * scale))
                    .foregroundStyle(star <= value ? Theme.star : Theme.emptyStar)
                    .contentShape(.rect)
                    .onTapGesture {
                        onSet?(star == value ? nil : star)
                    }
            }
        }
    }
}

/// A base's mark: the emoji or the Apple symbol chosen for it, a symbol in
/// gray as a vault's, or a database until one is chosen, as on the Mac.
struct BaseIcon: View {
    /// The icon's text in `base.json`.
    var icon: String?
    var size: CGFloat = 15

    var body: some View {
        switch IconChoice(icon) ?? .baseDefault {
        case .emoji(let emoji):
            Text(emoji)
                .font(.system(size: size))
                .fixedSize()
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * 0.95))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
        }
    }
}
