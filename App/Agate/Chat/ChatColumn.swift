import SwiftUI
import VaultKit

/// The chat, in its column on the right of the window (⌘J): what was asked
/// and answered, the changes waiting for the person, and where to write.
/// It reads what the window shows, so a question can be about “this view”.
struct ChatColumn: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @State private var dragStart: CGFloat?

    var body: some View {
        let chat = window.chat
        VStack(spacing: 0) {
            ChatHeader(chat: chat)
            if chat.isEmpty && !chat.isRunning {
                ChatEmptyState(chat: chat)
            } else {
                ChatMessages(chat: chat)
            }
            ChatComposer(chat: chat)
        }
        .frame(width: window.chatWidth)
        .frame(maxHeight: .infinity)
        .background(Theme.page)
        .overlay(alignment: .leading) {
            Divider()
                .overlay {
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
                }
        }
        .task { await AISettings.shared.loadModels() }
    }
}

// MARK: Header

/// The chat's name, then New Chat, the chats kept, its menu, and the close
/// button.
private struct ChatHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    let chat: ChatSession

    var body: some View {
        HStack(spacing: 4) {
            Text(chat.isEmpty ? String(localized: "New Chat") : chat.conversation.displayTitle)
                .font(Theme.bodySemibold)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ChatIconButton(symbol: "square.and.pencil", help: String(localized: "New Chat")) {
                chat.startNew()
            }
            .disabled(chat.isEmpty)
            Menu {
                let chats = model.chats?.conversations ?? []
                if chats.isEmpty {
                    Text("No Chats Yet")
                }
                ForEach(chats.prefix(20)) { conversation in
                    Button(conversation.displayTitle) { chat.open(conversation) }
                }
            } label: {
                ChatIconLabel(symbol: "clock")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "Chats"))
            Menu {
                Button(String(localized: "Save as Note")) { chat.saveAsNote(in: model) }
                    .disabled(chat.isEmpty || chat.isRunning)
                Divider()
                Button(String(localized: "Delete Chat"), role: .destructive) {
                    model.chats?.delete(chat.conversation.id)
                    chat.startNew()
                }
                .disabled(chat.isEmpty)
            } label: {
                ChatIconLabel(symbol: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "More"))
            ChatIconButton(symbol: "xmark", help: String(localized: "Hide Chat")) {
                window.isChatVisible = false
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: Theme.barHeight + 12)
    }
}

/// A header button: its symbol alone, lighter until the pointer is over it.
private struct ChatIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ChatIconLabel(symbol: symbol)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct ChatIconLabel: View {
    let symbol: String
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .frame(width: 26, height: 26)
            .background(isHovered && isEnabled ? Theme.hover : .clear, in: .rect(cornerRadius: Theme.controlRadius, style: .continuous))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.3)
            .onHover { isHovered = $0 }
    }
}

// MARK: Empty

/// Before the first question: what to do first when no model is set, else
/// a few questions to start from.
private struct ChatEmptyState: View {
    @Environment(WindowModel.self) private var window
    @Environment(\.openSettings) private var openSettings
    let chat: ChatSession

    var body: some View {
        let settings = AISettings.shared
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.secondaryText)
            if settings.isReady {
                Text("Ask About Your Notes")
                    .font(Theme.title)
                VStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            chat.draft = suggestion
                        } label: {
                            Text(suggestion)
                                .font(Theme.small)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(TileStyle(cornerRadius: Theme.controlRadius + 2))
                    }
                }
                .padding(.horizontal, 24)
            } else {
                Text("Add a Provider to Start")
                    .font(Theme.title)
                Text("Turn on Claude Code or Codex, paste a key from Anthropic, OpenAI, Google, Mistral or OpenRouter, or connect Ollama on this Mac.")
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button(String(localized: "Open AI Settings")) {
                    SettingsRoute.shared.pane = .ai
                    openSettings()
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .accentTint()
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var suggestions: [String] {
        if let item = window.selectedItem {
            return [
                String(localized: "Summarize “\(item.title)”"),
                String(localized: "Which notes are like this one?"),
            ]
        }
        if let base = window.selectedBase {
            return [
                String(localized: "Summarize what is in “\(base.name)”"),
                String(localized: "Which notes here are missing a value?"),
                String(localized: "Add a field that would help sort these notes"),
            ]
        }
        return [
            String(localized: "What did I write about this week?"),
            String(localized: "Find notes I haven't touched in a month"),
        ]
    }
}

// MARK: Messages

private struct ChatMessages: View {
    let chat: ChatSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(chat.conversation.messages) { message in
                        MessageView(message: message, decision: chat.decisions[message.id])
                    }
                    if chat.isRunning {
                        if !chat.streaming.isEmpty {
                            ChatText(text: chat.streaming)
                        }
                        if !chat.liveSteps.isEmpty {
                            StepsLine(lines: chat.liveSteps)
                        }
                        if chat.streaming.isEmpty && chat.pending.isEmpty { Thinking() }
                    }
                    if !chat.pending.isEmpty {
                        ChangeCard(changes: chat.pending, decide: chat.decide)
                    }
                    if let edits = chat.agentEdits {
                        AgentEditsCard(edits: edits, decide: chat.decide)
                    }
                    if let error = chat.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Color.clear.frame(height: 1).id(ChatMessages.bottom)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.conversation.messages.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
            .onChange(of: chat.pending.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
        }
    }

    private static let bottom = "bottom"
}

/// One message: a question in its gray bubble on the right, an answer in
/// plain text, the tools it used folded in one line.
private struct MessageView: View {
    let message: ChatMessage
    let decision: Bool?

    var body: some View {
        switch message.role {
        case .user:
            let text = message.text
            if !text.isEmpty {
                Text(text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.fill, in: .rect(cornerRadius: Theme.blockRadius, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 40)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 8) {
                if !message.text.isEmpty {
                    ChatText(text: message.text)
                }
                let steps = message.steps ?? message.toolCalls.map(StepsLine.line(for:))
                if !steps.isEmpty {
                    StepsLine(lines: steps)
                }
                if let decision {
                    Label(decision ? String(localized: "Changes applied") : String(localized: "Changes discarded"),
                          systemImage: decision ? "checkmark" : "arrow.uturn.backward")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }
}

/// An answer's text: its Markdown, with `[[Title]]` opening the note.
private struct ChatText: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        Text(Self.rendered(text))
            .textSelection(.enabled)
            .lineSpacing(2)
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
        return (try? AttributedString(markdown: linked, options: options)) ?? AttributedString(text)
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

/// What the AI did to answer, in one line, unfolded by a click.
private struct StepsLine: View {
    let lines: [String]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(Theme.quick) { isOpen.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle")
                    Text(summary)
                    Image(systemName: "chevron.right")
                        .font(Theme.glyph)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isOpen {
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(Theme.small)
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .padding(.leading, 18)
                }
            }
        }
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

/// The dots while the answer has not started.
private struct Thinking: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
                .controlSize(.small)
            Text("Thinking…")
                .font(Theme.small)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

// MARK: Changes

/// The changes the AI asks to make, each as its note and what moves, then
/// Discard and Apply. Nothing is written before Apply.
private struct ChangeCard: View {
    let changes: [ProposedChange]
    let decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(changes.count == 1 ? String(localized: "1 Change to Review") : String(localized: "\(changes.count) Changes to Review"))
                .font(Theme.sectionTitle)
                .foregroundStyle(Theme.secondaryText)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(changes) { change in
                    ChangeRow(change: change)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Discard")) { decide(false) }
                    .buttonStyle(.bordered)
                Button(changes.count == 1 ? String(localized: "Apply") : String(localized: "Apply \(changes.count) Changes")) { decide(true) }
                    .buttonStyle(.borderedProminent)
                    .accentTint()
            }
            .buttonBorderShape(.capsule)
        }
        .padding(14)
        .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// The files Claude Code or Codex wants to change, which it may not
/// without the person: Allow runs it again, able to write.
private struct AgentEditsCard: View {
    let edits: AgentEdits
    let decide: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "\(edits.tool.name) Wants to Change"))
                .font(Theme.sectionTitle)
                .foregroundStyle(Theme.secondaryText)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(edits.files, id: \.self) { file in
                    Label(((file as NSString).lastPathComponent as NSString).deletingPathExtension, systemImage: "pencil")
                        .lineLimit(1)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Discard")) { decide(false) }
                    .buttonStyle(.bordered)
                Button(String(localized: "Allow Changes")) { decide(true) }
                    .buttonStyle(.borderedProminent)
                    .accentTint()
            }
            .buttonBorderShape(.capsule)
        }
        .padding(14)
        .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

private struct ChangeRow: View {
    let change: ProposedChange

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: change.definition.isDestructive ? "trash" : "pencil")
                    .foregroundStyle(Theme.secondaryText)
                Text(change.subject)
                    .font(Theme.bodyMedium)
                    .lineLimit(1)
            }
            let values = change.values
            if values.isEmpty || change.changesText {
                Text(change.changesText && !values.isEmpty ? String(localized: "Changes its text too") : change.definition.title)
                    .font(Theme.small)
                    .foregroundStyle(Theme.secondaryText)
            }
            if !values.isEmpty {
                ForEach(values, id: \.field) { value in
                    HStack(spacing: 4) {
                        Text(value.field)
                            .foregroundStyle(Theme.secondaryText)
                        if let old = value.old {
                            Text(old).strikethrough().foregroundStyle(Theme.tertiaryText)
                            Image(systemName: "arrow.right").font(Theme.glyph).foregroundStyle(Theme.tertiaryText)
                        }
                        Text(value.new ?? String(localized: "Removed"))
                    }
                    .font(Theme.small)
                    .lineLimit(1)
                }
            }
        }
    }
}

// MARK: Composer

/// Where the question is written: what the window shows, joined to it in a
/// chip that can be taken off; the text; the model; and send, or stop
/// while the answer comes.
private struct ChatComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowModel.self) private var window
    @Bindable var chat: ChatSession
    @FocusState private var isFocused: Bool

    var body: some View {
        let settings = AISettings.shared
        VStack(alignment: .leading, spacing: 8) {
            if let label = ChatSession.label(of: window) {
                ContextChip(label: label, isOn: $chat.attachesContext)
            }
            TextField(String(localized: "Ask anything, or ask for a change…"), text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...8)
                .focused($isFocused)
                .onSubmit(send)
            HStack(spacing: 8) {
                ModelPicker()
                Spacer()
                if chat.isRunning {
                    SendButton(symbol: "stop.fill", help: String(localized: "Stop"), isEnabled: true, action: chat.stop)
                } else {
                    SendButton(symbol: "arrow.up", help: String(localized: "Send"),
                                isEnabled: settings.isReady && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                action: send)
                }
            }
        }
        .padding(12)
        .background(Theme.fill, in: .rect(cornerRadius: Theme.blockRadius, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onAppear { isFocused = true }
    }

    private func send() {
        chat.send(in: model, window: window)
    }
}

/// What the window shows, sent with the question while it is on.
private struct ContextChip: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn ? "eye" : "eye.slash")
                Text(label)
                    .lineLimit(1)
                    .strikethrough(!isOn)
            }
            .font(Theme.small)
            .foregroundStyle(isOn ? Color.primary : Theme.tertiaryText)
            .padding(.horizontal, 8)
            .frame(height: Theme.smallControlHeight)
            .background(Theme.page, in: .capsule)
        }
        .buttonStyle(.plain)
        .help(isOn ? String(localized: "The AI reads what this window shows. Click to leave it out.")
                   : String(localized: "Click to let the AI read what this window shows."))
    }
}

/// The model the chat answers with, by provider.
private struct ModelPicker: View {
    var body: some View {
        let settings = AISettings.shared
        Menu {
            ForEach(settings.agents) { agent in
                Section(agent.name) {
                    ForEach(agent.models, id: \.id) { info in
                        let ref = ChatModelRef(provider: agent.id, model: info.id)
                        Toggle(info.name, isOn: Binding(
                            get: { settings.model == ref },
                            set: { if $0 { settings.model = ref } }))
                    }
                }
            }
            ForEach(settings.providers) { provider in
                Section(provider.name) {
                    if let error = settings.modelErrors[provider.id] {
                        Text(error)
                    }
                    ForEach(settings.models[provider.id] ?? [], id: \.id) { info in
                        let ref = ChatModelRef(provider: provider.id, model: info.id)
                        Toggle(info.name, isOn: Binding(
                            get: { settings.model == ref },
                            set: { if $0 { settings.model = ref } }))
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(settings.modelName ?? String(localized: "Pick a Model"))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(Theme.glyph)
            }
            .font(Theme.small)
            .foregroundStyle(Theme.secondaryText)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(settings.providers.isEmpty && settings.agents.isEmpty)
    }
}

/// Send, a white arrow on the accent, gray while there is nothing to
/// send; Stop in its place while the answer comes.
private struct SendButton: View {
    let symbol: String
    let help: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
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
