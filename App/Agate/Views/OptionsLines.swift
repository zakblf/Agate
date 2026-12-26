import AppKit
import SwiftUI
import VaultKit

// The lines of the pages of Options, as the iPhone's: a system form, its
// groups of lines and macOS's own switches and segments. A line's few
// choices are side by side on it, more of them on a page of their own.

extension EnvironmentValues {
    /// The height a page of Options has at most, the room under its button.
    @Entry var optionsRoom: CGFloat = 600
}

/// A page of Options, as tall as its lines, scrolling once they are too
/// many for the room. A choice side by side stays over them (`top`).
struct OptionsForm<Top: View, Content: View>: View {
    @Environment(\.optionsRoom) private var room
    private let top: Top?
    private let content: Content

    init(@ViewBuilder top: () -> Top, @ViewBuilder content: () -> Content) {
        self.top = top()
        self.content = content()
    }

    /// The system keeps 20 points around a form's groups, a lot in a
    /// bubble: this much of them goes, to leave `OptionsPanel.margin`.
    private static var trimmed: CGFloat { 20 - OptionsPanel.margin }

    var body: some View {
        FittedHeight(limit: room) {
            VStack(spacing: 0) {
                if let top {
                    top.padding([.top, .horizontal], OptionsPanel.margin)
                }
                Form { content }
                    .formStyle(.grouped)
                    .labelStyle(OptionsLabelStyle())
                    .toggleStyle(OptionsSwitchStyle())
                    // A small button at the end of a line is gray.
                    .tint(Theme.secondaryText)
                    // The bubble's own surface shows behind the groups.
                    .scrollContentBackground(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .contentMargins(.trailing, Self.trimmed, for: .scrollIndicators)
                    .padding(-Self.trimmed)
                    .clipped()
                    // Lines come and go at once, the bubble alone moving to
                    // its new height.
                    .transaction { $0.animation = nil }
            }
        }
        .frame(width: OptionsPanel.width)
    }
}

extension OptionsForm where Top == Never {
    init(@ViewBuilder content: () -> Content) {
        top = nil
        self.content = content()
    }
}

/// The system's switch, in the accent's color.
private struct OptionsSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .controlSize(.small)
            .switchTint()
    }
}

/// As tall as its one view would like, up to a limit.
private struct FittedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A gray symbol, then the line's title, all titles starting at one place.
private struct OptionsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 18)
            configuration.title
                .lineLimit(1)
        }
    }
}

/// A group of lines, with a title over it or a word under it if need be.
struct OptionsSection<Content: View>: View {
    var title: String?
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        // An empty title would still take its room.
        if let title {
            Section { content } header: { Text(title) } footer: { footer }
        } else {
            Section { content } footer: { footer }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let hint {
            Text(hint)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The layouts, over a view's lines and Recent's, as wide as the page.
struct LayoutPicker: View {
    @Binding var selection: ViewType

    var body: some View {
        SegmentPicker(options: ViewType.layouts, selection: $selection, isWide: true, symbol: { $0.symbol }) { $0.defaultName }
    }
}

/// How much room a List's lines take.
struct RowSizeLine: View {
    @Binding var selection: RowSize

    var body: some View {
        SegmentLine(
            title: String(localized: "Row Size"), symbol: "rectangle.grid.1x2", values: RowSize.allCases,
            selection: $selection
        ) { $0 == .large ? String(localized: "Large") : String(localized: "Compact") }
    }
}

/// A line that opens a page, what it is now on the right.
struct PageLine<Icon: View>: View {
    @Environment(WindowModel.self) private var window
    let title: String
    var value: String?
    let page: OptionsPage
    /// What a click does first, such as showing the view the page is about.
    var willOpen: (() -> Void)?
    @ViewBuilder let icon: Icon

    var body: some View {
        Button {
            willOpen?()
            window.optionsPath.append(page)
        } label: {
            LabeledContent {
                HStack(spacing: 5) {
                    if let value {
                        Text(value)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Image(systemName: "chevron.right")
                        .font(Theme.glyph)
                        .foregroundStyle(Theme.tertiaryText)
                }
            } label: {
                Label { Text(title) } icon: { icon }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension PageLine where Icon == Image {
    init(_ title: String, symbol: String, value: String? = nil, page: OptionsPage) {
        self.init(title: title, value: value, page: page) { Image(systemName: symbol) }
    }
}

/// A line that does something at once; one that takes something away is
/// red.
struct ActionLine: View {
    let title: String
    let symbol: String
    var isDestructive = false
    let action: () -> Void

    init(_ title: String, symbol: String, isDestructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(Theme.secondaryText))
            }
            .foregroundStyle(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The system's segmented control: each option by its name, by its symbol,
/// or, as wide as the page, by both.
struct SegmentPicker<Value: Hashable>: NSViewRepresentable {
    let options: [Value]
    @Binding var selection: Value
    var isWide = false
    var symbol: ((Value) -> String)?
    let title: (Value) -> String

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.trackingMode = .selectOne
        // The segment chosen is lighter than the others, as on iPhone: a
        // value's is in the system's own accent, which Agate's is not.
        #if compiler(>=6.4)
        if #available(macOS 27, *) { control.role = .tabs }
        #endif
        control.borderShape = .capsule
        control.controlSize = isWide ? .large : .regular
        control.segmentDistribution = isWide ? .fillEqually : .fit
        control.target = context.coordinator
        control.action = #selector(Coordinator.changed)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.picker = self
        if control.segmentCount != options.count { control.segmentCount = options.count }
        for (index, option) in options.enumerated() {
            let name = title(option)
            // Set again, even to the same, the control would be laid out anew.
            if let symbol {
                if control.image(forSegment: index)?.accessibilityDescription != name {
                    control.setImage(NSImage(systemSymbolName: symbol(option), accessibilityDescription: name), forSegment: index)
                }
                if !isWide, control.toolTip(forSegment: index) != name { control.setToolTip(name, forSegment: index) }
            }
            let label = symbol == nil || isWide ? name : ""
            if control.label(forSegment: index) != label { control.setLabel(label, forSegment: index) }
        }
        let chosen = options.firstIndex(of: selection) ?? -1
        if control.selectedSegment != chosen { control.selectedSegment = chosen }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        let ideal = nsView.intrinsicContentSize
        return CGSize(width: isWide ? proposal.width ?? ideal.width : ideal.width, height: ideal.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject {
        var picker: SegmentPicker

        init(_ picker: SegmentPicker) { self.picker = picker }

        @objc func changed(_ control: NSSegmentedControl) {
            guard picker.options.indices.contains(control.selectedSegment) else { return }
            picker.selection = picker.options[control.selectedSegment]
        }
    }
}

/// A line whose few choices are all on it, side by side, by their names or,
/// when these are too long, by their symbols.
struct SegmentLine<Value: Hashable>: View {
    let title: String
    let symbol: String
    let values: [Value]
    @Binding var selection: Value
    var picture: ((Value) -> String)?
    let name: (Value) -> String

    var body: some View {
        LabeledContent {
            SegmentPicker(options: values, selection: $selection, symbol: picture, title: name)
                .accessibilityLabel(title)
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

/// A line whose choice is a number, one more or one less at a click.
struct StepLine: View {
    let title: String
    let symbol: String
    let range: ClosedRange<Int>
    @Binding var selection: Int

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Text("\(selection)")
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                Stepper(title, value: $selection, in: range)
                    .labelsHidden()
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

/// A line to name something new in place: its + and its title until it is
/// clicked, then the field.
struct NewLine: View {
    let title: String
    let placeholder: String
    let add: (String) -> Void
    @State private var isAdding = false
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isAdding {
            TypeLine(placeholder: placeholder, text: $name, submit: submit)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onExitCommand { isAdding = false }
                .onChange(of: isFocused) { _, isFocused in
                    if !isFocused { isAdding = false }
                }
        } else {
            ActionLine(title, symbol: "plus") {
                name = ""
                isAdding = true
            }
        }
    }

    private func submit() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isAdding = false
        if !name.isEmpty { add(name) }
    }
}

/// A + and a field, as a line.
struct TypeLine: View {
    let placeholder: String
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        Label {
            TextField(placeholder, text: $text, prompt: Text(placeholder))
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit(submit)
        } icon: {
            Image(systemName: "plus")
        }
    }
}

/// A page about something removed meanwhile, here or elsewhere: it goes
/// back at once.
struct PageGone: View {
    @Environment(WindowModel.self) private var window

    var body: some View {
        Color.clear
            .frame(width: OptionsPanel.width, height: 1)
            .onAppear { if window.optionsPath.count > 1 { window.optionsPath.removeLast() } }
    }
}

extension DynamicViewContent where Data.Element: Identifiable, Data.Element.ID == String {
    /// Dragging a line moves it; `save` takes the ids in their new order.
    @MainActor
    func movable(_ save: @escaping ([String]) -> Void) -> some DynamicViewContent {
        let ids = data.map(\.id)
        return onMove { from, to in
            var order = ids
            order.move(fromOffsets: from, toOffset: to)
            save(order)
        }
    }
}
