import Foundation

/// Agate's chat at work: it asks the model, runs the tools the model
/// calls, and asks again with their results, until the model has answered.
///
/// The tools that read run at once. Those that change the vault first run
/// with `dry_run`, and the person sees what they would do and applies or
/// discards it, unless they turned that off; moving a note to the Trash
/// always asks.
public struct ChatAgent: Sendable {
    public var client: ChatClient
    public var model: String
    public var effort: String?
    public var tools: AgateTools
    public var asksBeforeChanging: Bool
    /// The most requests one question makes, should a model go round and
    /// round.
    public var maxSteps = 40

    public init(client: ChatClient, model: String, effort: String? = nil, tools: AgateTools, asksBeforeChanging: Bool = true) {
        self.client = client
        self.model = model
        self.effort = effort
        self.tools = tools
        self.asksBeforeChanging = asksBeforeChanging
    }

    public enum Update: Sendable {
        /// More of the answer being written.
        case text(String)
        /// A whole message, to add to the conversation: an answer, or the
        /// results of the tools it called.
        case message(ChatMessage)
    }

    /// What the model is told of Agate, before the conversation.
    public static let system = """
        You are the assistant inside Agate, a notes app. You work on the person's vault through \
        Agate's tools. \(MCPServer.instructions)

        How to work:
        - Look before you answer: the vault's bases, fields and views tell you what the notes hold. \
        When the person speaks of "this", the context tells you what they are looking at.
        - Changes are shown to the person before they are made, unless they turned that off: call \
        the tools that change notes directly, without dry_run, and they decide. When they decline \
        one, don't try it again unless they ask.
        - Answer in the person's language, briefly, in Markdown. Name notes as [[Title]] so they \
        can open them.
        """

    /// Answers the last question of `conversation`. Each message made on
    /// the way is given to `update` as it is ready; `approve` is asked
    /// about the changes to make, and says whether to make them.
    public func respond(
        to conversation: [ChatMessage],
        update: @escaping @Sendable (Update) async -> Void,
        approve: @escaping @Sendable ([ProposedChange]) async -> Bool
    ) async throws {
        var messages = conversation
        for _ in 0..<maxSteps {
            try Task.checkCancellation()
            let request = ChatRequest(model: model, effort: effort, system: Self.system, messages: messages, tools: AgateTools.definitions)
            var answer: (message: ChatMessage, stop: ChatStop)?
            for try await event in client.stream(request) {
                switch event {
                case .text(let text): await update(.text(text))
                case .finished(let message, let stop): answer = (message, stop)
                }
            }
            guard let answer else { throw ChatError.badResponse("The answer ended before it began.") }
            messages.append(answer.message)
            await update(.message(answer.message))

            let calls = answer.message.toolCalls
            guard !calls.isEmpty else {
                if case .refusal(let reason) = answer.stop, answer.message.text.isEmpty {
                    throw ChatError.service(status: 0, message: reason ?? "The model declined to answer.")
                }
                return
            }
            // Calls cut off, or in an answer the model did not finish,
            // don't run; each still gets a result, as the APIs want.
            let results: [ChatToolResult]
            if answer.stop == .toolUse {
                results = await run(calls, approve: approve)
            } else {
                results = calls.map {
                    ChatToolResult(callID: $0.id, content: "The answer was cut off before this call was complete. Nothing ran.", isError: true)
                }
            }
            let message = ChatMessage(role: .user, blocks: results.map(ChatBlock.toolResult))
            messages.append(message)
            await update(.message(message))
            guard answer.stop == .toolUse else { return }
        }
        throw ChatError.badResponse("The model kept calling tools without answering, so Agate stopped it.")
    }

    /// Runs the calls of one answer, the changes once approved, and gives
    /// their results in the calls' order.
    func run(_ calls: [ChatToolCall], approve: @Sendable ([ProposedChange]) async -> Bool) async -> [ChatToolResult] {
        var results: [String: ChatToolResult] = [:]
        var proposed: [ProposedChange] = []
        for call in calls {
            guard let definition = AgateTools.definition(named: call.name) else {
                results[call.id] = perform(call)
                continue
            }
            if definition.isReadOnly || !(asksBeforeChanging || definition.isDestructive) {
                results[call.id] = perform(call)
                continue
            }
            // What the change would do, without doing it: an error now
            // goes back to the model, with nothing to approve.
            guard var arguments = call.arguments.object else {
                results[call.id] = perform(call)
                continue
            }
            arguments["dry_run"] = true
            do {
                let preview = try tools.call(call.name, arguments: .object(arguments))
                proposed.append(ProposedChange(call: call, definition: definition, preview: preview, before: before(call)))
            } catch {
                results[call.id] = ChatToolResult(callID: call.id, content: Self.describe(error), isError: true)
            }
        }
        if !proposed.isEmpty {
            let approved = await approve(proposed)
            for change in proposed {
                results[change.call.id] = approved
                    ? perform(change.call)
                    : ChatToolResult(callID: change.call.id, content: "The person declined this change. Nothing was written.", isError: true)
            }
        }
        return calls.map { results[$0.id] ?? ChatToolResult(callID: $0.id, content: "This call did not run.", isError: true) }
    }

    private func perform(_ call: ChatToolCall) -> ChatToolResult {
        do {
            let value = try tools.call(call.name, arguments: call.arguments)
            return ChatToolResult(callID: call.id, content: value.json())
        } catch {
            return ChatToolResult(callID: call.id, content: Self.describe(error), isError: true)
        }
    }

    /// The note as it is, before a change to its values: to show what
    /// each one was.
    private func before(_ call: ChatToolCall) -> ToolValue? {
        guard call.name == "update_note", let path = call.arguments["path"]?.string else { return nil }
        return try? tools.call("read_note", arguments: ["path": .string(path)])
    }

    static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

/// A change a model asked for, shown to the person before it is made.
public struct ProposedChange: Sendable, Identifiable, Hashable {
    public var id: String { call.id }
    public let call: ChatToolCall
    public let definition: ToolDefinition
    /// What the tool said it would do, run with `dry_run`.
    public let preview: ToolValue
    /// The note before, for a change to a note.
    public let before: ToolValue?

    public init(call: ChatToolCall, definition: ToolDefinition, preview: ToolValue, before: ToolValue? = nil) {
        self.call = call
        self.definition = definition
        self.preview = preview
        self.before = before
    }

    /// The note or base it changes, by name.
    public var subject: String {
        let path = call.arguments["path"]?.string ?? preview["path"]?.string
        if let path {
            let file = path.split(separator: "/").last.map(String.init) ?? path
            return file.hasSuffix(".md") ? String(file.dropLast(3)) : file
        }
        return call.arguments["title"]?.string ?? call.arguments["base"]?.string ?? call.arguments["name"]?.string ?? ""
    }

    /// Each value it sets: the field, what it was, what it becomes. A
    /// value removed becomes nil.
    public var values: [(field: String, old: String?, new: String?)] {
        guard let properties = call.arguments["properties"]?.object else { return [] }
        let old = before?["properties"]?.object ?? [:]
        return properties.keys.sorted().map { key in
            (key, old[key].flatMap(Self.text), Self.text(properties[key] ?? .null))
        }
    }

    /// Whether it changes the note's text.
    public var changesText: Bool {
        call.arguments["body"] != nil || call.arguments["append"] != nil
    }

    static func text(_ value: ToolValue) -> String? {
        switch value {
        case .null: nil
        case .string(let string): string
        case .bool(let bool): bool ? "Yes" : "No"
        case .number(let number): number.rounded() == number && abs(number) < 1e15 ? String(Int64(number)) : String(number)
        case .array(let array): array.compactMap(text).joined(separator: ", ")
        case .object: value.json()
        }
    }
}
