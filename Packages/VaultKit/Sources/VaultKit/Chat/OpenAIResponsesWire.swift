import Foundation

/// The chat over OpenAI's own Responses API, the only one through which
/// its recent models call tools. What it doesn't share with the Chat
/// Completions API is here; its list of models is the same.
enum OpenAIResponsesWire: ChatWire {
    static func modelsRequest(_ client: ChatClient) throws -> URLRequest {
        try OpenAIWire.modelsRequest(client)
    }

    /// OpenAI's list also holds the models that only complete a text, and
    /// says nothing of how hard each can think: from GPT-6 on, they all
    /// take the same efforts.
    static func models(from value: ToolValue) -> [ChatModelInfo] {
        let skipped = ["babbage", "davinci", "instruct", "sora"]
        return OpenAIWire.models(from: value).filter { model in !skipped.contains { model.id.contains($0) } }.map { model in
            guard model.id.hasPrefix("gpt-"), let version = Int(model.id.dropFirst(4).prefix(while: \.isNumber)), (6..<100).contains(version)
            else { return model }
            return ChatModelInfo(id: model.id, name: model.name, efforts: ["low", "medium", "high", "xhigh", "max"], defaultEffort: "medium")
        }
    }

    static func request(_ chat: ChatRequest, client: ChatClient) throws -> URLRequest {
        var body: [String: ToolValue] = [
            "model": .string(chat.model),
            "stream": true,
            // Nothing is kept at OpenAI: each request carries the whole chat.
            "store": false,
            "instructions": .string(chat.system),
            "input": .array(chat.messages.flatMap(Self.items)),
        ]
        if !chat.tools.isEmpty {
            body["tools"] = .array(chat.tools.map { tool -> ToolValue in
                [
                    "type": "function",
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "parameters": tool.inputSchema,
                    // Left out, every argument would be made a required one.
                    "strict": false,
                ]
            })
        }
        if let effort = chat.effort { body["reasoning"] = ["effort": .string(effort)] }
        return try OpenAIWire.post(.object(body), to: "responses", client)
    }

    /// A message as the API takes it: its texts, calls and results are each
    /// an item. An answer goes back as the API sent it, reasoning included.
    static func items(_ message: ChatMessage) -> [ToolValue] {
        if let native = message.native(for: .openAIResponses)?.array { return native }
        var items: [ToolValue] = message.toolResults.map { result -> ToolValue in
            ["type": "function_call_output", "call_id": .string(result.callID), "output": .string(result.content)]
        }
        let text = message.textWithContext
        if !text.isEmpty { items.append(["role": .string(message.role.rawValue), "content": .string(text)]) }
        items += message.toolCalls.map { call -> ToolValue in
            [
                "type": "function_call", "call_id": .string(call.id),
                "name": .string(call.name), "arguments": .string(call.arguments.string ?? call.arguments.json()),
            ]
        }
        return items
    }

    static func reader() -> any ChatStreamReader { Reader() }

    /// Builds the answer from the stream's events: the text as it comes,
    /// then each item once whole.
    struct Reader: ChatStreamReader {
        private var items: [ToolValue] = []
        private var ended = false

        mutating func read(_ data: String) throws -> [ChatStreamEvent] {
            guard data != "[DONE]" else { return [] }
            let event = try ToolValue.parse(Data(data.utf8))
            switch event["type"]?.string {
            case "response.output_text.delta":
                guard let piece = event["delta"]?.string, !piece.isEmpty else { return [] }
                return [.text(piece)]
            case "response.output_item.done":
                if let item = event["item"] { items.append(item) }
                return []
            case "response.completed":
                return [finished(cutOff: nil)]
            case "response.incomplete":
                let reason = event["response"]?["incomplete_details"]?["reason"]?.string ?? ""
                let stop: ChatStop = switch reason {
                case "max_output_tokens": .maxTokens
                case "content_filter": .refusal(nil)
                default: .other(reason)
                }
                return [finished(cutOff: stop)]
            case "response.failed", "error":
                let error = event["response"]?["error"] ?? event["error"] ?? event
                throw ChatError.service(status: 0, message: error["message"]?.string ?? "The answer stopped.")
            default:
                return []
            }
        }

        mutating func finish() throws -> [ChatStreamEvent] {
            guard !ended else { return [] }
            throw ChatError.badResponse("The answer stopped before its end.")
        }

        private mutating func finished(cutOff: ChatStop?) -> ChatStreamEvent {
            ended = true
            var blocks: [ChatBlock] = []
            var refusal: String?
            for item in items {
                switch item["type"]?.string {
                case "message":
                    let parts = item["content"]?.array ?? []
                    let text = parts.compactMap { $0["text"]?.string }.joined()
                    if !text.isEmpty { blocks.append(.text(text)) }
                    refusal = refusal ?? parts.lazy.compactMap { $0["refusal"]?.string }.first
                case "function_call":
                    blocks.append(.toolCall(ChatToolCall(
                        id: item["call_id"]?.string ?? UUID().uuidString, name: item["name"]?.string ?? "",
                        arguments: OpenAIWire.arguments(item["arguments"]?.string ?? ""))))
                default:
                    break
                }
            }
            var message = ChatMessage(role: .assistant, blocks: blocks)
            // Reasoning goes back only whole: an answer cut off, or whose
            // reasoning came without its content, is told by its blocks.
            if cutOff == nil, items.allSatisfy({ $0["type"]?.string != "reasoning" || $0["encrypted_content"]?.string != nil }) {
                message.setNative(.array(items), for: .openAIResponses)
            }
            let stop: ChatStop = if !message.toolCalls.isEmpty { .toolUse } else if let refusal { .refusal(refusal) } else { .done }
            return .finished(message, cutOff ?? stop)
        }
    }
}
