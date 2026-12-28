import SwiftUI
import VaultKit

extension EnvironmentValues {
    /// What a value to fill in shows while empty; nothing in a table.
    @Entry var emptyWord = String(localized: "Empty")
}

/// A URL field's value where it is edited, the same in a note and in a
/// table on iPhone: the name of the site, and an arrow that opens it. The
/// name opens `LinkEditor`, a popover on the Mac, a small sheet above the
/// keyboard on iPhone. (The Mac's table draws its own.)
struct LinkField: View {
    let name: String
    let value: String?
    /// The row was just given back to an empty field: its editor opens.
    var startsEditing = false
    let onChange: (String?) -> Void
    @State private var isEditing = false
    @Environment(\.emptyWord) private var emptyWord

    var body: some View {
        HStack(spacing: 4) {
            Button { isEditing = true } label: { label }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityValue(value.map(PropertyLink.label(for:)) ?? String(localized: "Empty"))
            if let url = PropertyLink.url(for: value ?? "") {
                Link(destination: url) {
                    Image(systemName: PropertyLink.symbol)
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(PropertyLink.label(for: url.absoluteString))")
                #if os(macOS)
                .help("Open \(PropertyLink.label(for: url.absoluteString))")
                .pointerStyle(.link)
                #endif
            }
        }
        .task { if startsEditing { isEditing = true } }
        #if os(macOS)
        .popover(isPresented: $isEditing, arrowEdge: .bottom) { editor }
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        .sheet(isPresented: $isEditing) { editor.fittedSheet() }
        #endif
    }

    private var editor: some View {
        LinkEditor(name: name, value: value, close: { isEditing = false }, onChange: onChange)
    }

    private var label: some View {
        Text(value.map(PropertyLink.label(for:)) ?? emptyWord)
            .font(Theme.body)
            .foregroundStyle(value == nil ? AnyShapeStyle(Theme.tertiaryText) : AnyShapeStyle(.primary))
            .lineLimit(1)
            #if os(macOS)
            .padding(.horizontal, 8)
            // The arrow is right after the address it opens.
            .frame(maxWidth: value == nil ? 360 : nil, minHeight: Theme.controlHeight, alignment: .leading)
            .contentShape(.rect)
            .hoverHighlight()
            #else
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(.rect)
            #endif
    }
}

/// The whole address of a URL field, to type or paste, and what is done
/// with it: Open, Copy, Clear. Saved as it closes; Escape leaves it as it
/// was.
struct LinkEditor: View {
    let name: String
    let value: String?
    let close: () -> Void
    let onChange: (String?) -> Void
    @Environment(\.openURL) private var openURL
    @State private var draft: String
    @State private var isCopied = false
    @State private var isDone = false
    @FocusState private var isFocused: Bool

    init(name: String, value: String?, close: @escaping () -> Void, onChange: @escaping (String?) -> Void) {
        self.name = name
        self.value = value
        self.close = close
        self.onChange = onChange
        _draft = State(initialValue: value ?? "")
    }

    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if os(iOS)
            Text(name)
                .font(.headline)
                .padding(.horizontal, 4)
            #endif
            field
            HStack(spacing: 8) {
                button("Open", PropertyLink.symbol, isMain: true) {
                    if let url = PropertyLink.url(for: text) { openURL(url) }
                    finish()
                }
                .disabled(PropertyLink.url(for: text) == nil)
                button(isCopied ? "Copied" : "Copy", isCopied ? "checkmark" : "square.on.square", action: copy)
                    .disabled(text.isEmpty)
                button("Clear", "xmark") {
                    draft = ""
                    finish()
                }
                .disabled(text.isEmpty)
            }
        }
        #if os(macOS)
        .padding(12)
        .frame(width: 320)
        .onExitCommand {
            isDone = true
            close()
        }
        #else
        .padding(20)
        #endif
        // A closed popover or a sheet pulled down keeps what was typed.
        .onDisappear(perform: save)
    }

    private var field: some View {
        TextField(name, text: $draft, prompt: Text(verbatim: "https://"), axis: .vertical)
            .labelsHidden()
            .lineLimit(1...6)
            .textFieldStyle(.plain)
            .font(Theme.body)
            .autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            #endif
            .padding(12)
            .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
            .focused($isFocused)
            .onAppear { isFocused = true }
            .onSubmit(finish)
            .onChange(of: draft) { _, new in
                isCopied = false
                // An address holds on several lines, but has no line break:
                // Return is what types one, on iPhone.
                if new.contains(where: \.isNewline) {
                    draft = new.filter { !$0.isNewline }
                    finish()
                }
            }
    }

    private func button(
        _ title: LocalizedStringKey, _ symbol: String, isMain: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(LinkActionStyle(isMain: isMain))
    }

    private func copy() {
        text.copyToClipboard()
        isCopied = true
    }

    private func finish() {
        save()
        close()
    }

    private func save() {
        guard !isDone else { return }
        isDone = true
        if text != (value ?? "") { onChange(text.isEmpty ? nil : text) }
    }
}

/// A capsule a third of the editor wide: in the accent for Open, gray for
/// the others.
private struct LinkActionStyle: ButtonStyle {
    let isMain: Bool
    @Environment(\.isEnabled) private var isEnabled

    #if os(macOS)
    private static let height: CGFloat = 32
    #else
    private static let height: CGFloat = 44
    #endif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.bodyMedium)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isMain ? Theme.onAccent : Color.primary)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(isMain ? Theme.accent : Theme.fill, in: .capsule)
            .contentShape(.capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
    }
}

#if os(iOS)
extension View {
    /// A sheet as tall as what it holds, just above the keyboard.
    func fittedSheet() -> some View { modifier(FittedSheet()) }
}

private struct FittedSheet: ViewModifier {
    @State private var height: CGFloat = 190

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.hidden)
    }
}
#endif
