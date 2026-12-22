import AppKit
import SwiftUI
import VaultKit

/// Where the question is written: the model's button, then the field in a
/// capsule of glass, with Send once there is something to ask and Stop
/// while the answer comes. What “@” and “/” propose shows over the field,
/// and a shortcut being made or changed.
struct ChatComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Bindable var chat: ChatSession
    /// A little taller in the middle of the page.
    var isLarge = false
    @State private var field = ChatField.Handle()

    private var picker: MentionPicker { chat.picker }

    var body: some View {
        let height: CGFloat = isLarge ? 44 : 36
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        HStack(alignment: .bottom, spacing: Self.spacing) {
            ModelButton(size: height)
            HStack(alignment: .bottom, spacing: 4) {
                ChatField(
                    draft: $chat.draft, inset: (height - ChatField.lineHeight) / 2, handle: field,
                    moved: { caret in
                        picker.update(chat.draft, caret: caret, model: model, window: window)
                        chat.shortcuts.update(chat.draft, caret: caret, window: window)
                    },
                    pressed: press)
                    .overlay(alignment: .topLeading) {
                        if chat.draft.isEmpty {
                            Text(chat.isEmpty ? String(localized: "Ask anything") : String(localized: "Ask a follow-up"))
                                .font(.system(size: ChatField.fontSize))
                                .foregroundStyle(Theme.tertiaryText)
                                .frame(height: height)
                                .allowsHitTesting(false)
                        }
                    }
                if chat.isRunning {
                    SendButton(symbol: "stop.fill", help: String(localized: "Stop"), action: chat.stop)
                        .padding(.bottom, (height - SendButton.size) / 2)
                } else if chat.draft.hasQuestion && AISettings.shared.isReady {
                    SendButton(symbol: "arrow.up", help: String(localized: "Send"), action: send)
                        .padding(.bottom, (height - SendButton.size) / 2)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, (height - SendButton.size) / 2)
            .glassEffect(.regular, in: shape)
            .contentShape(shape)
            .onTapGesture { field.focus() }
            .animation(Theme.quick, value: chat.draft.hasQuestion)
        }
        .overlay(alignment: .top) {
            // From the top of the field up, however tall the list is.
            Color.clear
                .frame(height: 0)
                .overlay(alignment: .bottomLeading) {
                    if picker.isShown {
                        MentionList(picker: picker, pick: pick)
                            .fixedSize()
                            .padding(.leading, height + Self.spacing)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    } else if let edit = chat.editing {
                        ShortcutEditor(edit: edit) { chat.editing = nil }
                            .id(edit.id)
                            // As wide as the composer, as tall as it is.
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 10)
                            .transition(.opacity)
                    } else if chat.shortcuts.isShown(in: window) {
                        ShortcutList(chat: chat) { use($0) }
                            .fixedSize()
                            .padding(.leading, height + Self.spacing)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    }
                }
        }
        .animation(Theme.quick, value: picker.isShown)
        .animation(Theme.quick, value: chat.shortcuts.isShown(in: window))
        .animation(Theme.quick, value: chat.editing?.id)
        .onChange(of: chat.editing == nil) { _, isDone in if isDone { field.focus() } }
        .onChange(of: window.chatMention, initial: true) { _, mention in chat.follow(mention) }
        .onChange(of: chat.conversation.id) { field.focus() }
    }

    private static let spacing: CGFloat = 8

    private func send() {
        picker.clear()
        chat.shortcuts.clear()
        chat.send(in: model, window: window)
    }

    private func use(_ shortcut: ChatShortcut) {
        chat.use(shortcut, about: chat.shortcuts.about, in: model, window: window)
    }

    /// Puts the name picked in place of what was typed after “@”.
    private func pick(_ option: MentionPicker.Option) {
        guard let range = picker.range else { return }
        picker.clear()
        field.insert(option.mention, at: range, in: $chat.draft)
    }

    /// Asks the shortcut, or opens it in the list to manage them.
    private func choose(_ shortcut: ChatShortcut) {
        if chat.shortcuts.isManaging { chat.edit(shortcut) } else { use(shortcut) }
    }

    /// A key the field leaves to the chat; false when it is the field's.
    private func press(_ key: ChatField.Key) -> Bool {
        let shortcuts = chat.shortcuts
        switch key {
        case .up, .down:
            if picker.isShown {
                picker.move(key == .up ? -1 : 1)
            } else if shortcuts.isShown(in: window) {
                shortcuts.move(key == .up ? -1 : 1, in: window)
            } else {
                return false
            }
        case .tab:
            if let option = picker.selected {
                pick(option)
            } else if let shortcut = shortcuts.selected(in: window) {
                choose(shortcut)
            } else {
                return false
            }
        case .escape:
            if picker.isShown {
                picker.dismiss()
            } else if chat.editing != nil {
                chat.editing = nil
            } else if shortcuts.isShown(in: window) {
                shortcuts.dismiss()
            } else if shortcuts.isArranging {
                shortcuts.isArranging = false
            } else {
                return false
            }
        case .enter:
            if let option = picker.selected {
                pick(option)
            } else if let shortcut = shortcuts.selected(in: window) {
                choose(shortcut)
            } else if !shortcuts.isShown(in: window) {
                send()
            }
        }
        return true
    }
}

/// Send, an arrow on the accent; Stop in its place while the answer comes.
private struct SendButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    static let size: CGFloat = 26

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: Self.size, height: Self.size)
                .background(Theme.accent, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Model

/// A robot in a circle of glass: the models the chat can answer with, each
/// with its logo, the one in use checked, then AI Settings….
private struct ModelButton: View {
    @Environment(\.openSettings) private var openSettings
    let size: CGFloat

    /// Past this many, each app and provider has a menu of its own.
    private static let flatLimit = 12

    var body: some View {
        let settings = AISettings.shared
        let sources = settings.sources
        let count = sources.reduce(0) { $0 + (settings.models[$1.id]?.count ?? 0) }
        Menu {
            ForEach(sources) { source in
                if count <= Self.flatLimit {
                    models(of: source)
                } else {
                    Menu {
                        models(of: source)
                    } label: {
                        Label { Text(source.name) } icon: { ModelLogo.menuImage(of: source) }
                    }
                }
                if let error = settings.modelErrors[source.id] {
                    Text("\(source.name): \(error)")
                }
            }
            if !sources.isEmpty { Divider() }
            Button(String(localized: "AI Settings…")) {
                SettingsRoute.shared.pane = .ai
                openSettings()
            }
        } label: {
            Image("robot")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.5)
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .circle)
        .help(settings.modelName.map { String(localized: "Model: \($0)") } ?? String(localized: "Model"))
        .accessibilityLabel(String(localized: "Model"))
        .accessibilityValue(settings.modelName ?? "")
    }

    private func models(of source: ModelSource) -> some View {
        let settings = AISettings.shared
        return ForEach(settings.models[source.id] ?? []) { info in
            let ref = ChatModelRef(provider: source.id, model: info.id)
            Toggle(isOn: Binding(get: { settings.model == ref }, set: { if $0 { settings.model = ref } })) {
                Label { Text(info.name) } icon: { ModelLogo.menuImage(of: source) }
            }
        }
    }
}

// MARK: Field

/// The text of the question, the names after “@” in the accent, each taken
/// out whole by Backspace. As tall as its text, up to eight lines.
struct ChatField: NSViewRepresentable {
    enum Key { case up, down, tab, escape, enter }

    @Binding var draft: ChatDraft
    /// Over and under the text.
    let inset: CGFloat
    let handle: Handle
    /// Where the caret is, as it moves or the text changes; nil when text
    /// is selected.
    let moved: (Int?) -> Void
    /// A key the chat may take; true when it did.
    let pressed: (Key) -> Bool
    /// As soon as it shows.
    var takesFocus = true

    static let fontSize: CGFloat = 13.5
    static let font = NSFont.systemFont(ofSize: fontSize)
    static let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
    private static let maxLines: CGFloat = 8

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1, for its temporary attributes: the names are colored
        // without touching the text, nor what Undo keeps.
        let textView = FieldTextView(usingTextLayoutManager: false)
        textView.takesFocus = takesFocus
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.font = Self.font
        textView.textColor = .labelColor
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: inset)
        textView.setAccessibilityLabel(String(localized: "Question"))
        Carets.paint(textView)
        handle.textView = textView
        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.verticalScrollElasticity = .none
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.textContainerInset.height != inset { textView.textContainerInset.height = inset }
        if textView.string != draft.text, !textView.hasMarkedText() {
            context.coordinator.isUpdating = true
            textView.string = draft.text
            textView.setSelectedRange(NSRange(location: (draft.text as NSString).length, length: 0))
            context.coordinator.undo.removeAllActions()
            context.coordinator.isUpdating = false
        }
        Self.color(textView, draft: draft)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width < .infinity else { return nil }
        let text = draft.text.isEmpty || draft.text.hasSuffix("\n") ? draft.text + " " : draft.text
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.font])
        let lines = max(1, (bounds.height / Self.lineHeight).rounded())
        return CGSize(width: width, height: min(lines, Self.maxLines) * Self.lineHeight + inset * 2)
    }

    /// The names in the accent.
    fileprivate static func color(_ textView: NSTextView, draft: ChatDraft) {
        guard let layout = textView.layoutManager else { return }
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: whole)
        guard textView.string == draft.text else { return }
        for (_, range) in draft.ranges {
            layout.addTemporaryAttribute(.foregroundColor, value: AccentChoice.current.color, forCharacterRange: range)
        }
    }

    /// The field's text view, for what is done to it from outside.
    @MainActor
    final class Handle {
        fileprivate weak var textView: NSTextView?

        func focus() {
            guard let textView else { return }
            textView.window?.makeFirstResponder(textView)
        }

        /// Names something in the text, as if typed, so Undo takes it back.
        func insert(_ mention: ChatMention, at range: NSRange, in draft: Binding<ChatDraft>) {
            guard let textView else { return }
            var written = draft.wrappedValue
            guard range.location + range.length <= (written.text as NSString).length else { return }
            let caret = written.insert(mention, at: range)
            let whole = NSRange(location: 0, length: (textView.string as NSString).length)
            // Known before the text view says it changed.
            draft.wrappedValue = ChatDraft(naming: mention, in: draft.wrappedValue)
            guard textView.shouldChangeText(in: whole, replacementString: written.text) else { return }
            textView.textStorage?.replaceCharacters(in: whole, with: written.text)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: caret, length: 0))
            focus()
        }
    }

    private final class FieldTextView: NSTextView {
        /// Takes the keys as soon as it is in the window.
        var takesFocus = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if takesFocus { window?.makeFirstResponder(self) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatField
        /// While the text is set from the draft, not typed.
        var isUpdating = false
        /// The field's own: what is typed here is not the page's to undo.
        let undo = UndoManager()

        init(_ parent: ChatField) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func textDidChange(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView else { return }
            parent.draft.text = textView.string
            ChatField.color(textView, draft: parent.draft)
            report(textView)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isUpdating, let textView = notification.object as? NSTextView,
                  // Told again once the text has changed.
                  textView.string == parent.draft.text else { return }
            report(textView)
        }

        private func report(_ textView: NSTextView) {
            let selection = textView.selectedRange()
            parent.moved(selection.length == 0 ? selection.location : nil)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            // The keys of an input method are its own.
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                return parent.pressed(.up)
            case #selector(NSResponder.moveDown(_:)):
                return parent.pressed(.down)
            case #selector(NSResponder.insertTab(_:)):
                if !parent.pressed(.tab) { textView.window?.selectNextKeyView(nil) }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.pressed(.escape)
            case #selector(NSResponder.insertNewline(_:)):
                // Shift-Return starts a line.
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
                return parent.pressed(.enter)
            case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteWordBackward(_:)):
                let selection = textView.selectedRange()
                guard selection.length == 0, let range = parent.draft.mentionBehind(selection.location) else { return false }
                textView.insertText("", replacementRange: range)
                return true
            default:
                return false
            }
        }
    }
}
