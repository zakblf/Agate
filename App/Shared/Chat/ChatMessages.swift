import SwiftUI
import VaultKit

/// What was asked and answered, then the answer being written and the
/// changes waiting.
struct ChatMessages: View {
    let chat: ChatSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    let shown = Self.shown(chat.conversation.messages, discarded: chat.discarded)
                    ForEach(shown.rows, id: \.message.id) { row in
                        MessageView(message: row.message, steps: row.steps, isDiscarded: chat.discarded.contains(row.message.id))
                    }
                    AnswerInProgress(chat: chat, steps: shown.trailingSteps)
                    if !chat.pending.isEmpty {
                        ChangeCard(changes: chat.pending, decide: chat.decide)
                    }
                    if let edits = chat.agentEdits {
                        AgentEditsCard(edits: edits, decide: chat.decide)
                    }
                    if let changed = chat.changed, !chat.isRunning {
                        ChangedLine(changed: changed, undo: chat.undoChanges)
                    }
                    if let error = chat.error {
                        Text(error)
                            .font(Theme.chatSmall)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Color.clear.frame(height: 1).id(ChatMessages.bottom)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.conversation.messages.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
            .onChange(of: chat.pending.count) { proxy.scrollTo(ChatMessages.bottom, anchor: .bottom) }
        }
    }

    private static let bottom = "bottom"

    /// The messages as shown: the questions with text, and the answers
    /// with text or changes discarded, each with the steps taken since the last
    /// one shown, in one line. The answers that only called tools, and the
    /// tools' results, show only in those steps.
    static func shown(_ messages: [ChatMessage], discarded: Set<ChatMessage.ID>)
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
                guard !message.text.isEmpty || discarded.contains(message.id) else { continue }
                rows.append((message, steps))
                steps = []
            }
        }
        return (rows, steps)
    }
}

/// What comes of the question being answered: on its own, so that each
/// word that comes draws it alone again, not the whole conversation.
private struct AnswerInProgress: View {
    let chat: ChatSession
    /// Taken since the last answer shown.
    let steps: [String]

    var body: some View {
        let lines = chat.liveSteps.isEmpty ? steps : chat.liveSteps
        if !lines.isEmpty {
            StepsLine(lines: lines)
        }
        if chat.isRunning {
            if !chat.streaming.isEmpty {
                ChatText(text: chat.streaming)
            }
            if let waiting = chat.waiting {
                Thinking(line: waiting)
            } else if chat.streaming.isEmpty && chat.pending.isEmpty {
                Thinking()
            }
        }
    }
}

/// One message: a question in its bubble on the right, what it names in the
/// accent; an answer in plain text, after one small line saying what it
/// looked at.
private struct MessageView: View {
    let message: ChatMessage
    let steps: [String]
    let isDiscarded: Bool
    @Environment(ChatHost.self) private var host

    var body: some View {
        switch message.role {
        case .user:
            if !message.text.isEmpty {
                Text(question)
                    .font(Theme.chat)
                    .lineSpacing(1)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(Theme.fill, in: BubbleShape())
                    .contentShape(BubbleShape())
                    // Not selectable: the text's own menu would show.
                    .contextMenu {
                        Button(String(localized: "Keep as Shortcut…"), systemImage: "bookmark") {
                            host.chat.keep(message)
                        }
                        Button(String(localized: "Copy"), systemImage: "doc.on.doc") {
                            #if os(macOS)
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(message.text, forType: .string)
                            #else
                            UIPasteboard.general.string = message.text
                            #endif
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 40)
                    .padding(.trailing, BubbleShape.tail)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 6) {
                if !steps.isEmpty {
                    StepsLine(lines: steps)
                }
                if !message.text.isEmpty {
                    ChatText(text: message.text)
                }
                if isDiscarded {
                    Text("Changes discarded.")
                        .font(Theme.chatSmall)
                        .foregroundStyle(Theme.tertiaryText)
                }
            }
        }
    }

    private var question: AttributedString {
        let text = message.text
        var shown = AttributedString(text)
        for (_, range) in ChatMention.ranges(of: message.mentions ?? [], in: text) {
            guard let range = Range(range, in: text), let place = Range(range, in: shown) else { continue }
            shown[place].foregroundColor = Theme.accent
        }
        return shown
    }
}

/// A bubble with its tail at the bottom right, past its bounds.
private struct BubbleShape: Shape {
    static let tail: CGFloat = 5

    func path(in rect: CGRect) -> Path {
        let radius = min(17, rect.height / 2)
        let bubble = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        var tail = Path()
        tail.move(to: CGPoint(x: rect.maxX, y: rect.maxY - 16))
        tail.addCurve(to: CGPoint(x: rect.maxX + Self.tail, y: rect.maxY),
                      control1: CGPoint(x: rect.maxX, y: rect.maxY - 6),
                      control2: CGPoint(x: rect.maxX + 1.5, y: rect.maxY - 2))
        tail.addCurve(to: CGPoint(x: rect.maxX - 11, y: rect.maxY - 4),
                      control1: CGPoint(x: rect.maxX - 1, y: rect.maxY + 0.8),
                      control2: CGPoint(x: rect.maxX - 7, y: rect.maxY - 1.5))
        tail.closeSubpath()
        return bubble.union(tail)
    }
}

/// An answer's text: its Markdown, with `[[Title]]` a link in the accent,
/// underlined, that opens the note.
private struct ChatText: View {
    @Environment(ChatHost.self) private var host
    let text: String

    var body: some View {
        Text(Self.rendered(text))
            .font(Theme.chat)
            .lineSpacing(2.5)
            .textSelection(.enabled)
            .tint(Theme.accent)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.openURL, OpenURLAction { url in
                // A model may write any link, one that opens a file or an
                // app too: only the web's and a mail's open, as in a note.
                guard url.scheme == Self.noteScheme else { return MarkdownStyler.opensOnClick(url) ? .systemAction : .discarded }
                host.openNote(titled: String(url.path(percentEncoded: false).dropFirst()))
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
}

/// What the AI looked at to answer, in one small line, unfolded by a click or a tap.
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
        .font(Theme.chatSmall)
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
        .font(Theme.chatSmall)
        .foregroundStyle(Theme.tertiaryText)
    }
}

// MARK: Changes

/// The changes the AI asks to make, one row for each value between
/// hairlines: its note, what it was, what it becomes, drawn as the table
/// draws them. Then Discard and Apply. Nothing is written before Apply.
private struct ChangeCard: View {
    let changes: [ProposedChange]
    let decide: (Bool) -> Void

    var body: some View {
        VStack(spacing: 14) {
            HairlineRows(items: ChangeLine.rows(of: changes)) { $0 }
            DecisionButtons(apply: String(localized: "Apply"), decide: decide)
        }
    }
}

/// What the answer changed in the vault, and Undo, until the next question.
private struct ChangedLine: View {
    let changed: ChangedNotes
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(changed.line)
                .foregroundStyle(Theme.tertiaryText)
            if !changed.isUndone {
                Button(String(localized: "Undo"), action: undo)
                    .buttonStyle(.plain)
                    .fontWeight(.medium)
                    .foregroundStyle(Theme.accent)
            }
        }
        .font(Theme.chatSmall)
    }
}

/// The files a command-line agent wants to change, which it may not
/// without the person: Allow runs it again, able to write.
private struct AgentEditsCard: View {
    let edits: AgentEdits
    let decide: (Bool) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(String(localized: "\(edits.agent) wants to change:"))
                .font(Theme.chat)
                .frame(maxWidth: .infinity, alignment: .leading)
            HairlineRows(items: edits.files) { file in
                Text(((file as NSString).lastPathComponent as NSString).deletingPathExtension)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            DecisionButtons(apply: String(localized: "Allow Changes"), decide: decide)
        }
    }
}

/// Rows with a hairline over each and under the last.
private struct HairlineRows<Item, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                line
                row(items[index])
                    .font(Theme.chat)
                    .frame(minHeight: GlassRows.rowHeight)
            }
            line
        }
    }

    private var line: some View {
        Rectangle().fill(Theme.border).frame(height: 0.5)
    }
}

/// Discard and Apply, half the width each.
private struct DecisionButtons: View {
    let apply: String
    let decide: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            button(String(localized: "Discard"), color: .primary, fill: Theme.fill, decision: false)
            button(apply, color: Theme.onAccent, fill: Theme.accent, decision: true)
        }
    }

    private func button(_ title: String, color: Color, fill: Color, decision: Bool) -> some View {
        Button { decide(decision) } label: {
            Text(title)
                .font(Theme.chatControl.weight(.medium))
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .frame(height: GlassRows.rowHeight - 2)
                .background(fill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// One row of a change: the note on the left; on the right the field when
/// the changes touch more than one, what it was, faded, and what it
/// becomes.
private struct ChangeLine: View {
    @Environment(ChatHost.self) private var host
    let subject: String
    let path: String?
    let field: String?
    let showsField: Bool
    let old: String?
    let new: String?
    let note: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(subject)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note).foregroundStyle(Theme.tertiaryText).lineLimit(1)
            }
            if showsField, let field {
                Text(FieldDefinition.name(forKey: field)).foregroundStyle(Theme.tertiaryText).lineLimit(1)
            }
            if let old, !old.isEmpty {
                value(old).opacity(0.55)
                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            if note == nil {
                if let new, !new.isEmpty { value(new) } else { Text("Removed").foregroundStyle(Theme.tertiaryText) }
            }
        }
    }

    /// A choice on its colored pill, as in the table; anything else as text.
    @ViewBuilder
    private func value(_ text: String) -> some View {
        switch type {
        case .select:
            TagChip(tag: text, color: host.tagColor(text))
        case .multiSelect:
            ForEach(text.components(separatedBy: ", "), id: \.self) { TagChip(tag: $0, color: host.tagColor($0)) }
        default:
            Text(text).lineLimit(1)
        }
    }

    private var type: FieldType? {
        guard let field, let path else { return nil }
        return host.config(forItemAt: path)?.field(field)?.type
    }

    static func rows(of changes: [ProposedChange]) -> [ChangeLine] {
        let fields = Set(changes.flatMap { $0.values.map(\.field) })
        return changes.flatMap { change -> [ChangeLine] in
            let path = change.call.arguments["path"]?.string
            let values = change.values
            if values.isEmpty {
                return [ChangeLine(subject: change.subject, path: path, field: nil, showsField: false, old: nil, new: nil,
                                   note: change.changesText ? String(localized: "Changes its text") : change.definition.title)]
            }
            return values.map { value in
                ChangeLine(subject: change.subject, path: path, field: value.field, showsField: fields.count > 1,
                           old: value.old, new: value.new, note: nil)
            }
        }
    }
}
