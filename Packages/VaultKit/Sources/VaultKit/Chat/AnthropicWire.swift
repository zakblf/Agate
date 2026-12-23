import Foundation

/// The chat over Anthropic's Messages API, read as it streams.
enum AnthropicWire: ChatWire {
    static let version = "2026-10-21"
    /// The models that may hand a declined request to another model,
    /// rather than stop: `fallbacks`, a beta.
    static let fallbackModels: Set<String> = [
        "claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-6", "claude-opus-5-5", "claude-opus-5",
        "claude-sonnet-5-6", "claude-sonnet-5-5",
    ]
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    static func modelsRequest(_ client: ChatClient) throws -> URLRequest {
        var components = URLComponents(url: client.provider.baseURL.appending(path: "v1/models"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "limit", value: "100")]
        var request = URLRequest(url: components.url!)
        try headers(&request, client)
        return request
    }

    /// The API lists the newest first.
    static func models(from value: ToolValue) -> [ChatModelInfo] {
        (value["data"]?.array ?? []).compactMap { model in
            guard let id = model["id"]?.string else { return nil }
            let effort = model["capabilities"]?["effort"]
            let efforts = ["low", "medium", "high", "xhigh", "max"].filter { effort?[$0]?["supported"]?.bool == true }
            return ChatModelInfo(id: id, name: model["display_name"]?.string, efforts: efforts)
        }
    }

    static func request(_ chat: ChatRequest, client: ChatClient) throws -> URLRequest {
        var request = URLRequest(url: client.provider.baseURL.appending(path: "v1/messages"))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        try headers(&request, client)
        var body: [String: ToolValue] = [
            "model": .string(chat.model),
            "max_tokens": 64000,
            "stream": true,
            "system": .string(chat.system),
            "messages": .array(chat.messages.map(Self.message)),
            // The conversation grows by a turn at a time: what came before
            // is read from the cache.
            "cache_control": ["type": "ephemeral"],
        ]
        if !chat.tools.isEmpty {
            body["tools"] = .array(chat.tools.map { tool -> ToolValue in
                [
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "input_schema": tool.inputSchema,
                    // A note's whole text comes as it is written, rather
                    // than after a long silence; it is checked before it runs.
                    "eager_input_streaming": true,
                ]
            })
        }
        if let effort = chat.effort { body["output_config"] = ["effort": .string(effort)] }
        if fallbackModels.contains(chat.model) {
            body["fallbacks"] = "default"
            request.setValue(fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = Data(ToolValue.object(body).json().utf8)
        return request
    }

    private static func headers(_ request: inout URLRequest, _ client: ChatClient) throws {
        if let key = try client.requiredKey() { request.setValue(key, forHTTPHeaderField: "x-api-key") }
        request.setValue(version, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
    }

    /// A message as the API takes it. An answer goes back as the API sent
    /// it, thinking included.
    static func message(_ message: ChatMessage) -> ToolValue {
        switch message.role {
        case .assistant:
            if let native = message.native(for: .anthropic) { return ["role": "assistant", "content": native] }
            let content: [ToolValue] = message.blocks.compactMap { block -> ToolValue? in
                switch block {
                case .text(let text): text.isEmpty ? nil : ["type": "text", "text": .string(text)]
                case .toolCall(let call): ["type": "tool_use", "id": .string(call.id), "name": .string(call.name), "input": call.arguments]
                case .toolResult: nil
                }
            }
            return ["role": "assistant", "content": .array(content)]
        case .user:
            var content: [ToolValue] = []
            // Results first: the API wants them right after the calls.
            for result in message.toolResults {
                content.append([
                    "type": "tool_result", "tool_use_id": .string(result.callID),
                    "content": .string(result.content), "is_error": .bool(result.isError),
                ])
            }
            if let context = message.context, !context.isEmpty {
                content.append(["type": "text", "text": .string("<context>\(context)</context>")])
            }
            let text = message.text
            if !text.isEmpty { content.append(["type": "text", "text": .string(text)]) }
            return ["role": "user", "content": .array(content)]
        }
    }

    static func reader() -> any ChatStreamReader { Reader() }

    /// Builds the answer from the stream's events: each content block as
    /// it starts, then its deltas.
    struct Reader: ChatStreamReader {
        private var blocks: [Int: [String: ToolValue]] = [:]
        private var inputs: [Int: String] = [:]
        /// Tool inputs that were not a JSON object, as written.
        private var badInputs: [Int: String] = [:]
        private var stop: ChatStop?
        private var ended = false

        mutating func read(_ data: String) throws -> [ChatStreamEvent] {
            let event = try ToolValue.parse(Data(data.utf8))
            let index = event["index"]?.number.flatMap { Int(exactly: $0) } ?? -1
            switch event["type"]?.string {
            case "content_block_start":
                guard var block = event["content_block"]?.object else { return [] }
                if block["type"]?.string == "tool_use" {
                    inputs[index] = ""
                    block["input"] = .object([:])
                }
                blocks[index] = block
                if let text = block["text"]?.string, !text.isEmpty { return [.text(text)] }
            case "content_block_delta":
                guard let delta = event["delta"], blocks[index] != nil else { return [] }
                switch delta["type"]?.string {
                case "text_delta":
                    let text = delta["text"]?.string ?? ""
                    let before = blocks[index]?["text"]?.string ?? ""
                    blocks[index]?["text"] = .string(before + text)
                    return text.isEmpty ? [] : [.text(text)]
                case "thinking_delta":
                    let before = blocks[index]?["thinking"]?.string ?? ""
                    blocks[index]?["thinking"] = .string(before + (delta["thinking"]?.string ?? ""))
                case "signature_delta":
                    blocks[index]?["signature"] = delta["signature"]
                case "input_json_delta":
                    inputs[index, default: ""] += delta["partial_json"]?.string ?? ""
                default:
                    break
                }
            case "content_block_stop":
                if let json = inputs[index] {
                    // Streamed as it was written, so checked here: what
                    // isn't a whole JSON object goes to the tool as text,
                    // which says what is wrong, and back to the API as an
                    // empty input.
                    let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        blocks[index]?["input"] = .object([:])
                    } else if let input = try? ToolValue.parse(Data(trimmed.utf8)), input.object != nil {
                        blocks[index]?["input"] = input
                    } else {
                        badInputs[index] = trimmed
                    }
                }
            case "message_delta":
                switch event["delta"]?["stop_reason"]?.string {
                case "end_turn", "stop_sequence", "pause_turn": stop = .done
                case "tool_use": stop = .toolUse
                case "max_tokens": stop = .maxTokens
                case "refusal": stop = .refusal(event["delta"]?["stop_details"]?["explanation"]?.string)
                case let other?: stop = .other(other)
                case nil: break
                }
            case "message_stop":
                ended = true
                return [finished()]
            case "error":
                throw ChatError.service(status: 0, message: event["error"]?["message"]?.string ?? "The answer stopped.")
            default:
                break
            }
            return []
        }

        mutating func finish() throws -> [ChatStreamEvent] {
            guard !ended else { return [] }
            guard !blocks.isEmpty else { throw ChatError.badResponse("The answer ended before it began.") }
            return [finished()]
        }

        private func finished() -> ChatStreamEvent {
            let indexes = blocks.keys.sorted()
            let native = indexes.compactMap { blocks[$0] }
            var chat: [ChatBlock] = []
            for (index, block) in zip(indexes, native) {
                switch block["type"]?.string {
                case "text":
                    if let text = block["text"]?.string, !text.isEmpty { chat.append(.text(text)) }
                case "tool_use":
                    chat.append(.toolCall(ChatToolCall(
                        id: block["id"]?.string ?? UUID().uuidString, name: block["name"]?.string ?? "",
                        arguments: badInputs[index].map(ToolValue.string) ?? block["input"] ?? .object([:]))))
                default:
                    break
                }
            }
            var message = ChatMessage(role: .assistant, blocks: chat)
            message.setNative(.array(native.map(ToolValue.object)), for: .anthropic)
            return .finished(message, stop ?? .done)
        }
    }
}
