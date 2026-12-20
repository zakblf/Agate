import PhotosUI
import SwiftUI
import UIKit
import VaultKit

// A note's fields as rows, each with what edits its value: at the top of
// an open note, in a new one, and in the share sheet ("Agate" in Share),
// which has no model. What they need of the vault comes through
// `fieldSupport`.

extension EnvironmentValues {
    /// The base an Image value's file is kept in, for a picked photo; nil
    /// in an encrypted note, whose images would be saved in clear.
    @Entry var imageFieldBase: URL?
}

/// What the field editors need of the open vault: a tag's color, where
/// an Image value's file is, and copying a picked photo into a base.
/// The app gives its model's (`FieldSupport(model)`); the share sheet
/// gives the vault's tag colors, and no photos.
struct FieldSupport {
    var tagColor: @MainActor (String) -> Color
    var imageURL: @MainActor (String?, URL) -> URL?
    var importImage: @MainActor (Data, String, URL) async -> String?

    /// Colors from the tag's name, images shown from the web only.
    static let plain = FieldSupport(
        tagColor: { BaseColor.stable(for: $0).color },
        imageURL: { raw, _ in raw.flatMap { URL(string: $0) }.flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil } },
        importImage: { _, _, _ in nil })
}

extension EnvironmentValues {
    @Entry var fieldSupport: FieldSupport = .plain
}

/// Fields as rows in a gray box, each name beside its value, as at the
/// top of an open note and in a new one.
struct PropertyRows: View {
    let fields: [FieldDefinition]
    let value: (String) -> PropertyValue?
    let set: (String, PropertyValue?) -> Void
    /// A value shown as it is, never edited, as a note's dates; nil for
    /// one to edit.
    var fixed: (String) -> String? = { _ in nil }
    /// How tall the box grows before it scrolls; nil grows with its rows.
    var maxHeight: CGFloat? = 230
    /// Fields hidden from the note, shown at a tap under the others.
    var hidden: [FieldDefinition] = []
    /// The fields with no value wait folded under the rows, each a button
    /// that gives it its row back. The share sheet shows them all, to
    /// fill in.
    var foldsEmpty = false
    /// Flat lines on the page, as on the Mac, in place of a gray box with a
    /// hairline between its rows: at the top of an open note or file.
    var isFlat = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var nameWidth: CGFloat = 120
    @State private var showsHidden = false
    /// The empty fields given back their row, the last one taking the
    /// keyboard.
    @State private var added: [String] = []

    /// The fields with no value, folded under the rows: hidden or not,
    /// as an empty field has nothing to hide.
    private var emptyFields: [FieldDefinition] {
        guard foldsEmpty else { return [] }
        return (fields + hidden).filter { field in
            fixed(field.id) == nil && !added.contains(field.id) && PropertyValue.isBlank(value(field.id))
        }
    }

    /// The hidden fields with a value, shown at a tap under the others;
    /// one given back its row shows anyway.
    private var hiddenWithValue: [FieldDefinition] {
        let empty = Set(emptyFields.map(\.id))
        return hidden.filter { !empty.contains($0.id) }
    }

    /// Those the toggle under the rows shows.
    private var foldedHidden: [FieldDefinition] {
        hiddenWithValue.filter { !added.contains($0.id) }
    }

    var body: some View {
        let empty = emptyFields
        let rows = fields.filter { field in !empty.contains { $0.id == field.id } }
            + hiddenWithValue.filter { showsHidden || added.contains($0.id) }
        let hasFooter = !foldedHidden.isEmpty
        if !rows.isEmpty || !empty.isEmpty || hasFooter {
            // At the largest text sizes, each name sits above its value.
            let isStacked = typeSize.isAccessibilitySize
            let row = isStacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
            let stack = Group {
                VStack(spacing: 0) {
                    ForEach(rows) { field in
                        row {
                            Label(field.name, systemImage: field.type.symbol)
                                .labelStyle(FieldNameLabelStyle(isFlat: isFlat))
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                                .frame(width: isStacked ? nil : nameWidth, alignment: .leading)
                            Group {
                                if let text = fixed(field.id) {
                                    Text(text)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.secondaryText)
                                } else {
                                    FieldEditor(field: field, value: value(field.id), startsEditing: added.last == field.id) { newValue in
                                        set(field.id, newValue)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, inset)
                        .padding(.vertical, isStacked ? 8 : 0)
                        .frame(minHeight: rowHeight)
                        if !isFlat, field.id != rows.last?.id || !empty.isEmpty || hasFooter {
                            Rectangle().fill(Theme.border).frame(height: Theme.hairline)
                                .padding(.leading, 12)
                        }
                    }
                    if !empty.isEmpty {
                        emptyButtons(empty)
                        if !isFlat, hasFooter {
                            Rectangle().fill(Theme.border).frame(height: Theme.hairline)
                                .padding(.leading, 12)
                        }
                    }
                    if hasFooter {
                        footer
                    }
                }
                .padding(.vertical, isFlat ? 0 : 2)
                // A field just hidden loses the row it was given back:
                // empty, it folds with the others again.
                .onChange(of: Set(hidden.map(\.id))) { old, new in
                    added.removeAll { new.subtracting(old).contains($0) }
                }
            }
            if let maxHeight {
                ScrollView { stack }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: maxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(isFlat ? Color.clear : Theme.card, in: .rect(cornerRadius: Theme.blockRadius, style: .continuous))
            } else {
                // Grows with its rows at once: in a scroll view, they slid
                // as it took its new height.
                stack.background(isFlat ? Color.clear : Theme.card, in: .rect(cornerRadius: Theme.blockRadius, style: .continuous))
            }
        }
    }
}

extension PropertyRows {
    /// How far the rows stand in from the edge: none on the page, inside
    /// the box otherwise.
    private var inset: CGFloat { isFlat ? 0 : 12 }

    /// A row's height: closer together on the page, as on the Mac.
    private var rowHeight: CGFloat { isFlat ? 36 : 42 }

    /// The fields with no value, each a button with its name: a tap gives
    /// the field its row back, and a text field the keyboard.
    private func emptyButtons(_ fields: [FieldDefinition]) -> some View {
        FieldFlow(spacing: 6, lineSpacing: 0) {
            ForEach(fields) { field in
                Button {
                    withAnimation(Theme.motion) { added.append(field.id) }
                } label: {
                    Label(field.name, systemImage: "plus")
                        .labelStyle(EmptyFieldLabelStyle())
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .frame(minHeight: Theme.pillHeight)
                        .background(Theme.fill, in: .capsule)
                        // Taller to the finger than to the eye.
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Add \(field.name)"))
            }
        }
        .padding(.horizontal, inset)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Under the fields: those hidden, a tap away.
    private var footer: some View {
        HStack(spacing: 12) {
            if !foldedHidden.isEmpty {
                Button {
                    // At once, as the properties show and hide: the text
                    // under them slides up as they go.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { showsHidden.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(FieldVisibility.toggleTitle(hidden: foldedHidden.count, isShown: showsHidden))
                        Image(systemName: showsHidden ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.medium))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
            }
            Spacer(minLength: 0)
        }
        .buttonStyle(.plain)
        .font(.subheadline)
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, inset)
        .frame(minHeight: rowHeight)
    }
}

/// Edits one value according to its field type.
struct FieldEditor: View {
    @Environment(\.fieldSupport) private var support
    let field: FieldDefinition
    let value: PropertyValue?
    /// The row was just given back to an empty field: a text field takes
    /// the keyboard.
    var startsEditing = false
    let onChange: (PropertyValue?) -> Void

    var body: some View {
        switch field.type {
        case .checkbox:
            let checked = value?.boolValue == true
            Button {
                onChange(.bool(!checked))
            } label: {
                CheckBox(isOn: checked)
                    .frame(width: 44, height: 32, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(field.name)
            .accessibilityValue(Text(verbatim: checked ? String(localized: "Checked") : String(localized: "Unchecked")))
        case .rating:
            StarsView(value: Int(value?.numberValue ?? 0), max: field.max ?? 5, size: 17) { stars in
                onChange(stars.map { .number(Double($0)) })
            }
        case .date:
            dateEditor
        case .select:
            selectEditor
        case .multiSelect:
            multiSelectEditor
        case .number:
            CommitTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), keyboard: .decimalPad, startsFocused: startsEditing) { text in
                onChange(text.isEmpty ? nil : ViewEngine.typedValue(text, for: field))
            }
        case .url:
            HStack(spacing: 8) {
                CommitTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), keyboard: .URL, startsFocused: startsEditing) { text in
                    onChange(text.isEmpty ? nil : .text(text))
                }
                if let url = PropertyLink.url(for: value?.textValue ?? "") {
                    Link(destination: url) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.callout)
                    }
                }
            }
        case .image:
            ImageFieldEditor(value: value?.textValue, onChange: onChange)
        case .text, .link:
            if case .raw(let yaml) = value {
                // A nested structure Agate does not edit: shown, kept as is.
                Text(yaml)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(3)
            } else {
                CommitTextField(text: value?.textValue ?? "", placeholder: String(localized: "Empty"), keyboard: .default, startsFocused: startsEditing) { text in
                    onChange(text.isEmpty ? nil : .text(text))
                }
            }
        }
    }

    @ViewBuilder
    private var dateEditor: some View {
        if let date = value?.textValue.flatMap(DateParsing.parse) {
            HStack(spacing: 8) {
                DatePicker(field.name, selection: Binding(
                    get: { date },
                    set: { onChange(.text(DateParsing.dayString($0))) }), displayedComponents: .date)
                    .labelsHidden()
                Button {
                    onChange(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Date")
            }
        } else if let text = value?.textValue {
            CommitTextField(text: text, placeholder: String(localized: "Empty"), keyboard: .default) { newText in
                onChange(newText.isEmpty ? nil : .text(newText))
            }
        } else {
            Button("Add Date") {
                onChange(.text(DateParsing.dayString(Date())))
            }
            .font(.subheadline)
            .foregroundStyle(Theme.tertiaryText)
        }
    }

    private var options: [String] {
        var all = field.options ?? []
        for current in value?.listValue ?? [] where !all.contains(current) {
            all.append(current)
        }
        return all
    }

    @ViewBuilder
    private var selectEditor: some View {
        let current = value?.textValue
        Menu {
            Picker(field.name, selection: Binding(
                get: { current ?? "" },
                set: { onChange($0.isEmpty ? nil : .text($0)) })) {
                Text("None").tag("")
                ForEach(options, id: \.self) { option in
                    Text(option).tag(option)
                }
            }
        } label: {
            if let current, !current.isEmpty {
                TagChip(tag: current, color: support.tagColor(current))
            } else {
                Text("Empty")
                    .font(.subheadline)
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
    }

    @ViewBuilder
    private var multiSelectEditor: some View {
        let current = value?.listValue ?? []
        Menu {
            ForEach(options, id: \.self) { option in
                Toggle(option, isOn: Binding(
                    get: { current.contains(option) },
                    set: { isOn in
                        var updated = current.filter { $0 != option }
                        if isOn { updated.append(option) }
                        onChange(updated.isEmpty ? nil : .list(updated))
                    }))
            }
            if options.isEmpty {
                Text("No options yet")
            }
        } label: {
            if current.isEmpty {
                Text("Empty")
                    .font(.subheadline)
                    .foregroundStyle(Theme.tertiaryText)
            } else {
                HStack(spacing: 5) {
                    ForEach(current.prefix(3), id: \.self) { tag in
                        TagChip(tag: tag, color: support.tagColor(tag))
                    }
                    if current.count > 3 {
                        Text("+\(current.count - 3)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        }
    }
}

/// A one-line field that reports its text when editing ends, so a value
/// is not rewritten (and reformatted) at every keystroke.
struct CommitTextField: View {
    let text: String
    let placeholder: String
    let keyboard: UIKeyboardType
    /// Takes the keyboard as it shows.
    var startsFocused = false
    let onCommit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $draft)
            .font(.subheadline)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .default ? TextInputAutocapitalization.sentences : TextInputAutocapitalization.never)
            .autocorrectionDisabled(keyboard != .default)
            .focused($focused)
            .submitLabel(.done)
            .onAppear { draft = text }
            .onChange(of: text) { _, newValue in
                if !focused { draft = newValue }
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onSubmit(commit)
            .onDisappear {
                if focused { commit() }
            }
            .task {
                if startsFocused { focused = true }
            }
    }

    private func commit() {
        let clean = draft.trimmingCharacters(in: .whitespaces)
        if clean != text { onCommit(clean) }
    }
}

/// An Image value, as on the Mac: a thumbnail of what it shows, its path
/// or address to type, and a photo to pick, copied into the base's
/// `.assets/` folder.
private struct ImageFieldEditor: View {
    @Environment(\.fieldSupport) private var support
    @Environment(\.imageFieldBase) private var base
    let value: String?
    let onChange: (PropertyValue?) -> Void
    @State private var picked: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 8) {
            if let base, let url = support.imageURL(value, base) {
                CoverImage(url: url, maxPixel: 120)
                    .frame(width: 28, height: 28)
                    .clipShape(.rect(cornerRadius: 5, style: .continuous))
            }
            CommitTextField(text: value ?? "", placeholder: String(localized: "Empty"), keyboard: .URL) { text in
                onChange(text.isEmpty ? nil : .text(text))
            }
            if base != nil {
                PhotosPicker(selection: $picked, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .font(.callout)
                }
                .accessibilityLabel("Choose Image")
            }
        }
        .onChange(of: picked) { _, item in
            guard let item, let base else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                if let path = await support.importImage(data, ext, base) {
                    onChange(.text(path))
                }
            }
        }
    }
}

/// The small plus, then the field's name.
private struct EmptyFieldLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.caption.weight(.semibold))
            configuration.title
        }
    }
}

/// Lays its views in a row, and starts a new row where the width ends.
private struct FieldFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let placed = frames(for: subviews, width: proposal.width ?? .infinity)
        return CGSize(width: placed.map(\.maxX).max() ?? 0, height: placed.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}

extension PropertyValue {
    /// No value, or one with nothing in it: the field shows as empty.
    static func isBlank(_ value: PropertyValue?) -> Bool {
        switch value {
        case nil, .null?: true
        case .text(let text)?: text.trimmingCharacters(in: .whitespaces).isEmpty
        case .list(let list)?: list.isEmpty
        default: false
        }
    }
}

/// A field's name after the symbol of its type: on the page, the symbol a
/// step quieter than the name, as on the Mac.
private struct FieldNameLabelStyle: LabelStyle {
    let isFlat: Bool

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if isFlat {
            HStack(spacing: 6) {
                configuration.icon
                    .foregroundStyle(Theme.tertiaryText)
                    .frame(minWidth: 18)
                configuration.title
            }
        } else {
            Label(configuration)
        }
    }
}
