import Foundation

/// The chat over the Chat Completions API, which OpenAI made and most
/// services and local servers speak.
enum OpenAIWire: ChatWire {
    static func modelsRequest(_ client: ChatClient) throws -> URLRequest {
        var request = URLRequest(url: client.provider.baseURL.appending(path: "models"))
        try headers(&request, client)
        return request
    }

    /// The models that chat, the newest first, then by name: a list also
    /// holds those that draw, speak or embed.
    static func models(from value: ToolValue) -> [ChatModelInfo] {
        let skipped = ["embed", "tts", "whisper", "dall-e", "moderation", "image", "audio", "realtime", "transcribe", "search", "speech", "aqa"]
        let chatting = (value["data"]?.array ?? []).compactMap { model -> (info: ChatModelInfo, created: Double)? in
            // Google writes "models/gemini-…".
            guard let id = model["id"]?.string?.replacingOccurrences(of: "models/", with: "") else { return nil }
            let lowercased = id.lowercased()
            guard !skipped.contains(where: { lowercased.contains($0) }) else { return nil }
            // Only OpenRouter says how hard each can think, the most first;
            // null when it takes any.
            let thinking = model["reasoning"]
            let efforts: [String] = switch thinking?["supported_efforts"] {
            case .array(let listed): listed.compactMap(\.string).reversed()
            case .null: ["low", "medium", "high"]
            default: []
            }
            let info = ChatModelInfo(id: id, name: model["name"]?.string ?? model["display_name"]?.string,
                                     efforts: efforts, defaultEffort: thinking?["default_effort"]?.string)
            return (info, model["created"]?.number ?? 0)
        }
        return chatting.sorted {
            $0.created == $1.created ? $0.info.name.localizedStandardCompare($1.info.name) == .orderedAscending : $0.created > $1.created
        }
        .map(\.info)
    }

    static func request(_ chat: ChatRequest, client: ChatClient) throws -> URLRequest {
        var messages: [ToolValue] = [["role": "system", "content": .string(chat.system)]]
        for message in chat.messages { messages += Self.messages(message) }
        var body: [String: ToolValue] = [
            "model": .string(chat.model),
            "stream": true,
            "messages": .array(messages),
        ]
        if !chat.tools.isEmpty {
            body["tools"] = .array(chat.tools.map { tool -> ToolValue in
                [
                    "type": "function",
                    "function": [
                        "name": .string(tool.name),
                        "description": .string(tool.description),
                        "parameters": tool.inputSchema,
                    ],
                ]
            })
        }
        if let effort = chat.effort { body["reasoning"] = ["effort": .string(effort)] }
        return try post(.object(body), to: "chat/completions", client)
    }

    /// The request that sends `body` to `path`, under the API's root.
    static func post(_ body: ToolValue, to path: String, _ client: ChatClient) throws -> URLRequest {
        var request = URLRequest(url: client.provider.baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        try headers(&request, client)
        request.httpBody = Data(body.json().utf8)
        return request
    }

    private static func headers(_ request: inout URLRequest, _ client: ChatClient) throws {
        if let key = try client.requiredKey() { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }

    /// A message as the API takes it: a tool's result is a message of its
    /// own.
    static func messages(_ message: ChatMessage) -> [ToolValue] {
        switch message.role {
        case .assistant:
            var value: [String: ToolValue] = ["role": "assistant"]
            let text = message.text
            value["content"] = text.isEmpty ? .null : .string(text)
            let calls = message.toolCalls
            if !calls.isEmpty {
                value["tool_calls"] = .array(calls.map { call -> ToolValue in
                    [
                        "id": .string(call.id),
                        "type": "function",
                        "function": ["name": .string(call.name), "arguments": .string(call.arguments.string ?? call.arguments.json())],
                    ]
                })
            }
            return [.object(value)]
        case .user:
            var values: [ToolValue] = message.toolResults.map { result -> ToolValue in
                ["role": "tool", "tool_call_id": .string(result.callID), "content": .string(result.content)]
            }
            let text = message.textWithContext
            if !text.isEmpty { values.append(["role": "user", "content": .string(text)]) }
            return values
        }
    }

    /// A call's arguments, written as text: as they are when they aren't a
    /// JSON object, for the tool to say what is wrong.
    static func arguments(_ text: String) -> ToolValue {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .object([:]) }
        guard let value = try? ToolValue.parse(Data(trimmed.utf8)), value.object != nil else { return .string(trimmed) }
        return value
    }

    static func reader() -> any ChatStreamReader { Reader() }

    /// Builds the answer from the stream's chunks: text as it comes, the
    /// tools' calls a piece at a time, by their index.
    struct Reader: ChatStreamReader {
        private var text = ""
        private var calls: [Int: (id: String, name: String, arguments: String)] = [:]
        private var stop: ChatStop?
        private var ended = false

        mutating func read(_ data: String) throws -> [ChatStreamEvent] {
            if data == "[DONE]" {
                ended = true
                return [finished()]
            }
            let chunk = try ToolValue.parse(Data(data.utf8))
            if let error = chunk["error"] {
                throw ChatError.service(status: 0, message: error["message"]?.string ?? error.string ?? "The answer stopped.")
            }
            guard let choice = chunk["choices"]?.array?.first else { return [] }
            var events: [ChatStreamEvent] = []
            if let delta = choice["delta"] {
                if let piece = delta["content"]?.string, !piece.isEmpty {
                    text += piece
                    events.append(.text(piece))
                }
                for call in delta["tool_calls"]?.array ?? [] {
                    let index = call["index"]?.number.flatMap { Int(exactly: $0) } ?? calls.count
                    var current = calls[index] ?? (id: "", name: "", arguments: "")
                    if let id = call["id"]?.string, !id.isEmpty { current.id = id }
                    if let name = call["function"]?["name"]?.string { current.name += name }
                    if let arguments = call["function"]?["arguments"]?.string { current.arguments += arguments }
                    calls[index] = current
                }
            }
            switch choice["finish_reason"]?.string {
            case "stop": stop = .done
            case "tool_calls", "function_call": stop = .toolUse
            case "length": stop = .maxTokens
            case "content_filter": stop = .refusal(nil)
            case let other?: stop = .other(other)
            case nil: break
            }
            return events
        }

        mutating func finish() throws -> [ChatStreamEvent] {
            // Some servers end without [DONE].
            guard !ended else { return [] }
            guard stop != nil || !text.isEmpty || !calls.isEmpty else {
                throw ChatError.badResponse("The answer ended before it began.")
            }
            return [finished()]
        }

        private func finished() -> ChatStreamEvent {
            var blocks: [ChatBlock] = text.isEmpty ? [] : [.text(text)]
            for index in calls.keys.sorted() {
                guard let call = calls[index] else { continue }
                blocks.append(.toolCall(ChatToolCall(
                    id: call.id.isEmpty ? "call_\(index)" : call.id, name: call.name, arguments: OpenAIWire.arguments(call.arguments))))
            }
            // Some servers say "stop" though they called tools.
            let stop = calls.isEmpty ? (stop ?? .done) : (stop == .done || stop == nil ? .toolUse : stop!)
            return .finished(ChatMessage(role: .assistant, blocks: blocks), stop)
        }
    }
}
