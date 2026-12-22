import SwiftUI
import VaultKit

/// Before the first question, the first shortcuts that can be asked here,
/// each on a small pill of glass, then a button to make one. Arranged, all
/// of them, each with its minus: a click opens one, a drag moves it.
struct ShortcutPills: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    /// Side by side rather than one over the other.
    let isRow: Bool

    /// The others are in the list “/” opens.
    private static let limit = 4

    var body: some View {
        let isArranging = chat.shortcuts.isArranging
        let proposed = ChatShortcuts.shared.proposed(about: window.chatMention)
        let shown = isArranging ? proposed : Array(proposed.prefix(Self.limit))
        // The last shares its line with the buttons, over the field.
        let hasLast = !isRow && !isArranging
        let layout = isRow ? AnyLayout(FlowLayout(spacing: 8, lineSpacing: 10))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: isArranging ? 12 : 8))
        layout {
            ForEach(hasLast ? shown.dropLast() : shown[...]) { pill($0) }
            HStack(spacing: 8) {
                if hasLast, let last = shown.last { pill(last) }
                if isArranging {
                    PillButton(title: String(localized: "New"), symbol: "plus") { chat.newShortcut(in: window) }
                    PillButton(title: String(localized: "Done"), isProminent: true) { chat.shortcuts.isArranging = false }
                } else {
                    add
                }
            }
        }
        .frame(maxWidth: isRow ? ChatPanel.pageWidth - 24 : nil)
        // Out of the way of a question or a shortcut being written.
        .opacity(isAside ? 0 : 1)
        .allowsHitTesting(!isAside)
        .accessibilityHidden(isAside)
        .animation(Theme.quick, value: isAside)
        .animation(Theme.motion, value: isArranging)
        .animation(Theme.motion, value: shown.map(\.id))
    }

    private var isAside: Bool {
        chat.draft.hasQuestion || chat.picker.isShown || chat.shortcuts.isShown || chat.editing != nil
    }

    @ViewBuilder
    private func pill(_ shortcut: ChatShortcut) -> some View {
        if chat.shortcuts.isArranging {
            face(shortcut) { chat.edit(shortcut) }
                .overlay(alignment: .topLeading) {
                    Button { ChatShortcuts.shared.delete(shortcut, in: model) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(.gray, in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .help(String(localized: "Delete"))
                    .accessibilityLabel(String(localized: "Delete \(shortcut.title)"))
                }
                .modifier(Jiggle())
                .draggable(shortcut.id) { DragPreview(title: shortcut.title) }
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first else { return false }
                    // Dropped on one, it takes its place, and that one moves
                    // toward where it came from.
                    let order = ChatShortcuts.shared.all.map(\.id)
                    guard let from = order.firstIndex(of: id), let to = order.firstIndex(of: shortcut.id) else { return false }
                    return ChatShortcuts.shared.move(id, to: shortcut.id, after: from < to)
                }
        } else {
            face(shortcut) { chat.use(shortcut, about: window.chatMention, in: model, window: window) }
                .contextMenu {
                    Button(String(localized: "Edit…"), systemImage: "pencil") { chat.edit(shortcut) }
                    Button(String(localized: "Delete"), systemImage: "trash", role: .destructive) {
                        ChatShortcuts.shared.delete(shortcut, in: model)
                    }
                    Divider()
                    Button(String(localized: "Manage Shortcuts"), systemImage: "square.grid.2x2") {
                        chat.shortcuts.isArranging = true
                    }
                }
        }
    }

    private func face(_ shortcut: ChatShortcut, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ShortcutIcon(icon: shortcut.icon, size: 16)
                Text(shortcut.title)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            .padding(.leading, 11)
            .padding(.trailing, 14)
            .frame(height: 34)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var add: some View {
        Button { chat.newShortcut(in: window) } label: {
            Image(systemName: "plus")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 34, height: 34)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .help(String(localized: "New Shortcut"))
        .accessibilityLabel(String(localized: "New Shortcut"))
    }
}

/// New and Done, after the pills being arranged.
private struct PillButton: View {
    let title: String
    var symbol: String?
    var isProminent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .medium)) }
                Text(title).font(.system(size: 13, weight: isProminent ? .semibold : .regular))
            }
            .foregroundStyle(isProminent ? Theme.onAccent : .primary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(isProminent ? Theme.accent : Theme.fill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Tilts one way and the other while the pills are arranged, each from
/// its own side.
private struct Jiggle: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTilted = false
    @State private var side: Double = Bool.random() ? 1 : -1

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(reduceMotion ? 0 : (isTilted ? 0.7 : -0.7) * side))
            .animation(.easeInOut(duration: 0.15).repeatForever(autoreverses: true), value: isTilted)
            .onAppear { isTilted = true }
    }
}

private struct ShortcutIcon: View {
    let icon: String
    let size: CGFloat

    var body: some View {
        IconImage(icon: IconChoice(icon) ?? .symbol("star"), style: AnyShapeStyle(.primary), size: size)
            .fontWeight(.medium)
    }
}

// MARK: List

/// The shortcuts on one panel of glass over the field: a click asks one.
/// Under the pointer, each can be changed or deleted; dragged, it takes
/// another place.
struct ShortcutList: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    let use: (ChatShortcut) -> Void

    private static let rowHeight: CGFloat = 34
    private static let mostRows = 8

    var body: some View {
        let picker = chat.shortcuts
        let options = picker.options
        VStack(spacing: 0) {
            if !options.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(options.enumerated()), id: \.element.id) { index, shortcut in
                                row(shortcut, index: index)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: CGFloat(min(options.count, Self.mostRows)) * Self.rowHeight)
                    .onChange(of: picker.selection) {
                        if options.indices.contains(picker.selection) { proxy.scrollTo(options[picker.selection].id) }
                    }
                }
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
            }
            NewShortcutRow(height: Self.rowHeight) { chat.newShortcut(in: window) }
        }
        .padding(6)
        .frame(maxWidth: 270)
        .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func row(_ shortcut: ChatShortcut, index: Int) -> some View {
        let picker = chat.shortcuts
        let isSelected = index == picker.selection
        return HStack(spacing: 10) {
            ShortcutIcon(icon: shortcut.icon, size: 18)
            Text(shortcut.title)
                .font(.system(size: 13.5))
                .lineLimit(1)
            Spacer(minLength: 0)
            if isSelected {
                HStack(spacing: 2) {
                    button("pencil", String(localized: "Edit")) { chat.edit(shortcut) }
                    button("trash", String(localized: "Delete")) { ChatShortcuts.shared.delete(shortcut, in: model) }
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, isSelected ? 5 : 10)
        .frame(height: Self.rowHeight)
        .background(isSelected ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
        .onHover { if $0 { picker.selection = index } }
        .onTapGesture { use(shortcut) }
        .draggable(shortcut.id) { DragPreview(title: shortcut.title) }
        .dropDestination(for: String.self) { ids, location in
            guard let id = ids.first else { return false }
            return withAnimation(Theme.motion) {
                ChatShortcuts.shared.move(id, to: shortcut.id, after: location.y > Self.rowHeight / 2)
            }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct NewShortcutRow: View {
    let height: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text("New Shortcut…")
                    .font(.system(size: 13.5))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: Editor

/// A shortcut made or changed where it will be: its pill over the field,
/// its icon and name written in it, and its question in the field, with
/// Cancel in the model's place and Save in Send's. In the question, “@”
/// names what is open as This, or any base or note.
struct ShortcutEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    /// As tall as the field it takes the place of.
    let isLarge: Bool
    let close: () -> Void

    @State private var shortcut: ChatShortcut
    @State private var question: ChatDraft
    @State private var picker = MentionPicker(offersThis: true)
    @State private var field = ChatField.Handle()
    @State private var isPickingIcon = false
    @FocusState private var isNaming: Bool

    init(shortcut: ChatShortcut, isLarge: Bool, close: @escaping () -> Void) {
        self.isLarge = isLarge
        self.close = close
        _shortcut = State(initialValue: shortcut)
        _question = State(initialValue: shortcut.draft)
    }

    /// The room the pill takes over the field.
    static let pillRoom: CGFloat = 44

    var body: some View {
        let height: CGFloat = isLarge ? 44 : 36
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        HStack(alignment: .bottom, spacing: ChatComposer.spacing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: height, height: height)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help(String(localized: "Cancel"))
            .accessibilityLabel(String(localized: "Cancel"))
            HStack(alignment: .bottom, spacing: 4) {
                ChatField(
                    draft: $question, inset: (height - ChatField.lineHeight) / 2, handle: field,
                    moved: { caret in picker.update(question, caret: caret, model: model, window: window) },
                    pressed: press, takesFocus: false)
                    .overlay(alignment: .topLeading) {
                        if question.isEmpty {
                            Text("What to ask")
                                .font(.system(size: ChatField.fontSize))
                                .foregroundStyle(Theme.tertiaryText)
                                .frame(height: height)
                                .allowsHitTesting(false)
                        }
                    }
                SendButton(symbol: "checkmark", help: String(localized: "Save"), action: save)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.35)
                    .padding(.bottom, (height - SendButton.size) / 2)
            }
            .padding(.leading, 15)
            .padding(.trailing, (height - SendButton.size) / 2)
            .glassEffect(.regular, in: shape)
            .contentShape(shape)
            .onTapGesture { field.focus() }
        }
        .overlay(alignment: .top) {
            // From the top of the field up, as the lists.
            Color.clear
                .frame(height: 0)
                .overlay(alignment: .bottomLeading) {
                    pill
                        .padding(.bottom, 10)
                        .opacity(picker.isShown ? 0 : 1)
                }
                .overlay(alignment: .bottomLeading) {
                    if picker.isShown {
                        MentionList(picker: picker, pick: pick)
                            .fixedSize()
                            .padding(.leading, height + ChatComposer.spacing)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    }
                }
        }
        .animation(Theme.quick, value: picker.isShown)
        .onExitCommand(perform: close)
        .onAppear { isNaming = true }
    }

    /// The pill as it will be, edged in the accent while it is written.
    private var pill: some View {
        HStack(spacing: 8) {
            Button { isPickingIcon = true } label: {
                ShortcutIcon(icon: shortcut.icon, size: 16)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Change Icon"))
            .accessibilityLabel(String(localized: "Change Icon"))
            .popover(isPresented: $isPickingIcon, arrowEdge: .top) {
                IconPicker(current: shortcut.icon, choose: { icon in
                    shortcut.icon = icon
                    isPickingIcon = false
                })
            }
            // As wide as the name: a text field takes all it is given.
            Text(shortcut.title.isEmpty ? String(localized: "Name") : shortcut.title)
                .lineLimit(1)
                .padding(.trailing, 6)
                .opacity(0)
                .accessibilityHidden(true)
                .overlay(alignment: .leading) {
                    TextField("Name", text: $shortcut.title)
                        .textFieldStyle(.plain)
                        .focused($isNaming)
                        .onSubmit { field.focus() }
                }
        }
        .font(.system(size: 13))
        .padding(.leading, 11)
        .padding(.trailing, 10)
        .frame(height: 34)
        .glassEffect(.regular, in: .capsule)
        .overlay { Capsule().strokeBorder(Theme.accent, lineWidth: 1).allowsHitTesting(false) }
        .fixedSize()
    }

    private var canSave: Bool {
        !shortcut.title.trimmingCharacters(in: .whitespaces).isEmpty && question.hasQuestion
    }

    private func save() {
        guard canSave else { return }
        shortcut.title = shortcut.title.trimmingCharacters(in: .whitespaces)
        shortcut.question = question.text.trimmingCharacters(in: .whitespacesAndNewlines)
        shortcut.mentions = question.mentions.filter { $0 != .this }
        ChatShortcuts.shared.save(shortcut)
        close()
    }

    private func pick(_ option: MentionPicker.Option) {
        guard let range = picker.range else { return }
        picker.clear()
        field.insert(option.mention, at: range, in: $question)
    }

    private func press(_ key: ChatField.Key) -> Bool {
        switch key {
        case .up, .down:
            guard picker.isShown else { return false }
            picker.move(key == .up ? -1 : 1)
        case .tab:
            guard let option = picker.selected else { return false }
            pick(option)
        case .escape:
            if picker.isShown { picker.dismiss() } else { close() }
        case .enter:
            if let option = picker.selected { pick(option) } else { save() }
        }
        return true
    }
}
