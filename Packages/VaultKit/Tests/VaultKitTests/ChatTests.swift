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
    }

    @Test func aQuestionKeptNamesThis() {
        let kept = ChatShortcut(
            keeping: "@Dune Messiah or @Dune? I liked @Dune Messiah.", mentions: [Self.messiah, Self.dune], place: .everywhere)
        #expect(kept.question == "@This or @Dune? I liked @This.")
        #expect(kept.mentions == [Self.dune])
        #expect(ChatShortcut(keeping: "What is new?", mentions: [], place: .home).question == "What is new?")
    }

    @Test func aShortcutIsProposedWhereItCanBeAsked() {
        func isProposed(_ place: ChatShortcut.Place, _ question: String = "@This?", about shown: ChatMention?, in base: String? = nil) -> Bool {
            ChatShortcut(question: question, place: place).isProposed(about: shown, in: base)
        }
        #expect(isProposed(.everywhere, about: Self.reads))
        // Nothing for “@This” to be.
        #expect(!isProposed(.everywhere, about: nil))
        #expect(isProposed(.everywhere, "What is new?", about: nil))
        #expect(isProposed(.tables, about: Self.reads) && !isProposed(.tables, about: Self.dune))
        #expect(isProposed(.notes, about: Self.dune) && !isProposed(.notes, about: Self.reads))
        #expect(isProposed(.home, "What is new?", about: nil) && !isProposed(.home, "What is new?", about: Self.reads))
        #expect(isProposed(.base(id: "Reads", name: "Reads"), about: Self.dune, in: "Reads"))
        #expect(!isProposed(.base(id: "Reads", name: "Reads"), about: Self.reads, in: "Games"))
    }

    @Test func aShortcutFollowsABaseRenamed() throws {
        let shortcut = ChatShortcut(
            question: "Is @Dune in @Reads like @This?", mentions: [Self.dune, Self.reads], place: .base(id: "Reads", name: "Reads"))
        let followed = shortcut.following { $0 == "Reads" ? "Books" : $0.replacingOccurrences(of: "Reads/", with: "Books/") }
        #expect(followed.place == .base(id: "Books", name: "Books"))
        #expect(followed.question == "Is @Dune in @Books like @This?")
        #expect(followed.mentions.map(\.id) == ["Books/Dune.md", "Books"])
        #expect(try JSONDecoder().decode(ChatShortcut.self, from: JSONEncoder().encode(followed)) == followed)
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
        let native = try #require(message.native?.array)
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
        #expect(answer.native?.array?.last?["input"] == .object([:]))
    }

    @Test func anAnthropicRequestReplaysTheAnswerAndPutsResultsFirst() throws {
        let client = ChatClient(provider: Self.anthropic, key: "sk-ant-test")
        let native: ToolValue = [["type": "thinking", "thinking": "", "signature": "sig"], ["type": "tool_use", "id": "t1", "name": "vault_overview", "input": [:]]]
        let request = try AnthropicWire.request(ChatRequest(
            model: "claude-opus-5-6", system: "S",
            messages: [
                ChatMessage(role: .user, blocks: [.text("Hi")], context: "the base Books"),
                ChatMessage(role: .assistant, blocks: [.toolCall(ChatToolCall(id: "t1", name: "vault_overview", arguments: [:]))], native: native),
                ChatMessage(role: .user, blocks: [.toolResult(ChatToolResult(callID: "t1", content: "{}"))]),
            ],
            tools: [AgateTools.definitions[0]]), client: client)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == AnthropicWire.version)
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == AnthropicWire.fallbackBeta)
        let body = try ToolValue.parse(try #require(request.httpBody))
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
        #expect(try ToolValue.parse(try #require(request.httpBody))["fallbacks"] == nil)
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

    @Test func onlyTheModelsThatChatAreListed() {
        let list: ToolValue = ["data": [["id": "gpt-5"], ["id": "text-embedding-3-large"], ["id": "models/gemini-3-pro"], ["id": "whisper-1"]]]
        #expect(OpenAIWire.models(from: list).map(\.id) == ["gpt-5", "gemini-3-pro"])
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
        let second = try ToolValue.parse(try #require(StubProtocol.bodies.last))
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
        func line(_ value: ToolValue) -> String { "data: " + value.json() }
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
