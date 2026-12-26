import SwiftUI
import VaultKit

// The lines of the pages of Options, as the iPhone's: a system form, its
// groups of lines and macOS's own switches and menus.

extension EnvironmentValues {
    /// The height a page of Options has at most, the room under its button.
    @Entry var optionsRoom: CGFloat = 600
}

/// A page of Options, as tall as its lines, scrolling once they are too
/// many for the room.
struct OptionsForm<Content: View>: View {
    @Environment(\.optionsRoom) private var room
    @ViewBuilder let content: Content

    static var width: CGFloat { 320 }

    var body: some View {
        FittedHeight(limit: room) {
            Form { content }
                .formStyle(.grouped)
                .labelStyle(OptionsLabelStyle())
                .toggleStyle(.switch)
                .switchTint()
                .controlSize(.small)
                // The bubble's own glass shows behind the groups.
                .scrollContentBackground(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .contentMargins(.top, 0, for: .scrollContent)
        }
        .frame(width: Self.width)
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

/// A choice of a few side by side, as wide as the page, all in sight.
struct SegmentLine<Value: Hashable>: View {
    let label: String
    let options: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        Picker(label, selection: $selection) {
            ForEach(options, id: \.self) { Text(name($0)) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.regular)
        .frame(maxWidth: .infinity)
    }
}

/// The layouts: a view's, and Recent's.
struct LayoutLine: View {
    @Binding var selection: ViewType

    var body: some View {
        SegmentLine(
            label: String(localized: "Layout"), options: ViewType.layouts, selection: $selection, name: { $0.defaultName })
    }
}

/// How much room a List's lines take.
struct RowSizeLine: View {
    @Binding var selection: RowSize

    var body: some View {
        PickLine(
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

/// A line whose choices are in a menu, the one made on the right.
struct PickLine<Value: Hashable>: View {
    let title: String
    let symbol: String
    let values: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        Picker(selection: $selection) {
            ForEach(values, id: \.self) { Text(name($0)) }
        } label: {
            Label(title, systemImage: symbol)
        }
        .pickerStyle(.menu)
    }
}

/// A line whose choice is one of the base's fields, or none.
struct FieldPickLine: View {
    let title: String
    let symbol: String
    /// Whether the line can be set to no field at all.
    var allowsNone = true
    let fields: [FieldDefinition]
    @Binding var selection: String?

    var body: some View {
        Picker(selection: $selection) {
            if allowsNone { Text("None").tag(String?.none) }
            ForEach(fields) { field in
                Label(field.name, systemImage: field.symbol).tag(String?.some(field.id))
            }
        } label: {
            Label(title, systemImage: symbol)
        }
        .pickerStyle(.menu)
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
            .frame(width: OptionsForm<EmptyView>.width, height: 1)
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
