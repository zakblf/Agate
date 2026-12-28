import SwiftUI
import VaultKit

// What the Options panels of the Mac and the iPhone share: the words of a
// choice, the filters being edited, and the lines both draw.

extension CoverFormat {
    /// The shape, as a symbol before its name.
    var symbol: String {
        switch self {
        case .landscape: "rectangle"
        case .square: "square"
        case .portrait: "rectangle.portrait"
        case .original: "photo"
        }
    }

    /// Its name, then its shape in figures.
    var fullTitle: String { self == .original ? title : "\(title) \(ratioLabel)" }
}

extension RowSize {
    /// How much room a List's lines take.
    var title: String {
        switch self {
        case .large: String(localized: "Large")
        case .compact: String(localized: "Compact")
        }
    }
}

extension FieldStyle {
    /// What the style looks like, under its name in the menu.
    var example: String {
        switch self {
        case .detailed: String(localized: "Each field's name above its value")
        case .inline: String(localized: "Each value after its field's icon")
        case .compact: String(localized: "The values one after another")
        }
    }
}

extension SortRule.Direction {
    var symbol: String { self == .asc ? "arrow.up" : "arrow.down" }

    var label: String {
        switch self {
        case .asc: String(localized: "Ascending")
        case .desc: String(localized: "Descending")
        }
    }
}

// MARK: Filters

/// The open view's filters as the Filter pages edit them, with those
/// still waiting for a value, which the view does not keep.
struct FilterDraft: Equatable {
    let baseID: String
    let viewID: String
    let rules: [FilterRule]
}

extension Array {
    /// nil for an empty array, as optional lists are saved in `base.json`.
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

extension FilterRule {
    /// Whether it filters anything: it has its value, or needs none.
    var isComplete: Bool {
        !op.needsValue || !(value ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// What a checkbox's value is called.
    static func checkboxTitle(_ value: String) -> String {
        value == "false" ? String(localized: "Unchecked") : String(localized: "Checked")
    }
}

/// A line whose choice is a number, between an arrow for one less and an
/// arrow for one more. The system's stepper has its arrows one over the
/// other only.
struct StepLine: View {
    let title: String
    let symbol: String
    let range: ClosedRange<Int>
    @Binding var selection: Int

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                arrow("chevron.left", String(localized: "Fewer"), to: selection - 1)
                Text("\(selection)")
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                    // As wide with two digits, so the arrows stay in place.
                    .frame(width: 24)
                arrow("chevron.right", String(localized: "More"), to: selection + 1)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .buttonRepeatBehavior(.enabled)
            .accessibilityElement()
            .accessibilityLabel(title)
            .accessibilityValue("\(selection)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: set(selection + 1)
                case .decrement: set(selection - 1)
                @unknown default: break
                }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    private func arrow(_ symbol: String, _ name: String, to value: Int) -> some View {
        Button(name, systemImage: symbol) { set(value) }
            .labelStyle(.iconOnly)
            .disabled(!range.contains(value))
            .help(name)
    }

    private func set(_ value: Int) {
        if range.contains(value) { selection = value }
    }
}

// MARK: Lines

/// A line to name something new in place: its + and its title until it is
/// picked, then the field.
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
                #if os(macOS)
                .onExitCommand { isAdding = false }
                #endif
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
                .submitLabel(.done)
                .onSubmit(submit)
        } icon: {
            Image(systemName: "plus")
        }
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

/// A property's value in a template, on the right of its line: a menu for
/// a choice, a switch for a box, a menu of stars, or text typed in place.
struct TemplateValue: View {
    let field: FieldDefinition
    @Binding var value: PropertyValue?

    private static let today = NoteTemplate.dateToken

    var body: some View {
        switch field.type {
        case .select:
            let current = value?.textValue ?? ""
            let options = field.options ?? []
            menu(current.isEmpty ? nil : current) {
                Picker(field.name, selection: Binding { current } set: { value = $0.isEmpty ? nil : .text($0) }) {
                    Text("Empty").tag("")
                    ForEach(current.isEmpty || options.contains(current) ? options : options + [current], id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        case .multiSelect:
            let chosen = value?.listValue ?? []
            let options = field.options ?? []
            menu(chosen.isEmpty ? nil : chosen.joined(separator: ", ")) {
                ForEach(options + chosen.filter { !options.contains($0) }, id: \.self) { option in
                    Toggle(option, isOn: Binding(
                        get: { chosen.contains(option) },
                        set: { isOn in
                            let values = isOn ? chosen + [option] : chosen.filter { $0 != option }
                            value = values.isEmpty ? nil : .list(values)
                        }))
                        // Not a switch: the page's own style is for its lines.
                        .toggleStyle(.automatic)
                }
                if options.isEmpty, chosen.isEmpty {
                    Text("No options yet. Add them in Options › Fields.")
                }
            }
        case .checkbox:
            Toggle(field.name, isOn: Binding(get: { value?.boolValue == true }, set: { value = $0 ? .bool(true) : nil }))
                #if os(macOS)
                .toggleStyle(.switch)
                .switchTint()
                .controlSize(.mini)
                #endif
                .labelsHidden()
        case .date:
            let current = value?.textValue ?? ""
            menu(current.isEmpty ? nil : current == Self.today ? String(localized: "Day of Creation") : current) {
                Button("Empty") { value = nil }
                Button("Day of Creation") { value = .text(Self.today) }
            }
        case .rating:
            let current = value?.stars ?? 0
            let most = field.starCount
            menu(current == 0 ? nil : String(repeating: "★", count: current) + String(repeating: "☆", count: max(0, most - current))) {
                Button("Empty") { value = nil }
                ForEach(1...most, id: \.self) { stars in
                    Button(String(repeating: "★", count: stars)) { value = .number(Double(stars)) }
                }
            }
        case .number:
            #if os(macOS)
            typed(Self.number)
            #else
            // Read once typed whole: "1." or "-" is not a number yet.
            CommitTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), keyboard: .numbersAndPunctuation, font: .body) {
                value = Self.number($0)
            }
            .multilineTextAlignment(.trailing)
            .foregroundStyle(Theme.secondaryText)
            #endif
        default:
            typed { $0.isEmpty ? nil : .text($0) }
        }
    }

    private static func number(_ text: String) -> PropertyValue? {
        Double(text.replacingOccurrences(of: ",", with: ".")).map(PropertyValue.number)
    }

    private func typed(_ read: @escaping (String) -> PropertyValue?) -> some View {
        #if os(macOS)
        InlineTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), alignment: .trailing) { value = read($0) }
            .foregroundStyle(Theme.secondaryText)
        #else
        TextField("Empty", text: Binding { value?.textValue ?? "" } set: { value = read($0) })
            .multilineTextAlignment(.trailing)
            .foregroundStyle(Theme.secondaryText)
        #endif
    }

    /// The value, or "Empty", with the small arrows of a menu after it.
    private func menu<Items: View>(_ shown: String?, @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
        } label: {
            HStack(spacing: 5) {
                Text(shown ?? String(localized: "Empty"))
                    .foregroundStyle(shown == nil ? Theme.tertiaryText : Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.up.chevron.down")
                    #if os(macOS)
                    .font(.system(size: 8, weight: .semibold))
                    #else
                    .font(.footnote.weight(.semibold))
                    #endif
                    .foregroundStyle(Theme.tertiaryText)
            }
            .contentShape(.rect)
        }
        .menuIndicator(.hidden)
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        #else
        .buttonStyle(.borderless)
        #endif
    }
}
