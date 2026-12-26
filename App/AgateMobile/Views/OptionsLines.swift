import SwiftUI
import VaultKit

// The lines of the pages of Options, as those of Settings: a system form,
// its groups in gray on the page's own color.

/// A page of Options.
struct OptionsForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { content }
            .pageBackground()
            .labelStyle(.row)
            // Closer than in Settings: more of it shows at half height.
            .listSectionSpacing(16)
            .contentMargins(.top, 8, for: .scrollContent)
    }
}

/// A group of lines, with a title over it or a word under it if need be.
struct OptionsSection<Content: View>: View {
    var title: String?
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        // An empty title would still take its room.
        Group {
            if let title {
                Section { content } header: { Text(title) } footer: { footer }
            } else {
                Section { content } footer: { footer }
            }
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder
    private var footer: some View {
        if let hint { Text(hint) }
    }
}

/// A choice of a few side by side, as wide as the page, all in sight.
struct SegmentSection<Value: Hashable>: View {
    var title: String?
    let options: [Value]
    @Binding var selection: Value
    let symbol: (Value) -> String
    let name: (Value) -> String

    var body: some View {
        Group {
            if let title {
                Section { picker } header: { Text(title) }
            } else {
                Section { picker }
            }
        }
        .listRowBackground(Color.clear)
    }

    private var picker: some View {
        SegmentPicker(options: options, selection: $selection, symbol: symbol, title: name)
            .dynamicTypeSize(...Theme.controlTypeLimit)
            .listRowInsets(EdgeInsets())
    }
}

/// The layouts: a view's, and Recent's.
struct LayoutSection: View {
    @Binding var selection: ViewType

    var body: some View {
        SegmentSection(
            options: ViewType.layouts, selection: $selection, symbol: { $0.symbol }, name: { $0.defaultName })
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

/// How many cards fill this iPhone's width.
struct CardColumnsLine: View {
    @Binding var selection: Int

    var body: some View {
        PickLine(
            title: String(localized: "Columns"), symbol: "square.grid.3x2", values: [1, 2, 3], selection: $selection
        ) { "\($0)" }
    }
}

/// A line that opens a page, what it is now on the right.
struct PageLine<Icon: View>: View {
    let title: String
    var value: String?
    let page: OptionsPage
    @ViewBuilder let icon: Icon

    var body: some View {
        NavigationLink(value: page) {
            LabeledContent {
                if let value {
                    Text(value)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } label: {
                Label { Text(title) } icon: { icon }
            }
        }
    }
}

extension PageLine where Icon == Image {
    init(_ title: String, symbol: String, value: String? = nil, page: OptionsPage) {
        self.init(title: title, value: value, page: page) { Image(systemName: symbol) }
    }
}

/// A line that does something at once.
struct ActionLine: View {
    let title: String
    let symbol: String
    let action: () -> Void

    init(_ title: String, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .foregroundStyle(Color.primary)
    }
}

/// A line that takes something away, in red.
struct DeleteLine: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) { Label(title, systemImage: "trash") }
            .foregroundStyle(Color.red)
            .labelStyle(RowLabelStyle(iconColor: .red))
    }
}

/// A choice among others, checked when it is the one made.
struct CheckLine: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            LabeledContent {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            } label: {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.primary)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A line whose choices are in a menu, the one made on the right.
struct MenuLine<Items: View>: View {
    let title: String
    let symbol: String
    var value: String?
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            LabeledContent {
                MenuValue(value: value)
            } label: {
                Label(title, systemImage: symbol)
            }
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }
}

/// What a menu has chosen, with the small arrows that say it is one.
struct MenuValue: View {
    var value: String?

    var body: some View {
        HStack(spacing: 5) {
            if let value {
                Text(value)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Image(systemName: "chevron.up.chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
                .accessibilityHidden(true)
        }
        // As the values the system's lines show.
        .foregroundStyle(Color.secondary)
    }
}

/// A line whose menu has these values, the one chosen checked.
struct PickLine<Value: Hashable>: View {
    let title: String
    let symbol: String
    let values: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        MenuLine(title: title, symbol: symbol, value: name(selection)) {
            Picker(title, selection: $selection) {
                ForEach(values, id: \.self) { Text(name($0)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }
}

/// A line to name something new in place: its + and its title until it is
/// tapped, then the field.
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
            TextField(placeholder, text: $text)
                .submitLabel(.done)
                .onSubmit(submit)
        } icon: {
            Image(systemName: "plus")
        }
    }
}

extension DynamicViewContent where Data.Element: Identifiable, Data.Element.ID == String {
    /// Holding a line moves it; `save` takes the ids in their new order.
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
