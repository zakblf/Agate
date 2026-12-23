import AppKit
import SwiftUI
import VaultKit

/// A text field that looks like plain text and saves on Return or when it
/// loses focus.
struct InlineTextField: View {
    let text: String
    var placeholder = ""
    var font = Theme.body
    var alignment = TextAlignment.leading
    /// Changes when the field should take the keyboard.
    var focusToken: Int?
    /// Takes the keyboard as soon as it shows.
    var focusesOnAppear = false
    /// Called once the field lets the keyboard go.
    var onEnd: (() -> Void)?
    let onCommit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        // A prompt, not a title: in a form the title would become a label
        // and push the text to the right. The prompt takes the same
        // tertiary grey as the "Empty" of the other fields: left to
        // itself, it drew as bright as a value.
        TextField(placeholder, text: $draft, prompt: Text(placeholder).foregroundStyle(Theme.tertiaryText))
            .labelsHidden()
            .multilineTextAlignment(alignment)
            .textFieldStyle(.plain)
            .font(font)
            .lineLimit(1)
            .focused($focused)
            .onAppear {
                draft = text
                if focusesOnAppear { Task { @MainActor in focused = true } }
            }
            .onChange(of: text) { _, newValue in if !focused { draft = newValue } }
            .onSubmit(commit)
            .onChange(of: focusToken) { _, token in if token != nil { focused = true } }
            .onChange(of: focused) { _, isFocused in
                if !isFocused {
                    commit()
                    onEnd?()
                }
            }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        if trimmed != text.trimmingCharacters(in: .whitespaces) { onCommit(trimmed) }
    }
}

/// Picks the value of a Select field, or several values of a Multi-select
/// one, among the field's options and the values its notes already use,
/// each as its colored chip. New options are added in Options › Fields
/// only. A Select takes one value: a click picks it, or clears it if it
/// was picked, and `onChange` closes the popover.
struct ValuePicker: View {
    @Environment(AppModel.self) private var model
    @State private var values: [String]
    let suggestions: [String]
    let allowsMany: Bool
    let onChange: ([String]) -> Void

    init(values: [String], suggestions: [String], allowsMany: Bool = true, onChange: @escaping ([String]) -> Void) {
        _values = State(initialValue: values)
        self.suggestions = suggestions
        self.allowsMany = allowsMany
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let all = (values + suggestions).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            if all.isEmpty {
                Text("No options yet. Add them in Options › Fields.")
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(all, id: \.self) { value in
                        Button {
                            if values.contains(value) {
                                values.removeAll { $0 == value }
                            } else if allowsMany {
                                values.append(value)
                            } else {
                                values = [value]
                            }
                            onChange(values)
                        } label: {
                            // The check on the left, as in a menu.
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                    .font(Theme.glyph)
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 12)
                                    .opacity(values.contains(value) ? 1 : 0)
                                TagChip(tag: value, color: model.tagColor(value))
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .contentShape(.rect)
                            .hoverHighlight()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        // A popover gives its first button the keyboard: no ring around it,
        // as in a menu.
        .focusEffectDisabled()
        .padding(12)
        .frame(width: 240)
    }
}

/// A calendar to pick a day; `done` gets the day, or nil to clear it.
struct DateEditor: View {
    @State private var date: Date
    private let hadValue: Bool
    let done: (Date?) -> Void

    init(date: Date?, done: @escaping (Date?) -> Void) {
        _date = State(initialValue: date ?? Date())
        hadValue = date != nil
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .accentTint()
            HStack(spacing: 8) {
                if hadValue {
                    Button("Clear") { done(nil) }
                }
                Spacer()
                Button("Done") { done(date) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .accentTint()
            }
        }
        .padding(12)
    }
}
