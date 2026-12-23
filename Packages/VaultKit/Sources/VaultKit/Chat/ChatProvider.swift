import Foundation

/// Who answers in Agate's chat: a service reached with the person's own
/// key, or a server on their computer. Three wire formats cover them all:
/// Anthropic's Messages API, OpenAI's Responses API, and the older Chat
/// Completions API that Google, Mistral, OpenRouter, Ollama and LM Studio
/// speak.
///
/// The key is not kept here but in the keychain (`ChatKeychain`), under
/// the provider's id.
public struct ChatProvider: Codable, Sendable, Identifiable, Hashable {
    public enum Format: String, Codable, Sendable {
        case anthropic, openAI, openAIResponses

        var wire: any ChatWire.Type {
            switch self {
            case .anthropic: AnthropicWire.self
            case .openAI: OpenAIWire.self
            case .openAIResponses: OpenAIResponsesWire.self
            }
        }
    }

    /// `anthropic`, `openai`…, or `custom-` and a UUID for a server added
    /// by hand.
    public var id: String
    public var name: String
    public var format: Format
    /// The API's root: `https://api.openai.com/v1`, to which
    /// `/responses` is added. Anthropic's has no version, which its
    /// paths carry.
    public var baseURL: URL
    /// A server on this computer, as Ollama, asks for no key.
    public var needsKey: Bool

    public init(id: String, name: String, format: Format, baseURL: URL, needsKey: Bool = true) {
        self.id = id
        self.name = name
        self.format = format
        self.baseURL = baseURL
        self.needsKey = needsKey
    }

    /// The services offered when a provider is added, in that order.
    public static let presets: [ChatProvider] = [
        ChatProvider(id: "anthropic", name: "Anthropic", format: .anthropic, baseURL: URL(string: "https://api.anthropic.com")!),
        ChatProvider(id: "openai", name: "OpenAI", format: .openAIResponses, baseURL: URL(string: "https://api.openai.com/v1")!),
        ChatProvider(id: "google", name: "Google", format: .openAI, baseURL: URL(string: "https://generativelanguage.googleapis.com/v1beta/openai")!),
        ChatProvider(id: "mistral", name: "Mistral", format: .openAI, baseURL: URL(string: "https://api.mistral.ai/v1")!),
        ChatProvider(id: "openrouter", name: "OpenRouter", format: .openAI, baseURL: URL(string: "https://openrouter.ai/api/v1")!),
    ]

    /// A server of the person's that speaks the OpenAI API: Ollama by
    /// default.
    public static func custom(name: String = "Ollama", baseURL: URL = URL(string: "http://localhost:11434/v1")!, needsKey: Bool = false) -> ChatProvider {
        ChatProvider(id: "custom-" + UUID().uuidString.lowercased(), name: name, format: .openAI, baseURL: baseURL, needsKey: needsKey)
    }
}

/// A model an app or a provider lists.
public struct ChatModelInfo: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// How hard it can be asked to think, from the least to the most, in
    /// its own words: `low`, `medium`, `high`, `xhigh`… Empty when it has
    /// no such setting, or doesn't say.
    public var efforts: [String]
    /// The effort it has when none is asked, if it says.
    public var defaultEffort: String?
    /// Whether it is the one its app uses when none is asked.
    public var isDefault: Bool

    public init(id: String, name: String? = nil, efforts: [String] = [], defaultEffort: String? = nil, isDefault: Bool = false) {
        self.id = id
        self.name = name ?? id
        self.efforts = efforts
        self.defaultEffort = defaultEffort
        self.isDefault = isDefault
    }
}

/// What the chat asks of a model: the conversation so far, what the model
/// is told of Agate, and the tools it may call.
public struct ChatRequest: Sendable {
    public var model: String
    /// How hard the model thinks; nil leaves it to the model.
    public var effort: String?
    public var system: String
    public var messages: [ChatMessage]
    public var tools: [ToolDefinition]

    public init(model: String, effort: String? = nil, system: String, messages: [ChatMessage], tools: [ToolDefinition]) {
        self.model = model
        self.effort = effort
        self.system = system
        self.messages = messages
        self.tools = tools
    }
}

/// What comes of a request, as it streams.
public enum ChatStreamEvent: Sendable {
    /// More of the answer's text.
    case text(String)
    /// The whole answer, once the model stops, and why it stopped.
    case finished(ChatMessage, ChatStop)
}

public enum ChatStop: Sendable, Equatable {
    /// The model has answered.
    case done
    /// The model wants the tools it called run.
    case toolUse
    /// The answer was cut off at its length limit.
    case maxTokens
    /// The model declined to answer.
    case refusal(String?)
    case other(String)
}

public enum ChatError: LocalizedError, Equatable {
    case missingKey(String)
    /// The service said no: a wrong key, an unknown model, too many requests.
    case service(status: Int, message: String)
    case badResponse(String)

    public var errorDescription: String? {
        switch self {
        case .missingKey(let provider):
            "There is no key for \(provider). Add one in Settings › AI."
        case .service(let status, let message):
            message.isEmpty ? "The service answered with error \(status)." : message
        case .badResponse(let detail):
            "The service sent something Agate can't read. \(detail)"
        }
    }
}

/// Talks to one provider, with the person's key.
public struct ChatClient: Sendable {
    public let provider: ChatProvider
    let key: String?
    let session: URLSession

    public init(provider: ChatProvider, key: String?, session: URLSession = .shared) {
        self.provider = provider
        self.key = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session
    }

    /// The models the provider offers this key, the newest first where it
    /// says when each came out.
    public func models() async throws -> [ChatModelInfo] {
        let wire = provider.format.wire
        let (data, response) = try await session.data(for: wire.modelsRequest(self))
        try Self.check(response, body: data)
        let models = try wire.models(from: ToolValue.parse(data))
        return provider.needsKey ? models : await withOllamaEfforts(models)
    }

    /// `models` with the efforts Ollama knows of each, which its list
    /// leaves out. Another server has no such thing to say, and is asked
    /// once.
    private func withOllamaEfforts(_ models: [ChatModelInfo]) async -> [ChatModelInfo] {
        guard provider.baseURL.lastPathComponent == "v1" else { return models }
        let url = provider.baseURL.deletingLastPathComponent().appending(path: "api/show")
        var models = models
        for index in models.indices {
            var request = URLRequest(url: url, timeoutInterval: 5)
            request.httpMethod = "POST"
            request.httpBody = Data(ToolValue.object(["model": .string(models[index].id)]).json().utf8)
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, let value = try? ToolValue.parse(data) else { break }
            // `true` and `false` where it only thinks or not.
            models[index].efforts = (value["thinking"]?["values"]?.array ?? []).compactMap(\.string)
            models[index].defaultEffort = value["thinking"]?["default"]?.string
        }
        return models
    }

    /// The model's answer to `request`, as it comes.
    public func stream(_ request: ChatRequest) -> AsyncThrowingStream<ChatStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let wire = provider.format.wire
                    let (bytes, response) = try await session.bytes(for: wire.request(request, client: self))
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count > 64_000 { break }
                        }
                        try Self.check(response, body: body)
                    }
                    var reader = wire.reader()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard let data = ServerSentEvents.data(in: line) else { continue }
                        for event in try reader.read(data) { continuation.yield(event) }
                    }
                    for event in try reader.finish() { continuation.yield(event) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The key, or an error when the provider wants one and there is none.
    func requiredKey() throws -> String? {
        guard provider.needsKey else { return key.flatMap { $0.isEmpty ? nil : $0 } }
        guard let key, !key.isEmpty else { throw ChatError.missingKey(provider.name) }
        return key
    }

    /// Throws what the service said when it did not answer with success.
    static func check(_ response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return }
        let value = try? ToolValue.parse(body)
        // Anthropic: {"error": {"message"}}; OpenAI: the same; others an
        // array of them, or a bare message.
        let message = value?["error"]?["message"]?.string
            ?? value?.array?.first?["error"]?["message"]?.string
            ?? value?["message"]?.string
            ?? value?["error"]?.string
            ?? String(decoding: body.prefix(300), as: UTF8.self)
        throw ChatError.service(status: http.statusCode, message: message)
    }
}

/// One way to talk to a model: what is asked, and how the answer is read.
protocol ChatWire {
    static func modelsRequest(_ client: ChatClient) throws -> URLRequest
    static func models(from value: ToolValue) -> [ChatModelInfo]
    static func request(_ chat: ChatRequest, client: ChatClient) throws -> URLRequest
    static func reader() -> any ChatStreamReader
}

/// Reads a provider's stream, one event's data at a time.
protocol ChatStreamReader {
    mutating func read(_ data: String) throws -> [ChatStreamEvent]
    /// What is left once the stream has ended.
    mutating func finish() throws -> [ChatStreamEvent]
}

/// Server-sent events, as every format streams them: a `data:` line per
/// event, each a whole JSON object, which is all the chat reads.
enum ServerSentEvents {
    static func data(in line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        return data.isEmpty ? nil : data
    }
}
