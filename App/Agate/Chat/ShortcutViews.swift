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
        let proposed = ChatShortcuts.shared.proposed(about: window.chatMention, in: window)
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
        chat.draft.hasQuestion || chat.picker.isShown || chat.shortcuts.isShown(in: window) || chat.editing != nil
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

/// The shortcuts on one panel of glass over the field: a click asks one,
/// or, once all are shown, opens it. Under the pointer, each can be
/// changed or deleted; dragged, it takes another place.
struct ShortcutList: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession
    let use: (ChatShortcut) -> Void

    private static let rowHeight: CGFloat = 34
    private static let mostRows = 8

    var body: some View {
        let picker = chat.shortcuts
        let options = picker.options(in: window)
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
            ActionRow(title: String(localized: "New Shortcut…"), symbol: "plus", height: Self.rowHeight) {
                chat.newShortcut(in: window)
            }
            if !picker.isManaging, options.count < ChatShortcuts.shared.all.count {
                ActionRow(title: String(localized: "Show All"), symbol: "list.bullet", height: Self.rowHeight) { picker.manage() }
            }
        }
        .padding(6)
        .frame(width: 270)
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
            } else if picker.isManaging {
                Text(shortcut.place.title)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, isSelected ? 5 : 10)
        .frame(height: Self.rowHeight)
        .background(isSelected ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
        .onHover { if $0 { picker.selection = index } }
        .onTapGesture { if picker.isManaging { chat.edit(shortcut) } else { use(shortcut) } }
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

/// What the list ends with.
private struct ActionRow: View {
    let title: String
    let symbol: String
    let height: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13.5))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.accent)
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

/// A shortcut made or changed as a note is written: its icon and name, the
/// question, then where it is proposed, on a card of glass over the field. In the question, “@” names what is open as
/// This, or any base or note.
struct ShortcutEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let edit: ShortcutEdit
    let close: () -> Void

    @State private var shortcut: ChatShortcut
    @State private var question: ChatDraft
    @State private var picker = MentionPicker(offersThis: true)
    @State private var field = ChatField.Handle()
    @State private var isPickingIcon = false
    @FocusState private var isNaming: Bool

    init(edit: ShortcutEdit, close: @escaping () -> Void) {
        self.edit = edit
        self.close = close
        _shortcut = State(initialValue: edit.shortcut)
        _question = State(initialValue: edit.shortcut.draft)
    }

    private static let nameSize: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { isPickingIcon = true } label: {
                    ShortcutIcon(icon: shortcut.icon, size: 20)
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Icon"))
                .accessibilityLabel(String(localized: "Icon"))
                .popover(isPresented: $isPickingIcon, arrowEdge: .leading) {
                    IconPicker(current: shortcut.icon, choose: { icon in
                        shortcut.icon = icon
                        isPickingIcon = false
                    })
                }
                TextField("Name", text: $shortcut.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: Self.nameSize, weight: .semibold))
                    .focused($isNaming)
                    .onSubmit { field.focus() }
            }
            .padding(.leading, -3)
            questionField
                .padding(.top, 3)
            HStack(spacing: 8) {
                if places.count > 1 { placeMenu }
                Spacer(minLength: 0)
                RoundButton(symbol: "xmark", help: String(localized: "Cancel"), action: close)
                RoundButton(symbol: "checkmark", help: String(localized: "Save"), isProminent: true, action: save)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.4)
            }
            .padding(.top, 8)
        }
        .padding(.top, 12)
        .padding(.leading, 16)
        .padding([.trailing, .bottom], 12)
        .frame(maxWidth: 420)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
        .onExitCommand(perform: close)
        .onAppear { isNaming = true }
    }

    private var questionField: some View {
        ChatField(
            draft: $question, inset: 4, handle: field,
            moved: { caret in picker.update(question, caret: caret, model: model, window: window) },
            pressed: press, takesFocus: false)
            .overlay(alignment: .topLeading) {
                if question.isEmpty {
                    Text("What to ask")
                        .font(.system(size: ChatField.fontSize))
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.top, 4)
                        .allowsHitTesting(false)
                }
            }
            .frame(minHeight: 44, alignment: .top)
            .contentShape(.rect)
            .onTapGesture { field.focus() }
            .overlay(alignment: .top) {
                Color.clear
                    .frame(height: 0)
                    .overlay(alignment: .bottomLeading) {
                        if picker.isShown {
                            MentionList(picker: picker, pick: pick)
                                .fixedSize()
                                .padding(.bottom, 4)
                        }
                    }
            }
            // The names over what is above the field.
            .zIndex(1)
    }

    private var placeMenu: some View {
        Menu {
            Picker(String(localized: "Show In"), selection: $shortcut.place) {
                ForEach(places, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Text(shortcut.place.title)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Theme.fill, in: .capsule)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(String(localized: "Where It Is Proposed"))
    }

    /// Everywhere, what is open, and where it was kept to.
    private var places: [ChatShortcut.Place] {
        var places: [ChatShortcut.Place] = [.everywhere]
        for place in [edit.shortcut.place, window.shortcutPlace].compactMap({ $0 }) where !places.contains(place) {
            places.append(place)
        }
        return places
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

/// Cancel, or Save on the accent.
private struct RoundButton: View {
    let symbol: String
    let help: String
    var isProminent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isProminent ? Theme.onAccent : .primary)
                .frame(width: 30, height: 30)
                .background(isProminent ? Theme.accent : Theme.fill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
