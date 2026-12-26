import SwiftUI

// The controls the app draws itself, one of each, so every panel, sheet
// and page shows a field, a tile, a choice or a title the same way. See
// the rules in `Theme`.

// MARK: Field

/// A field to type in outside the content: gray, without a border, as the
/// view's name in its options. In the content, inline editing keeps no
/// background.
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
            .padding(.horizontal, 8)
            .frame(minHeight: height)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
    }

    private var height: CGFloat {
        switch controlSize {
        case .mini, .small: Theme.smallControlHeight
        case .large, .extraLarge: 30
        default: Theme.controlHeight
        }
    }
}

// MARK: Tile

/// A tile in a panel: flat gray, darker under the pointer, with an accent
/// outline when it is the one chosen.
struct TileStyle: ButtonStyle {
    var isChosen = false
    var fill = Theme.fill
    var cornerRadius = Theme.cardRadius

    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, style: self)
    }

    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        let style: TileStyle
        /// Reached with Tab: the same gray as under the pointer, in place
        /// of macOS's ring.
        @Environment(\.isFocused) private var isFocused
        @State private var isHovered = false

        var body: some View {
            let showsFocus = isFocused && KeyboardFocus.shared.isShown
            let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)
            configuration.label
                .background {
                    ZStack {
                        shape.fill(style.fill)
                        shape.fill(isHovered || showsFocus || configuration.isPressed ? Theme.hover : .clear)
                    }
                }
                .choiceOutline(style.isChosen, cornerRadius: style.cornerRadius)
                .contentShape(shape)
                .onHover { isHovered = $0 }
                .animation(Theme.quick, value: isHovered)
                .animation(Theme.quick, value: style.isChosen)
                .accessibilityAddTraits(style.isChosen ? .isSelected : [])
        }
    }
}

extension ButtonStyle where Self == TileStyle {
    static var tile: TileStyle { TileStyle() }

    static func tile(chosen: Bool, fill: Color = Theme.fill) -> TileStyle {
        TileStyle(isChosen: chosen, fill: fill)
    }
}

extension View {
    /// The accent outline of a card or a tile that is the one chosen, inside
    /// its edge.
    @MainActor
    func choiceOutline(_ isChosen: Bool, cornerRadius: CGFloat = Theme.cardRadius, lineWidth: CGFloat = 2) -> some View {
        overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.accent, lineWidth: lineWidth)
                .opacity(isChosen ? 1 : 0)
        }
    }
}

// MARK: Checkbox

/// A toggle shown as the app's checkbox alone; its label goes to
/// VoiceOver, which reads it as the system's checkbox.
struct BoxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            CheckBox(isOn: configuration.isOn)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.checkbox)
        }
    }
}

extension ToggleStyle where Self == BoxToggleStyle {
    static var box: BoxToggleStyle { BoxToggleStyle() }
}

// MARK: Segmented choice

/// One of a few options, as the view tabs show it: a gray capsule, the
/// option chosen on a lighter one that slides to the next. Small, its
/// options are set in small type.
struct CapsulePicker<Value: Hashable, OptionMenu: View>: View {
    let options: [Value]
    @Binding var selection: Value
    /// Each option's width; nil fits each to its title.
    var optionWidth: CGFloat?
    var help: ((Value) -> String)?
    /// Whether the options share all the room there is, each symbol then
    /// before its title.
    var isWide = false
    /// Each option's symbol, shown in place of its title.
    var symbol: ((Value) -> String)?
    /// Each option's menu, on a right click.
    let menu: (Value) -> OptionMenu
    let title: (Value) -> String
    @Environment(\.controlSize) private var controlSize
    @Namespace private var namespace

    init(
        _ options: [Value], selection: Binding<Value>, optionWidth: CGFloat? = nil, isWide: Bool = false,
        help: ((Value) -> String)? = nil, symbol: ((Value) -> String)? = nil,
        menu: @escaping (Value) -> OptionMenu, title: @escaping (Value) -> String
    ) {
        self.options = options
        _selection = selection
        self.optionWidth = optionWidth
        self.isWide = isWide
        self.help = help
        self.symbol = symbol
        self.menu = menu
        self.title = title
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button {
                    withAnimation(Theme.motion) { selection = option }
                } label: {
                    HStack(spacing: 5) {
                        if let symbol {
                            Image(systemName: symbol(option))
                        }
                        if symbol == nil || isWide {
                            Text(title(option))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .font(isSmall ? Font.caption.weight(.semibold) : Theme.bodyMedium)
                    .foregroundStyle(isOn ? .primary : .secondary)
                    .padding(.horizontal, isSmall ? 7 : 10)
                    .frame(width: optionWidth, height: isSmall ? 18 : 24)
                    .frame(maxWidth: isWide ? .infinity : nil)
                    .background {
                        if isOn {
                            ChosenPill()
                                .matchedGeometryEffect(id: "chosen", in: namespace)
                        }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .contextMenu { menu(option) }
                .help(help?(option) ?? "")
                .accessibilityLabel(help?(option) ?? title(option))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.fill, in: .capsule)
    }

    private var isSmall: Bool { controlSize == .small || controlSize == .mini }
}

extension CapsulePicker where OptionMenu == EmptyView {
    init(
        _ options: [Value], selection: Binding<Value>, optionWidth: CGFloat? = nil, isWide: Bool = false,
        help: ((Value) -> String)? = nil, symbol: ((Value) -> String)? = nil,
        title: @escaping (Value) -> String
    ) {
        self.init(
            options, selection: selection, optionWidth: optionWidth, isWide: isWide, help: help, symbol: symbol,
            menu: { _ in EmptyView() }, title: title)
    }
}

/// Home's collections as a menu: the chosen one's name and a chevron on a
/// capsule of glass, as tall as the bar it stands for.
struct CapsuleMenu<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(Theme.bodySemibold)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: TabsToolbarView.tabHeight + TabsToolbarView.inset * 2)
            .glassEffect(.regular, in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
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

// MARK: Floating windows

/// A window of the app floating over the page, where ⌘K opens: its name
/// small and gray above, its glass, then the esc key, which closes it.
/// Nothing else frames it: no title in the glass, no line, no Cancel.
/// `RootView` lays it over the blurred page; a click beside it closes it
/// too.
struct FloatingWindow<Content: View>: View {
    @Environment(WindowModel.self) private var window
    let title: String
    /// What the esc key does, after it; nil leaves it out, for a window
    /// that closes only with its own button.
    var closing: String? = String(localized: "to cancel")
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(Theme.sectionTitle)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            content
            if let closing {
                EscKey(label: closing) { window.closeSheet() }
            }
        }
    }
}

extension View {
    /// The glass of a floating window that holds more than a name, as
    /// Import Notes or Turn On Encryption.
    func floatingPanel(padding: CGFloat = 14) -> some View {
        self
            .padding(padding)
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.panelRadius, style: .continuous))
    }
}

/// A floating window that asks for a name: one glass capsule with the
/// icon of what is named, if any, the name typed in place, and the round
/// arrow in the accent, gray while the name is empty. Return takes it,
/// Escape closes. A name to change arrives selected.
struct NameCapsule<Icon: View>: View {
    let title: String
    let placeholder: String
    /// The arrow's name, for VoiceOver and its tooltip: Create or Rename.
    let action: String
    @Binding var name: String
    let isValid: Bool
    @ViewBuilder let icon: Icon
    let submit: () -> Void
    @FocusState private var isFocused: Bool

    /// The capsule's size, as the welcome's name capsule.
    static var width: CGFloat { 440 }
    static var height: CGFloat { 52 }

    var body: some View {
        FloatingWindow(title: title) {
            HStack(spacing: 10) {
                icon
                TextField(placeholder, text: $name)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isFocused)
                    .onSubmit(submit)
                ArrowButton(title: action, isEnabled: isValid, action: submit)
            }
            .padding(.leading, 20)
            .padding(.trailing, 9)
            .frame(width: Self.width, height: Self.height)
            .glassEffect(.regular, in: .capsule)
        }
        .onAppear { isFocused = true }
    }
}

/// The esc key, drawn as a key, then what it does, in gray: under a
/// floating window and under the welcome's name. A click on it does what
/// the key does.
struct EscKey: View {
    let label: String
    /// Whether the button takes the key itself; the welcome's name, which
    /// hears it from its field, leaves it.
    var takesKey = true
    let action: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: action) {
                Text("esc")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.cellRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .keyboardShortcut(takesKey ? .cancelAction : nil)
            .accessibilityLabel(label.prefix(1).uppercased() + label.dropFirst())
            Text(label)
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
    }
}

/// The round button at the end of a name capsule: a white arrow on the
/// accent, drawn by the app so it keeps the accent whatever macOS's own;
/// gray while the name can't be used.
struct ArrowButton: View {
    /// What it does, for VoiceOver and its tooltip.
    let title: String
    let isEnabled: Bool
    let action: () -> Void
    @State private var isHovered = false

    /// The button's size, inside the capsule's height.
    static var size: CGFloat { 34 }

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.right")
                .font(Theme.bodySemibold)
                .foregroundStyle(isEnabled ? Theme.onAccent : .white)
                .frame(width: Self.size, height: Self.size)
                .background(isEnabled ? Theme.accent : Theme.tertiaryText, in: .circle)
                .opacity(isHovered && isEnabled ? 0.85 : 1)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(Theme.quick, value: isHovered)
        .animation(Theme.quick, value: isEnabled)
        .help(title)
        .accessibilityLabel(title)
    }
}
