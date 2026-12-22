import SwiftUI
import VaultKit

/// The page, and the chat on its right (⌘J): a card of Liquid Glass inset
/// from the window's edges, with what was asked and answered, the changes
/// waiting for the person, and where to write. The page makes room for the
/// card, and keeps that room while the card grows over it (Open as Page),
/// so nothing of the page moves then.
struct ChatBeside: ViewModifier {
    let isShown: Bool
    /// The page and the card's room together: how wide the card can grow.
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
            if isShown {
                ChatRoom()
                    .transition(.move(edge: .trailing))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .topTrailing) {
            if isShown {
                ChatPanel(fullWidth: width - ChatPanel.margin)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.slide, value: isShown)
    }
}

/// The room the page leaves for the chat's card.
private struct ChatRoom: View {
    @Environment(WindowModel.self) private var window

    var body: some View {
        Color.clear.frame(width: window.chatWidth + ChatPanel.margin)
    }
}

/// The chat's card. Open as Page widens it over the whole page, from its
/// left edge: its buttons stay under the pointer and its glass fades into
/// the page's color. The field glides with it to the middle of the page,
/// and the conversation with the field: laid out once for each width, one
/// fades into the other, so no line wraps again on the way.
private struct ChatPanel: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fullWidth: CGFloat
    @State private var dragStart: CGFloat?

    var body: some View {
        let chat = window.chat
        let isWide = window.isChatWide
        let room = max(fullWidth, window.chatWidth)
        let width = isWide ? room : window.chatWidth
        let column = isWide ? min(room, ChatPanel.pageWidth) : window.chatWidth
        let shape = RoundedRectangle(cornerRadius: ChatPanel.radius, style: .continuous)
        ZStack(alignment: .topTrailing) {
            if isWide {
                Theme.page
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .transition(.opacity)
            }
            ZStack(alignment: .trailing) {
                Color.clear
                    .frame(width: width)
                    .glassEffect(isWide ? .identity : .regular, in: shape)
                VStack(alignment: .trailing, spacing: 0) {
                    ChatHeader(chat: chat)
                        .frame(width: width)
                    ChatContent(chat: chat, isWide: isWide, width: column)
                        .padding(.trailing, (width - column) / 2)
                }
                .mask(alignment: .trailing) { shape.frame(width: width) }
                if !isWide {
                    Color.clear
                        .frame(width: width)
                        .allowsHitTesting(false)
                        .overlay(alignment: .leading) { edge }
                }
            }
            .frame(width: room, alignment: .trailing)
            .padding(.top, 4)
            .padding(.trailing, ChatPanel.margin)
            .padding(.bottom, ChatPanel.margin)
            .zIndex(1)
        }
        .animation(reduceMotion ? nil : Theme.motion, value: isWide)
        // Another base, view or note, from the sidebar or a link of the
        // answer: the page shows it, the chat back beside it.
        .onChange(of: window.place) { window.isChatWide = false }
        .task { await AISettings.shared.loadModels() }
    }

    /// The card's left edge, dragged to set its width.
    private var edge: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStart ?? window.chatWidth
                        dragStart = start
                        let range = WindowModel.chatWidths
                        window.chatWidth = min(max(start - drag.translation.width, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        WindowModel.savedChatWidth = window.chatWidth
                    })
            .offset(x: -4)
    }

    static let radius: CGFloat = 20
    /// From the window's edges.
    static let margin: CGFloat = 10
    /// The conversation's column, once the card is the page.
    static let pageWidth: CGFloat = 640
}

/// The conversation, and where to write. Before the first question: beside
/// the page, a few questions to start from right over the field; as the
/// page, the field in its middle under a title, the questions under it.
private struct ChatContent: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let chat: ChatSession
    let isWide: Bool
    let width: CGFloat

    var body: some View {
        let isEmpty = chat.isEmpty && !chat.isRunning
        let isReady = AISettings.shared.isReady
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                Color.clear
                if !isEmpty {
                    ChatMessages(chat: chat)
                        .frame(width: width)
                        .id(isWide)
                        .transition(Self.relay)
                } else if !isReady {
                    ConnectModel()
                        .frame(maxHeight: .infinity)
                        .transition(Self.relay)
                } else if isWide {
                    ChatTitle()
                        .padding(.bottom, 20)
                        .transition(Self.relay)
                } else {
                    Suggestions(chat: chat)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(Self.relay)
                }
            }
            ChatComposer(chat: chat)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            if isEmpty && isReady && isWide {
                ZStack(alignment: .top) {
                    Color.clear
                    Suggestions(chat: chat)
                        .padding(.horizontal, 12)
                }
                // The field a little above the middle.
                .padding(.bottom, 80)
                .transition(Self.relay)
            }
        }
        .frame(width: width)
        .animation(reduceMotion ? nil : Theme.motion, value: isEmpty)
    }

    /// One out, the other in while the field is on its way.
    private static let relay = AnyTransition.asymmetric(
        insertion: .opacity.animation(Theme.quick.delay(Theme.quickDuration / 2)),
        removal: .opacity.animation(Theme.quick))
}

// MARK: Header

/// The chat's name over the model that answers, a menu with that model,
/// whether the AI reads what the window shows, the chats kept, Save as Note
/// and Delete; then New Chat, Open as Page or back to the card, and Hide.
private struct ChatHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Bindable var chat: ChatSession

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ModelMenu()
                if let label = ChatSession.label(of: window) {
                    Toggle(String(localized: "Include “\(label)”"), isOn: $chat.attachesContext)
                }
                let chats = model.chats?.conversations ?? []
                if !chats.isEmpty {
                    Section(String(localized: "Chats")) {
                        ForEach(chats.prefix(20)) { conversation in
                            Button(conversation.displayTitle) { chat.open(conversation) }
                        }
                    }
                }
                Divider()
                Button(String(localized: "Save as Note")) { chat.saveAsNote(in: model) }
                    .disabled(chat.isEmpty || chat.isRunning)
                Button(String(localized: "Delete Chat"), role: .destructive) {
                    model.chats?.delete(chat.conversation.id)
                    chat.startNew()
                }
                .disabled(chat.isEmpty)
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(chat.isEmpty ? String(localized: "New Chat") : chat.conversation.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    if let name = AISettings.shared.modelName {
                        Text(name)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(String(localized: "Model and Chats"))
            .frame(maxWidth: .infinity, alignment: .leading)
            ChatIconButton(symbol: "square.and.pencil", help: String(localized: "New Chat")) {
                chat.startNew()
            }
            .disabled(chat.isEmpty)
            // One button for both ways, so it keeps its place.
            ChatIconButton(
                symbol: window.isChatWide ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                help: window.isChatWide ? String(localized: "Back to Sidebar") : String(localized: "Open as Page")
            ) {
                window.isChatWide.toggle()
            }
            ChatIconButton(symbol: "xmark", help: String(localized: "Hide Chat")) {
                window.isChatVisible = false
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: 52)
    }
}

/// The model the chat answers with, by provider.
private struct ModelMenu: View {
    var body: some View {
        let settings = AISettings.shared
        Menu(String(localized: "Model")) {
            ForEach(settings.agents) { agent in
                Section(agent.name) { models(of: agent.id) }
            }
            ForEach(settings.providers) { provider in
                Section(provider.name) {
                    if let error = settings.modelErrors[provider.id] {
                        Text(error)
                    }
                    models(of: provider.id)
                }
            }
        }
        .disabled(settings.providers.isEmpty && settings.agents.isEmpty)
    }

    private func models(of provider: String) -> some View {
        let settings = AISettings.shared
        return ForEach(settings.models[provider] ?? [], id: \.id) { info in
            let ref = ChatModelRef(provider: provider, model: info.id)
            Toggle(info.name, isOn: Binding(
                get: { settings.model == ref },
                set: { if $0 { settings.model = ref } }))
        }
    }
}

/// A header button: its symbol alone, a light fill under the pointer.
private struct ChatIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 28, height: 28)
                .background(isHovered && isEnabled ? Theme.hover : .clear, in: .rect(cornerRadius: 6, style: .continuous))
                .contentShape(.rect)
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { isHovered = $0 }
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Empty

/// Over the field in the middle of the page.
private struct ChatTitle: View {
    @Environment(WindowModel.self) private var window

    var body: some View {
        Text(window.selectedItem != nil ? String(localized: "Ask About This Note")
             : window.selectedBase.map { String(localized: "Ask About \($0.name)") } ?? String(localized: "Ask About Your Notes"))
            .font(.system(size: 24, weight: .semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
    }
}

/// A few questions to start from, one plain row each: a symbol in gray and
/// the question, a light fill under the pointer.
private struct Suggestions: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession

    var body: some View {
        VStack(spacing: 0) {
            ForEach(suggestions, id: \.question) { symbol, question in
                Row(symbol: symbol, question: question) {
                    chat.draft = question
                    chat.send(in: model, window: window)
                }
            }
        }
    }

    private struct Row: View {
        let symbol: String
        let question: String
        let ask: () -> Void
        @State private var isHovered = false

        var body: some View {
            Button(action: ask) {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(width: 16)
                    Text(question)
                        .font(.system(size: 13))
                        .foregroundStyle(isHovered ? Color.primary : Theme.secondaryText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: 8, style: .continuous))
                .contentShape(.rect)
                .onHover { isHovered = $0 }
            }
            .buttonStyle(.plain)
        }
    }

    private var suggestions: [(symbol: String, question: String)] {
        if window.selectedItem != nil {
            return [
                ("text.alignleft", String(localized: "Summarize this note")),
                ("square.on.square", String(localized: "Which notes are like this one?")),
            ]
        }
        if let base = window.selectedBase {
            return [
                ("text.alignleft", String(localized: "Summarize \(base.name)")),
                ("magnifyingglass", String(localized: "Which notes are missing a value?")),
                ("tag", String(localized: "Add a field to sort these notes")),
            ]
        }
        return [
            ("calendar", String(localized: "What did I write about this week?")),
            ("clock", String(localized: "Find notes I haven't touched in a month")),
        ]
    }
}

/// With no model set, the way to Settings › AI.
private struct ConnectModel: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 4) {
            Text("Connect a Model to Start")
                .font(.system(size: 15, weight: .semibold))
            Text("Your Claude or ChatGPT account, an API key, or a server such as Ollama.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
            Button(String(localized: "Open AI Settings")) {
                SettingsRoute.shared.pane = .ai
                openSettings()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .accentTint()
            .padding(.top, 14)
        }
        .padding(.horizontal, 24)
    }
}

/// Rows parted by hairlines, in a rounded box: the grouped list
/// of System Settings.
private struct GroupedList<Row: View>: View {
    let count: Int
    @ViewBuilder let row: (Int) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { index in
                if index > 0 {
                    Rectangle().fill(Theme.border).frame(height: 0.5)
                }
                row(index)
            }
        }
        .font(.system(size: 13))
        .background(Theme.inset, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 0.5))
    }
}

// MARK: Messages

private struct ChatMessages: View {
    let chat: ChatSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    let shown = Self.shown(chat.conversation.messages, decisions: chat.decisions)
                    ForEach(shown.rows, id: \.message.id) { row in
                        MessageView(message: row.message, steps: row.steps, decision: chat.decisions[row.message.id])
                    }
                    if !shown.trailingSteps.isEmpty && chat.liveSteps.isEmpty {
                        StepsLine(lines: shown.trailingSteps)
                    }
                    if chat.isRunning {
                        if !chat.liveSteps.isEmpty {
                            StepsLine(lines: chat.liveSteps)
                        }
                        if !chat.streaming.isEmpty {
                            ChatText(text: chat.streaming)
                        }
                        if let waiting = chat.waiting {
                            Thinking(line: waiting)
                        } else if chat.streaming.isEmpty && chat.pending.isEmpty {
                            Thinking()
                        }
                    }
                    if !chat.pending.isEmpty {
                        ChangeCard(changes: chat.pending, decide: chat.decide)
                    }
                    if let edits = chat.agentEdits {
                        AgentEditsCard(edits: edits, decide: chat.decide)
                    }
                    if let error = chat.error {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Color.clear.frame(height: 1).id(ChatMessages.bottom)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.conversation.messages.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
            .onChange(of: chat.pending.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
        }
    }

    private static let bottom = "bottom"

    /// The messages as shown: the questions with text, and the answers
    /// with text or a decision, each with the steps taken since the last
    /// one shown, in one line. The answers that only called tools, and the
    /// tools' results, show only in those steps.
    static func shown(_ messages: [ChatMessage], decisions: [ChatMessage.ID: Bool])
        -> (rows: [(message: ChatMessage, steps: [String])], trailingSteps: [String]) {
        var rows: [(message: ChatMessage, steps: [String])] = []
        var steps: [String] = []
        for message in messages {
            switch message.role {
            case .user:
                guard !message.text.isEmpty else { continue }
                if !steps.isEmpty, let last = rows.indices.last {
                    rows[last].steps += steps
                }
                steps = []
                rows.append((message, []))
            case .assistant:
                steps += message.steps ?? message.toolCalls.map(StepsLine.line(for:))
                guard !message.text.isEmpty || decisions[message.id] != nil else { continue }
                rows.append((message, steps))
                steps = []
            }
        }
        return (rows, steps)
    }
}

/// One message: a question in its gray bubble on the right; an answer in
/// plain text, after one small line saying what it looked at.
private struct MessageView: View {
    let message: ChatMessage
    let steps: [String]
    let decision: Bool?

    var body: some View {
        switch message.role {
        case .user:
            let text = message.text
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 13.5))
                    .lineSpacing(1)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.fill, in: .rect(cornerRadius: 16, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 40)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if !steps.isEmpty {
                    StepsLine(lines: steps)
                }
                if !message.text.isEmpty {
                    ChatText(text: message.text)
                }
                if let decision {
                    Text(decision ? String(localized: "Changes applied.") : String(localized: "Changes discarded."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
    }
}

/// An answer's text: its Markdown, with `[[Title]]` a link in the accent,
/// underlined, that opens the note.
private struct ChatText: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        Text(Self.rendered(text))
            .font(.system(size: 13.5))
            .lineSpacing(2.5)
            .textSelection(.enabled)
            .tint(Theme.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == Self.noteScheme else { return .systemAction }
                openNote(titled: String(url.path(percentEncoded: false).dropFirst()))
                return .handled
            })
    }

    private static let noteScheme = "agate-note"

    static func rendered(_ text: String) -> AttributedString {
        // [[Title]] or [[Title|shown]] becomes a link to the note.
        let linked = text.replacing(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/) { match in
            let title = String(match.output.1)
            let shown = match.output.2.map(String.init) ?? title
            let path = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
            return "[\(shown)](\(noteScheme):///\(path))"
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var rendered = (try? AttributedString(markdown: linked, options: options)) ?? AttributedString(text)
        for run in rendered.runs where run.link != nil {
            rendered[run.range][AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] =
                Text.LineStyle(pattern: .solid, color: Theme.tertiaryText)
        }
        return rendered
    }

    private func openNote(titled title: String) {
        guard let store = model.store, let index = model.index, !title.isEmpty else { return }
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                try? index.item(titled: title, in: store)
            }.value
            if let found { model.open(found) }
        }
    }
}

/// What the AI looked at to answer, in one small line, unfolded by a click.
private struct StepsLine: View {
    let lines: [String]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                withAnimation(Theme.quick) { isOpen.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(summary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isOpen {
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .lineLimit(1)
                        .padding(.leading, 10)
                }
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.tertiaryText)
    }

    private var summary: String {
        lines.count == 1 ? lines[0] : String(localized: "\(lines.count) steps")
    }

    static func line(for call: ChatToolCall) -> String {
        let title = AgateTools.definition(named: call.name)?.title ?? call.name
        let subject = call.arguments["path"]?.string ?? call.arguments["base"]?.string ?? call.arguments["query"]?.string
        return subject.map { "\(title) · \($0)" } ?? title
    }
}

/// While the answer has not started, or is held up.
private struct Thinking: View {
    var line = String(localized: "Thinking…")

    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.mini)
            Text(line)
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.tertiaryText)
    }
}

// MARK: Changes

/// The changes the AI asks to make, in a grouped list, one row for each
/// value: its note, what it was, what it becomes. Then Discard and Apply.
/// Nothing is written before Apply.
private struct ChangeCard: View {
    let changes: [ProposedChange]
    let decide: (Bool) -> Void

    var body: some View {
        let rows = ChangeLine.rows(of: changes)
        VStack(alignment: .trailing, spacing: 8) {
            GroupedList(count: rows.count) { index in
                rows[index]
            }
            DecisionButtons(apply: String(localized: "Apply"), decide: decide)
        }
    }
}

/// The files Claude Code or Codex wants to change, which it may not
/// without the person: Allow runs it again, able to write.
private struct AgentEditsCard: View {
    let edits: AgentEdits
    let decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Text(String(localized: "\(edits.tool.name) wants to change:"))
                .font(.system(size: 13.5))
                .frame(maxWidth: .infinity, alignment: .leading)
            GroupedList(count: edits.files.count) { index in
                Text(((edits.files[index] as NSString).lastPathComponent as NSString).deletingPathExtension)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
            }
            DecisionButtons(apply: String(localized: "Allow Changes"), decide: decide)
        }
    }
}

private struct DecisionButtons: View {
    let apply: String
    let decide: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(String(localized: "Discard")) { decide(false) }
                .buttonStyle(.bordered)
            Button(apply) { decide(true) }
                .buttonStyle(.borderedProminent)
                .accentTint()
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }
}

/// One row of a change: the note on the left; on the right the field when
/// the changes touch more than one, what it was struck through, and what
/// it becomes.
private struct ChangeLine: View {
    let subject: String
    let field: String?
    let old: String?
    let new: String?
    let note: String?

    var body: some View {
        HStack(spacing: 5) {
            Text(subject)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note).foregroundStyle(Theme.tertiaryText).lineLimit(1)
            }
            if let field {
                Text(field).foregroundStyle(Theme.tertiaryText).lineLimit(1)
            }
            if let old {
                Text(old).strikethrough().foregroundStyle(Theme.tertiaryText).lineLimit(1)
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            if note == nil {
                Text(new ?? String(localized: "Removed"))
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    static func rows(of changes: [ProposedChange]) -> [ChangeLine] {
        let fields = Set(changes.flatMap { $0.values.map(\.field) })
        return changes.flatMap { change -> [ChangeLine] in
            let values = change.values
            if values.isEmpty {
                return [ChangeLine(subject: change.subject, field: nil, old: nil, new: nil,
                                   note: change.changesText ? String(localized: "Changes its text") : change.definition.title)]
            }
            return values.map { value in
                ChangeLine(subject: change.subject,
                           field: fields.count > 1 ? FieldDefinition.name(forKey: value.field) : nil,
                           old: value.old, new: value.new, note: nil)
            }
        }
    }
}

// MARK: Composer

/// Where the question is written: the text and Send, or Stop while the
/// answer comes, in one rounded field. What the AI reads is in its
/// placeholder; that and the model are set from the header's menu.
private struct ChatComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Bindable var chat: ChatSession
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(alignment: .bottom, spacing: 8) {
            TextField(placeholder, text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .lineLimit(1...8)
                .focused($isFocused)
                .onSubmit(send)
                .frame(minHeight: 26)
            if chat.isRunning {
                SendButton(symbol: "stop.fill", help: String(localized: "Stop"), isEnabled: true, action: chat.stop)
            } else {
                SendButton(symbol: "arrow.up", help: String(localized: "Send"),
                           isEnabled: AISettings.shared.isReady && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           action: send)
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .background(Theme.inset, in: shape)
        .overlay(shape.strokeBorder(Theme.border, lineWidth: 0.5))
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { isFocused = true }
    }

    /// What the AI reads with the question.
    private var placeholder: String {
        guard chat.attachesContext else { return String(localized: "Ask anything") }
        if window.selectedItem != nil { return String(localized: "Ask about this note") }
        return window.selectedBase.map { String(localized: "Ask about \($0.name)") } ?? String(localized: "Ask anything")
    }

    private func send() {
        chat.send(in: model, window: window)
    }
}

/// Send, an arrow on the accent, gray while there is nothing to send;
/// Stop in its place while the answer comes.
private struct SendButton: View {
    let symbol: String
    let help: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isEnabled ? Theme.onAccent : .white)
                .frame(width: 26, height: 26)
                .background(isEnabled ? Theme.accent : Theme.tertiaryText, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(help)
        .accessibilityLabel(help)
    }
}
