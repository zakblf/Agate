import Foundation

/// One conversation of Agate's chat, as it is kept and shown: what the
/// person asked, what the AI answered, and the tools it called on the way.
///
/// It is the same whatever answers: each provider's wire format
/// (`ChatWire`) is made from it and read back into it.
public struct ChatConversation: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var title: String
    public var created: Date
    public var updated: Date
    /// The model that answered last, named in the note the chat is saved
    /// as.
    public var model: ChatModelRef?
    public var messages: [ChatMessage]
    /// When a command-line agent answers (Claude Code, Codex), which keeps
    /// the conversation itself: the agent, a colon, then its session's id.
    public var agentSession: String?

    public init(id: UUID = UUID(), title: String = "", created: Date = Date(), model: ChatModelRef? = nil, messages: [ChatMessage] = []) {
        self.id = id
        self.title = title
        self.created = created
        self.updated = created
        self.model = model
        self.messages = messages
    }

    /// The title, or the start of the first question while there is none.
    public var displayTitle: String {
        if !title.isEmpty { return title }
        let line = (messages.first { $0.role == .user }?.plainText ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }
}

/// A model of a provider: which provider, then the model's id there.
public struct ChatModelRef: Codable, Sendable, Hashable {
    public var provider: String
    public var model: String

    public init(provider: String, model: String) {
        self.provider = provider
        self.model = model
    }
}

public struct ChatMessage: Codable, Sendable, Identifiable, Hashable {
    public enum Role: String, Codable, Sendable {
        case user, assistant
    }

    public var id: UUID
    public var role: Role
    public var blocks: [ChatBlock]
    /// The answer as the API sent it, its thinking included, to send back
    /// unchanged: Anthropic checks that a conversation's past turns are the
    /// ones it wrote, and OpenAI goes on from its reasoning. Nil for the
    /// others, and for what the person wrote.
    private var native: ToolValue?
    /// The API `native` is for: another can't read it.
    private var nativeFormat: ChatProvider.Format?
    /// What the person was looking at as they asked, said to the AI
    /// before the question and not shown in the chat: "the base Reads, in
    /// its Table view".
    public var context: String?
    /// What a command-line agent did on the way to the answer, one line
    /// each: shown, never sent back, as the agent keeps it itself.
    public var steps: [String]?
    /// The bases and notes the question names with “@”.
    public var mentions: [ChatMention]?

    public init(id: UUID = UUID(), role: Role, blocks: [ChatBlock], context: String? = nil,
                steps: [String]? = nil, mentions: [ChatMention]? = nil) {
        self.id = id
        self.role = role
        self.blocks = blocks
        self.context = context
        self.steps = steps
        self.mentions = mentions
    }

    /// The answer as the API of `format` sent it, if it did.
    func native(for format: ChatProvider.Format) -> ToolValue? {
        nativeFormat == format ? native : nil
    }

    mutating func setNative(_ value: ToolValue, for format: ChatProvider.Format) {
        native = value
        nativeFormat = format
    }

    /// Its text, the tools aside.
    public var text: String {
        blocks.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n\n")
    }

    /// Its text, after what the person was looking at.
    var textWithContext: String {
        guard let context, !context.isEmpty else { return text }
        return "<context>\(context)</context>\n\n" + text
    }

    /// Its text for a title: without the “@” of what it names, nor what it
    /// begins with, said by where the chat was.
    public var plainText: String {
        let text = text
        let plain = NSMutableString(string: text)
        for (_, range) in ChatMention.ranges(of: mentions ?? [], in: text).reversed() {
            if range.location == 0, range.length < plain.length {
                plain.deleteCharacters(in: range)
            } else {
                plain.deleteCharacters(in: NSRange(location: range.location, length: 1))
            }
        }
        return (plain as String).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var toolCalls: [ChatToolCall] {
        blocks.compactMap { if case .toolCall(let call) = $0 { call } else { nil } }
    }

    public var toolResults: [ChatToolResult] {
        blocks.compactMap { if case .toolResult(let result) = $0 { result } else { nil } }
    }
}

public enum ChatBlock: Codable, Sendable, Hashable {
    case text(String)
    case toolCall(ChatToolCall)
    /// What a tool gave back, in the message after the call: the person's,
    /// as the providers want it.
    case toolResult(ChatToolResult)
}

public struct ChatToolCall: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var arguments: ToolValue

    public init(id: String, name: String, arguments: ToolValue) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct ChatToolResult: Codable, Sendable, Hashable {
    public var callID: String
    /// The result's JSON, or what went wrong.
    public var content: String
    public var isError: Bool

    public init(callID: String, content: String, isError: Bool = false) {
        self.callID = callID
        self.content = content
        self.isError = isError
    }
}
