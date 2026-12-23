import SwiftUI
import VaultKit

/// Before the first question, the first shortcuts that can be asked here,
/// each on a small pill of glass. Arranged, all of them, each with its
/// minus: a click opens one, a drag moves it; then New and Done.
struct ShortcutPills: View {
    @Environment(ChatHost.self) private var host
    let chat: ChatSession
    /// Side by side in this width, rather than one over the other.
    let rowWidth: CGFloat?

    /// The others are in the list “/” opens.
    private static let limit = 4
    static let height = ChatComposer.height - 2

    var body: some View {
        let isArranging = chat.shortcuts.isArranging
        let proposed = ChatShortcuts.shared.proposed(about: host.chatMention)
        let shown = isArranging ? proposed : Array(proposed.prefix(Self.limit))
        // The same pills in both, which glide from one to the other.
        let layout = rowWidth.map { AnyLayout(FlowLayout(spacing: 8, lineSpacing: 10, width: $0)) }
            ?? AnyLayout(VStackLayout(alignment: .leading, spacing: isArranging ? 12 : 8))
        layout {
            ForEach(shown) { pill($0) }
            if isArranging {
                HStack(spacing: 8) {
                    PillButton(title: String(localized: "New"), symbol: "plus") { chat.newShortcut() }
                    PillButton(title: String(localized: "Done"), isProminent: true) { chat.shortcuts.isArranging = false }
                }
            }
        }
        // Out of the way of a question or a shortcut being written.
        .opacity(isAside ? 0 : 1)
        .allowsHitTesting(!isAside)
        .accessibilityHidden(isAside)
        .animation(Theme.quick, value: isAside)
        .animation(Theme.motion, value: isArranging)
        .animation(Theme.motion, value: shown.map(\.id))
    }

    private var isAside: Bool {
        chat.draft.hasQuestion || chat.showsList || chat.editing != nil
    }

    @ViewBuilder
    private func pill(_ shortcut: ChatShortcut) -> some View {
        if chat.shortcuts.isArranging {
            // Not a button, which would keep the drag for itself.
            ShortcutFace(shortcut: shortcut)
                .glassEffect(.regular, in: .capsule)
                .onTapGesture { chat.edit(shortcut) }
                .accessibilityAddTraits(.isButton)
                .overlay(alignment: .topLeading) {
                    Button { host.deleteShortcut(shortcut) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(.gray, in: .circle)
                            .contentShape(Circle().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .help(String(localized: "Delete"))
                    .accessibilityLabel(String(localized: "Delete \(shortcut.title)"))
                }
                .draggable(shortcut.id) { ShortcutFace(shortcut: shortcut).background(Theme.page, in: .capsule) }
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first else { return false }
                    // Dropped on one, it takes its place, and that one moves
                    // toward where it came from.
                    let order = ChatShortcuts.shared.all.map(\.id)
                    guard let from = order.firstIndex(of: id), let to = order.firstIndex(of: shortcut.id) else { return false }
                    return ChatShortcuts.shared.move(id, to: shortcut.id, after: from < to)
                }
        } else {
            Button { chat.use(shortcut, about: host.chatMention, in: host.chatPlace) } label: { ShortcutFace(shortcut: shortcut) }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .contextMenu {
                    ShortcutMenu(shortcut: shortcut, chat: chat)
                    Divider()
                    Button(String(localized: "Manage Shortcuts"), systemImage: "square.grid.2x2") {
                        chat.shortcuts.isArranging = true
                    }
                }
        }
    }
}

/// A shortcut's icon and name, as its pill holds them.
private struct ShortcutFace: View {
    let shortcut: ChatShortcut

    var body: some View {
        HStack(spacing: 8) {
            ShortcutIcon(icon: shortcut.icon, size: 16)
            Text(shortcut.title)
                .font(Theme.chatControl)
                .lineLimit(1)
        }
        .padding(.leading, 11)
        .padding(.trailing, 14)
        .frame(height: ShortcutPills.height)
        .contentShape(.capsule)
    }
}

/// What a pill or a row of the list offers.
private struct ShortcutMenu: View {
    @Environment(ChatHost.self) private var host
    let shortcut: ChatShortcut
    let chat: ChatSession

    var body: some View {
        Button(String(localized: "Edit…"), systemImage: "pencil") { chat.edit(shortcut) }
        Button(String(localized: "Delete"), systemImage: "trash", role: .destructive) { host.deleteShortcut(shortcut) }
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
                Text(title).font(Theme.chatControl.weight(isProminent ? .semibold : .regular))
            }
            // As wide as its word, even while the pills move.
            .fixedSize()
            .foregroundStyle(isProminent ? Theme.onAccent : .primary)
            .padding(.horizontal, 14)
            .frame(height: ShortcutPills.height)
            .background(isProminent ? Theme.accent : Theme.fill, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

private struct ShortcutIcon: View {
    let icon: String
    let size: CGFloat

    var body: some View {
        Group {
            switch IconChoice(icon) ?? .symbol("star") {
            case .emoji(let emoji): Text(emoji)
            case .symbol(let name): Image(systemName: name)
            }
        }
        .font(.system(size: size * 0.8, weight: .medium))
        .foregroundStyle(Theme.secondaryText)
        .frame(width: size, height: size)
    }
}

// MARK: List

/// The shortcuts on one panel of glass over the field: a click asks one.
/// Each can be changed or deleted, under the pointer or from its menu;
/// dragged, it takes another place.
struct ShortcutList: View {
    @Environment(ChatHost.self) private var host
    let chat: ChatSession
    let width: CGFloat
    let use: (ChatShortcut) -> Void

    #if os(macOS)
    static let width: CGFloat = 270
    private static let mostRows = 8
    #else
    static let width: CGFloat = 300
    private static let mostRows = 5
    #endif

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
                    .frame(height: CGFloat(min(options.count, Self.mostRows)) * GlassRows.rowHeight)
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
            NewShortcutRow { chat.newShortcut() }
        }
        .glassMenuPanel(width: width)
    }

    private func row(_ shortcut: ChatShortcut, index: Int) -> some View {
        let picker = chat.shortcuts
        let isSelected = index == picker.selection
        return HStack(spacing: 10) {
            ShortcutIcon(icon: shortcut.icon, size: 18)
            Text(shortcut.title)
            Spacer(minLength: 0)
            #if os(macOS)
            if isSelected {
                HStack(spacing: 2) {
                    RowButton(symbol: "pencil", help: String(localized: "Edit")) { chat.edit(shortcut) }
                    RowButton(symbol: "trash", help: String(localized: "Delete")) { host.deleteShortcut(shortcut) }
                }
            }
            #endif
        }
        .glassMenuRow(isLit: isSelected, endsWithButton: isSelected)
        .onHover { if $0 { picker.selection = index } }
        .onTapGesture { use(shortcut) }
        .contextMenu { ShortcutMenu(shortcut: shortcut, chat: chat) }
        .draggable(shortcut.id) { ShortcutFace(shortcut: shortcut).background(Theme.page, in: .capsule) }
        .dropDestination(for: String.self) { ids, location in
            guard let id = ids.first else { return false }
            return withAnimation(Theme.motion) {
                ChatShortcuts.shared.move(id, to: shortcut.id, after: location.y > GlassRows.rowHeight / 2)
            }
        }
    }
}

private struct NewShortcutRow: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(Theme.chatControl.weight(.medium))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 18)
                Text("New Shortcut…")
                Spacer(minLength: 0)
            }
            .glassMenuRow(isLit: isHovered)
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
    @Environment(ChatHost.self) private var host
    let close: () -> Void

    @State private var shortcut: ChatShortcut
    @State private var question: ChatDraft
    @State private var picker = MentionPicker(offersThis: true)
    @State private var field = ChatField.Handle()
    @State private var isPickingIcon = false
    @FocusState private var isNaming: Bool

    init(shortcut: ChatShortcut, close: @escaping () -> Void) {
        self.close = close
        _shortcut = State(initialValue: shortcut)
        _question = State(initialValue: shortcut.draft)
    }

    /// The room the pill takes over the field.
    static let pillRoom = ShortcutPills.height + 10

    var body: some View {
        let height = ChatComposer.height
        HStack(alignment: .bottom, spacing: ChatComposer.spacing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: height, height: height)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .help(String(localized: "Cancel"))
            .accessibilityLabel(String(localized: "Cancel"))
            ChatFieldCapsule(
                prompt: String(localized: "What to ask"), draft: $question, handle: field, takesFocus: false,
                moved: { caret in picker.update(question, caret: caret, among: host.chatNames) },
                pressed: press) {
                DiscButton(symbol: "checkmark", help: String(localized: "Save"), action: save)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.35)
            }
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
        #if os(macOS)
        .onExitCommand(perform: close)
        #endif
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
                IconPicker(current: shortcut.icon, color: nil, choose: { icon in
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
        .font(Theme.chatControl)
        .padding(.leading, 11)
        .padding(.trailing, 10)
        .frame(height: ShortcutPills.height)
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
