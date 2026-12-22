import Foundation

/// One conversation of Agate's chat, as it is kept and shown: what the
/// person asked, what the AI answered, and the tools it called on the way.
///
/// It is the same whatever answers: each provider's wire format
/// (`AnthropicWire`, `OpenAIWire`) is made from it and read back into it.
public struct ChatConversation: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var title: String
    public var created: Date
    public var updated: Date
    /// The model that answered last, to pick it again when the
    /// conversation is opened.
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
        let first = messages.first { $0.role == .user }?.text ?? ""
        let line = first.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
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
    /// The answer as Anthropic sent it, its thinking blocks and their
    /// signatures included, to send back unchanged: the API checks that a
    /// conversation's past turns are the ones it wrote. Nil for any other
    /// provider, and for what the person wrote.
    public var native: ToolValue?
    /// What the person was looking at as they asked, said to the AI
    /// before the question and not shown in the chat: "the base Reads, in
    /// its Table view".
    public var context: String?
    /// What a command-line agent did on the way to the answer, one line
    /// each: shown, never sent back, as the agent keeps it itself.
    public var steps: [String]?

    public init(id: UUID = UUID(), role: Role, blocks: [ChatBlock], native: ToolValue? = nil, context: String? = nil, steps: [String]? = nil) {
        self.id = id
        self.role = role
        self.blocks = blocks
        self.native = native
        self.context = context
        self.steps = steps
    }

    /// Its text, the tools aside.
    public var text: String {
        blocks.compactMap { if case .text(let text) = $0 { text } else { nil } }.joined(separator: "\n\n")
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
