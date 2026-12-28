import Foundation
import Testing
@testable import VaultKit

/// Agate's chat: each provider's stream read into one answer, the
/// conversation written back in each format, and the agent's turns with
/// the tools, on the vault of books of `AgateToolsTests`.
@Suite(.serialized) struct ChatTests {
    typealias Library = AgateToolsTests.Library

    static let anthropic = ChatProvider.presets[0]
    static let openAI = ChatProvider.presets[1]

    // MARK: The question being written

    static let reads = ChatMention(id: "Reads", name: "Reads", isBase: true)
    static let dune = ChatMention(id: "Reads/Dune.md", name: "Dune", isBase: false)
    static let messiah = ChatMention(id: "Reads/Dune Messiah.md", name: "Dune Messiah", isBase: false)

    @Test func aDraftKnowsWhatItNames() {
        var draft = ChatDraft(mention: Self.reads)
        #expect(draft.text == "@Reads ")
        #expect(!draft.hasQuestion)
        draft.text += "and @du"
        #expect(draft.hasQuestion)
        // The name being typed, then the note put in its place.
        #expect(draft.query(at: 14)?.text == "du")
        #expect(draft.query(at: 6) == nil)
        let caret = draft.insert(Self.messiah, at: NSRange(location: 11, length: 3))
        #expect(draft.text == "@Reads and @Dune Messiah ")
        #expect(caret == 25)
        _ = draft.insert(Self.dune, at: NSRange(location: 25, length: 0))
        #expect(draft.mentions == [Self.reads, Self.messiah, Self.dune])
        // A name changed is no longer one, until it is typed again.
        draft.text = "@Read and @Dune Messiahs"
        #expect(draft.mentions == [Self.dune])
        draft.text = "@Reads"
        #expect(draft.mentions == [Self.reads])
    }

    @Test func backspaceTakesAWholeName() {
        let draft = ChatDraft(text: "Compare @Reads now", mentions: [Self.reads])
        #expect(draft.mentionBehind(14) == NSRange(location: 8, length: 6))
        #expect(draft.mentionBehind(15) == NSRange(location: 8, length: 7))
        #expect(draft.mentionBehind(16) == nil)
        #expect(ChatDraft(text: "me@reads").query(at: 8) == nil)
    }

    @Test func aChatIsTitledWithoutItsMentions() {
        func title(_ text: String) -> String {
            ChatConversation(messages: [ChatMessage(role: .user, blocks: [.text(text)], mentions: [Self.reads])]).displayTitle
        }
        #expect(title("@Reads Which ones are short?") == "Which ones are short?")
        #expect(title("Summarize @Reads") == "Summarize Reads")
        #expect(title("@Reads") == "Reads")
    }

    // MARK: Shortcuts

    @Test func aShortcutAsksAboutWhatIsOpen() {
        let shortcut = ChatShortcut(title: "Compare", question: "Compare @This with @Dune", mentions: [Self.dune])
        let draft = shortcut.draft(about: Self.reads)
        #expect(draft.text == "Compare @Reads with @Dune")
        #expect(draft.mentions == [Self.reads, Self.dune])
        #expect(shortcut.draft.mentions == [.this, Self.dune])
        #expect(shortcut.isAboutThis)
        #expect(!ChatShortcut(question: "What is new?").isAboutThis)
    }

    @Test func aQuestionKeptNamesThis() {
        let kept = ChatShortcut(
            keeping: "@Dune Messiah or @Dune? I liked @Dune Messiah.", mentions: [Self.messiah, Self.dune])
        #expect(kept.question == "@This or @Dune? I liked @This.")
        #expect(kept.mentions == [Self.dune])
        #expect(ChatShortcut(keeping: "What is new?", mentions: []).question == "What is new?")
    }

    @Test func aShortcutFollowsABaseRenamed() throws {
        let shortcut = ChatShortcut(
            question: "Is @Dune in @Reads like @This?", mentions: [Self.dune, Self.reads])
        let followed = shortcut.following { $0 == "Reads" ? "Books" : $0.replacingOccurrences(of: "Reads/", with: "Books/") }
        #expect(followed.question == "Is @Dune in @Books like @This?")
        #expect(followed.mentions.map(\.id) == ["Books/Dune.md", "Books"])
        #expect(try JSONDecoder().decode(ChatShortcut.self, from: JSONEncoder().encode(followed)) == followed)
    }

    @Test func aShortcutFollowsNamesThatSwap() {
        let shortcut = ChatShortcut(question: "@Dune or @Reads?", mentions: [Self.dune, Self.reads])
        let followed = shortcut.following { $0 == "Reads" ? "Dune" : "Dune/Reads.md" }
        #expect(followed.question == "@Reads or @Dune?")
    }

    @Test func aSlashStartsAShortcut() {
        #expect(ChatDraft(text: "/").shortcutQuery(at: 1) == "")
        #expect(ChatDraft(text: "@Reads /sum", mentions: [Self.reads]).shortcutQuery(at: 11) == "sum")
        #expect(ChatDraft(text: "/find mis").shortcutQuery(at: 9) == "find mis")
        #expect(ChatDraft(text: "Yes / no").shortcutQuery(at: 5) == nil)
        #expect(ChatDraft(text: "@Reads ", mentions: [Self.reads]).shortcutQuery(at: 7) == nil)
    }

    // MARK: Anthropic

    @Test func anAnthropicStreamGivesTheTextAndTheCallsAndKeepsTheThinking() throws {
        var reader = AnthropicWire.Reader()
        var texts: [String] = []
        var finished: (ChatMessage, ChatStop)?
        for line in Self.anthropicStream(text: "Let me look.", call: ("toolu_1", "search_notes", #"{"query":"du"#, #"ne"}"#)) {
            guard let data = ServerSentEvents.data(in: line) else { continue }
            for event in try reader.read(data) {
                switch event {
                case .text(let text): texts.append(text)
                case .finished(let message, let stop): finished = (message, stop)
                }
            }
        }
        let (message, stop) = try #require(finished)
        #expect(texts.joined() == "Let me look.")
        #expect(stop == .toolUse)
        #expect(message.text == "Let me look.")
        #expect(message.toolCalls == [ChatToolCall(id: "toolu_1", name: "search_notes", arguments: ["query": "dune"])])
        // The thinking goes back as it came, signature included.
        let native = try #require(message.native(for: .anthropic)?.array)
        #expect(native.first?["type"] == "thinking")
        #expect(native.first?["signature"] == "sig")
        #expect(native.last?["input"] == ["query": "dune"])
    }

    @Test func aToolInputThatIsNotJSONReachesTheToolAsText() throws {
        var reader = AnthropicWire.Reader()
        var message: ChatMessage?
        for line in Self.anthropicStream(text: "", call: ("toolu_1", "read_note", #"{"path": "Books/"#, "")) {
            guard let data = ServerSentEvents.data(in: line) else { continue }
            for case .finished(let answer, _) in try reader.read(data) { message = answer }
        }
        let answer = try #require(message)
        #expect(answer.toolCalls.first?.arguments == .string(#"{"path": "Books/"#))
        // The API gets back an input it can read.
        #expect(answer.native(for: .anthropic)?.array?.last?["input"] == .object([:]))
    }

    @Test func anAnthropicRequestReplaysTheAnswerAndPutsResultsFirst() throws {
        let client = ChatClient(provider: Self.anthropic, key: "sk-ant-test")
        let native: JSONValue = [["type": "thinking", "thinking": "", "signature": "sig"], ["type": "tool_use", "id": "t1", "name": "vault_overview", "input": [:]]]
        var answer = ChatMessage(role: .assistant, blocks: [.toolCall(ChatToolCall(id: "t1", name: "vault_overview", arguments: [:]))])
        answer.setNative(native, for: .anthropic)
        let request = try AnthropicWire.request(ChatRequest(
            model: "claude-opus-5-6", system: "S",
            messages: [
                ChatMessage(role: .user, blocks: [.text("Hi")], context: "the base Books"),
                answer,
                ChatMessage(role: .user, blocks: [.toolResult(ChatToolResult(callID: "t1", content: "{}"))]),
            ],
            tools: [AgateTools.definitions[0]]), client: client)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == AnthropicWire.version)
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == AnthropicWire.fallbackBeta)
        let body = try JSONValue.parse(try #require(request.httpBody))
        #expect(body["fallbacks"] == "default")
        #expect(body["stream"] == true)
        #expect(body["tools"]?.array?.first?["eager_input_streaming"] == true)
        let messages = try #require(body["messages"]?.array)
        #expect(messages[0]["content"]?.array?.first?["text"] == "<context>the base Books</context>")
        #expect(messages[1]["content"] == native)
        #expect(messages[2]["content"]?.array?.first?["type"] == "tool_result")
        #expect(messages[2]["content"]?.array?.first?["tool_use_id"] == "t1")
    }

    @Test func anOlderModelIsSentWithoutFallbacks() throws {
        let request = try AnthropicWire.request(
            ChatRequest(model: "claude-haiku-4-5", system: "", messages: [], tools: []),
            client: ChatClient(provider: Self.anthropic, key: "k"))
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == nil)
        #expect(try JSONValue.parse(try #require(request.httpBody))["fallbacks"] == nil)
    }

    @Test func aProviderWithoutItsKeySaysSo() {
        #expect(throws: ChatError.missingKey("Anthropic")) {
            try AnthropicWire.request(ChatRequest(model: "m", system: "", messages: [], tools: []), client: ChatClient(provider: Self.anthropic, key: " "))
        }
        // A local server needs none.
        #expect(throws: Never.self) {
            try OpenAIWire.request(ChatRequest(model: "m", system: "", messages: [], tools: []), client: ChatClient(provider: .custom(), key: nil))
        }
    }

    // MARK: OpenAI

    @Test func anOpenAIStreamGivesTheTextAndTheCallsInPieces() throws {
        var reader = OpenAIWire.Reader()
        var finished: (ChatMessage, ChatStop)?
        var texts: [String] = []
        let chunks = [
            #"{"choices":[{"delta":{"role":"assistant","content":"Look"}}]}"#,
            #"{"choices":[{"delta":{"content":"ing."}}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_a","type":"function","function":{"name":"read_note","arguments":"{\"pa"}}]}}]}"#,
            #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"th\":\"Books/Dune\"}"}}]}}]}"#,
            #"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#,
            "[DONE]",
        ]
        for chunk in chunks {
            for event in try reader.read(chunk) {
                switch event {
                case .text(let text): texts.append(text)
                case .finished(let message, let stop): finished = (message, stop)
                }
            }
        }
        #expect(try reader.finish().isEmpty)
        let (message, stop) = try #require(finished)
        #expect(texts == ["Look", "ing."])
        #expect(stop == .toolUse)
        #expect(message.toolCalls == [ChatToolCall(id: "call_a", name: "read_note", arguments: ["path": "Books/Dune"])])
    }

    @Test func toolResultsAreMessagesOfTheirOwnForOpenAI() {
        let assistant = ChatMessage(role: .assistant, blocks: [.toolCall(ChatToolCall(id: "c", name: "list_tags", arguments: [:]))])
        let results = ChatMessage(role: .user, blocks: [.toolResult(ChatToolResult(callID: "c", content: "[]"))])
        #expect(OpenAIWire.messages(assistant).first?["tool_calls"]?.array?.first?["function"]?["arguments"] == "{}")
        #expect(OpenAIWire.messages(assistant).first?["content"] == .null)
        #expect(OpenAIWire.messages(results) == [["role": "tool", "tool_call_id": "c", "content": "[]"]])
    }

    @Test func aResponsesStreamGivesTheTextAndTheCallsAndKeepsTheReasoning() throws {
        var reader = OpenAIResponsesWire.Reader()
        let reasoning = #"{"type":"reasoning","id":"rs_1","summary":[],"encrypted_content":"gAAA"}"#
        let call = #"{"type":"function_call","id":"fc_1","call_id":"call_a","name":"read_note","arguments":"{\"path\":\"Books/Dune\"}"}"#
        let events = try [
            #"{"type":"response.created","response":{"status":"in_progress"}}"#,
            #"{"type":"response.output_item.done","output_index":0,"item":\#(reasoning)}"#,
            #"{"type":"response.output_text.delta","output_index":1,"delta":"Look"}"#,
            #"{"type":"response.output_text.delta","output_index":1,"delta":"ing."}"#,
            #"{"type":"response.output_item.done","output_index":1,"item":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Looking."}]}}"#,
            #"{"type":"response.output_item.done","output_index":2,"item":\#(call)}"#,
            #"{"type":"response.completed","response":{"status":"completed"}}"#,
        ].flatMap { try reader.read($0) }
        #expect(try reader.finish().isEmpty)
        #expect(events.compactMap { if case .text(let text) = $0 { text } else { nil } } == ["Look", "ing."])
        guard case .finished(let message, let stop)? = events.last else {
            Issue.record("The answer did not finish")
            return
        }
        #expect(stop == .toolUse)
        #expect(message.text == "Looking.")
        #expect(message.toolCalls == [ChatToolCall(id: "call_a", name: "read_note", arguments: ["path": "Books/Dune"])])
        // It goes back as it came to OpenAI, and by its blocks to another.
        #expect(OpenAIResponsesWire.items(message).first?["encrypted_content"] == "gAAA")
        #expect(OpenAIResponsesWire.items(message).count == 3)
        #expect(AnthropicWire.message(message)["content"]?.array?.compactMap { $0["type"]?.string } == ["text", "tool_use"])
    }

    @Test func anAnswerOpenAIStopsSaysWhy() throws {
        var failed = OpenAIResponsesWire.Reader()
        #expect(throws: ChatError.service(status: 0, message: "Too many requests")) {
            try failed.read(#"{"type":"response.failed","response":{"error":{"code":"rate_limit_exceeded","message":"Too many requests"}}}"#)
        }
        #expect(throws: ChatError.service(status: 0, message: "Down")) { try failed.read(#"{"type":"error","code":"server_error","message":"Down"}"#) }
        #expect(throws: ChatError.self) { try failed.finish() }

        var cut = OpenAIResponsesWire.Reader()
        _ = try cut.read(#"{"type":"response.output_item.done","item":{"type":"reasoning","encrypted_content":"g"}}"#)
        let events = try cut.read(#"{"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}"#)
        guard case .finished(let message, let stop)? = events.last else {
            Issue.record("The answer did not finish")
            return
        }
        #expect(stop == .maxTokens)
        #expect(message.native(for: .openAIResponses) == nil)
    }

    @Test func aResponsesRequestTellsTheChatByItems() throws {
        let request = try OpenAIResponsesWire.request(ChatRequest(
            model: "gpt-6", effort: "low", system: "S",
            messages: [
                ChatMessage(role: .user, blocks: [.text("Hi")], context: "the base Books"),
                ChatMessage(role: .assistant, blocks: [.toolCall(ChatToolCall(id: "c", name: "list_tags", arguments: [:]))]),
                ChatMessage(role: .user, blocks: [.toolResult(ChatToolResult(callID: "c", content: "[]"))]),
            ],
            tools: [AgateTools.definitions[0]]), client: ChatClient(provider: Self.openAI, key: "sk-test"))
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = try JSONValue.parse(try #require(request.httpBody))
        #expect(body["store"] == false)
        #expect(body["instructions"] == "S")
        #expect(body["reasoning"]?["effort"] == "low")
        #expect(body["tools"]?.array?.first?["strict"] == false)
        #expect(body["tools"]?.array?.first?["name"]?.string == AgateTools.definitions[0].name)
        #expect(body["input"] == [
            ["role": "user", "content": "<context>the base Books</context>\n\nHi"],
            ["type": "function_call", "call_id": "c", "name": "list_tags", "arguments": "{}"],
            ["type": "function_call_output", "call_id": "c", "output": "[]"],
        ])
    }

    @Test func openAIsModelsThinkAsHardAsAskedFromGPT6() {
        let list: JSONValue = ["data": [["id": "gpt-6.3-astra", "created": 3], ["id": "gpt-5", "created": 2], ["id": "davinci-002", "created": 1]]]
        let models = OpenAIResponsesWire.models(from: list)
        #expect(models.map(\.id) == ["gpt-6.3-astra", "gpt-5"])
        #expect(models.map(\.efforts) == [["low", "medium", "high", "xhigh", "max"], []])
    }

    @Test func onlyTheModelsThatChatAreListed() {
        let list: JSONValue = ["data": [["id": "gpt-5", "created": 1], ["id": "text-embedding-3-large", "created": 3], ["id": "gpt-6", "created": 2], ["id": "models/gemini-3-pro"]]]
        #expect(OpenAIWire.models(from: list).map(\.id) == ["gpt-6", "gpt-5", "gemini-3-pro"])
    }

    // MARK: The agent

    @Test func readingToolsRunAtOnceAndTheAnswerFollows() async throws {
        let library = try Library()
        StubProtocol.responses = [
            Self.anthropicStream(text: "", call: ("t1", "read_note", #"{"path":"Books/Dune"}"#, "")),
            Self.anthropicStream(text: "Dune is by Frank Herbert.", call: nil),
        ]
        let updates = Updates()
        try await Self.agent(library).respond(
            to: [ChatMessage(role: .user, blocks: [.text("Who wrote Dune?")])],
            update: { await updates.add($0) },
            approve: { _ in Issue.record("Nothing to approve"); return false })
        let messages = await updates.messages
        #expect(messages.count == 3)
        #expect(messages[1].toolResults.first?.content.contains("Frank Herbert") == true)
        #expect(messages[2].text == "Dune is by Frank Herbert.")
        // The second request carried the result.
        let second = try JSONValue.parse(try #require(StubProtocol.bodies.last))
        #expect(second["messages"]?.array?.count == 3)
    }

    @Test func aChangeWaitsForThePersonAndIsNotMadeWhenDeclined() async throws {
        let library = try Library()
        let version = try #require(try library.call("read_note", ["path": "Books/Dune.md"])["version"]?.string)
        let arguments = #"{"path":"Books/Dune.md","version":"\#(version)","properties":{"status":"Reading"}}"#
        let before = try String(contentsOf: library.books.appendingPathComponent("Dune.md"), encoding: .utf8)
        StubProtocol.responses = [
            Self.anthropicStream(text: "", call: ("t1", "update_note", arguments, "")),
            Self.anthropicStream(text: "Left as it was.", call: nil),
        ]
        let proposals = Proposals()
        try await Self.agent(library).respond(
            to: [ChatMessage(role: .user, blocks: [.text("Mark Dune as Reading")])],
            update: { _ in },
            approve: { await proposals.add($0); return false })
        let proposed = try #require(await proposals.all.first)
        #expect(proposed.subject == "Dune")
        #expect(proposed.values.map(\.field) == ["status"])
        #expect(proposed.values.first?.old == "Read")
        #expect(proposed.values.first?.new == "Reading")
        #expect(try String(contentsOf: library.books.appendingPathComponent("Dune.md"), encoding: .utf8) == before)
    }

    @Test func anApprovedChangeIsMade() async throws {
        let library = try Library()
        let version = try #require(try library.call("read_note", ["path": "Books/Dune.md"])["version"]?.string)
        StubProtocol.responses = [
            Self.anthropicStream(text: "", call: ("t1", "update_note", #"{"path":"Books/Dune.md","version":"\#(version)","properties":{"status":"Reading"}}"#, "")),
            Self.anthropicStream(text: "Done.", call: nil),
        ]
        try await Self.agent(library).respond(
            to: [ChatMessage(role: .user, blocks: [.text("Mark Dune as Reading")])],
            update: { _ in }, approve: { _ in true })
        #expect(try library.call("read_note", ["path": "Books/Dune.md"])["properties"]?["status"] == "Reading")
    }

    // MARK: Helpers

    static func agent(_ library: Library) -> ChatAgent {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let client = ChatClient(provider: anthropic, key: "k", session: URLSession(configuration: configuration))
        return ChatAgent(client: client, model: "claude-opus-5-6", tools: library.tools)
    }

    /// An answer as Anthropic streams it: thinking, then text, then
    /// perhaps a tool's call, its input in two pieces.
    static func anthropicStream(text: String, call: (id: String, name: String, input: String, rest: String)?) -> [String] {
        func line(_ value: JSONValue) -> String { "data: " + value.json() }
        var lines = [
            "event: message_start",
            line(["type": "message_start", "message": ["id": "msg_1", "type": "message", "role": "assistant", "content": []]]),
            line(["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": ""]]),
            line(["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "sig"]]),
            line(["type": "content_block_stop", "index": 0]),
            line(["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]]),
            line(["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": .string(text)]]),
            line(["type": "content_block_stop", "index": 1]),
        ]
        if let call {
            lines += [
                line(["type": "content_block_start", "index": 2, "content_block": ["type": "tool_use", "id": .string(call.id), "name": .string(call.name), "input": [:]]]),
                line(["type": "content_block_delta", "index": 2, "delta": ["type": "input_json_delta", "partial_json": .string(call.input)]]),
                line(["type": "content_block_delta", "index": 2, "delta": ["type": "input_json_delta", "partial_json": .string(call.rest)]]),
                line(["type": "content_block_stop", "index": 2]),
            ]
        }
        lines += [
            line(["type": "message_delta", "delta": ["stop_reason": .string(call == nil ? "end_turn" : "tool_use")]]),
            line(["type": "message_stop"]),
        ]
        return lines
    }

    actor Updates {
        var messages: [ChatMessage] = []
        func add(_ update: ChatAgent.Update) {
            if case .message(let message) = update { messages.append(message) }
        }
    }

    actor Proposals {
        var all: [ProposedChange] = []
        func add(_ changes: [ProposedChange]) { all += changes }
    }
}

/// Answers each request with the next stream queued, and keeps the bodies
/// sent.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var queue: [[String]] = []
    nonisolated(unsafe) private static var sent: [Data] = []

    static var responses: [[String]] {
        get { lock.withLock { queue } }
        set { lock.withLock { queue = newValue; sent = [] } }
    }

    static var bodies: [Data] { lock.withLock { sent } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data()
        let lines = Self.lock.withLock { () -> [String] in
            Self.sent.append(body)
            return Self.queue.isEmpty ? [] : Self.queue.removeFirst()
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((lines.joined(separator: "\n\n") + "\n\n").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
