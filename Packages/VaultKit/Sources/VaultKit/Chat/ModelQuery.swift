import Foundation

/// Asks an app of this Mac for its models, and how hard each can think:
/// what the person's account there offers, not a list Agate would keep.
/// Nothing is asked of a model. As `ACPTurn`, only the lines written to
/// the app and read from it; the process is the app's.
public struct ModelQuery: Sendable {
    public enum App: Sendable {
        /// Claude Code, spoken to as its SDK does.
        case claudeCode
        /// `codex app-server`.
        case codex
        /// An agent that speaks the Agent Client Protocol, in `folder`.
        case agent(folder: URL)
    }

    public enum Event: Sendable, Equatable {
        /// To write to the app, a line each.
        case send([String])
        case models([ChatModelInfo])
        case failed(String)
    }

    private let app: App

    public init(_ app: App) { self.app = app }

    /// The first line to write.
    public func start() -> String {
        switch app {
        case .claudeCode: Self.line(["type": "control_request", "request_id": "models", "request": ["subtype": "initialize"]])
        case .codex: Self.line(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "agate", "title": "Agate", "version": "1"]]])
        case .agent: Self.line(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": .object(ACPTurn.introduction)])
        }
    }

    /// What `line` brings; nil when it is about something else.
    public func read(_ line: String) -> Event? {
        guard let value = try? ToolValue.parse(Data(line.utf8)), value.object != nil else { return nil }
        if case .claudeCode = app {
            guard value["type"]?.string == "control_response", let answer = value["response"] else { return nil }
            if let error = answer["error"]?.string { return .failed(error) }
            return .models(Self.claudeModels(answer["response"]))
        }
        // An answer: a request of the app's own has a method.
        guard value["method"] == nil, let id = value["id"]?.number else { return nil }
        if let error = value["error"], error != .null { return .failed(error["message"]?.string ?? "") }
        let result = value["result"]
        switch app {
        case .claudeCode: return nil
        case .codex:
            if id == 1 {
                return .send([Self.line(["method": "initialized"]), Self.line(["id": 2, "method": "model/list", "params": ["limit": 100]])])
            }
            return .models(Self.codexModels(result))
        case .agent(let folder):
            if id == 1 {
                return .send([Self.line(["jsonrpc": "2.0", "id": 2, "method": "session/new",
                                         "params": ["cwd": .string(folder.path), "mcpServers": []]])])
            }
            return .models(ACPSettings(result).listed)
        }
    }

    private static func line(_ message: ToolValue) -> String { message.json() }

    /// `opus` is "Opus 5.6 · For complex work…": the name is what comes
    /// first. The one it uses when none is asked is also listed by its own
    /// name, so it isn't twice.
    static func claudeModels(_ value: ToolValue?) -> [ChatModelInfo] {
        let models = value?["models"]?.array ?? []
        let standard = models.first { $0["value"]?.string == "default" }?["resolvedModel"]?.string
        var found: [ChatModelInfo] = models.compactMap { model in
            guard let id = model["value"]?.string else { return nil }
            let short = model["displayName"]?.string ?? id
            let first = model["description"]?.string?.components(separatedBy: " · ").first ?? ""
            return ChatModelInfo(
                id: id, name: first.hasPrefix(short) ? first : short,
                efforts: model["supportedEffortLevels"]?.array?.compactMap(\.string) ?? [],
                isDefault: id == "default" || standard != nil && model["resolvedModel"]?.string == standard)
        }
        if found.contains(where: { $0.isDefault && $0.id != "default" }) { found.removeAll { $0.id == "default" } }
        return found
    }

    /// `persistent` is listed as an effort, but it is Codex working on its
    /// own for long, not how hard it thinks before it answers.
    static func codexModels(_ value: ToolValue?) -> [ChatModelInfo] {
        (value?["data"]?.array ?? []).compactMap { model in
            guard let id = model["model"]?.string ?? model["id"]?.string, model["hidden"]?.bool != true else { return nil }
            return ChatModelInfo(
                id: id, name: model["displayName"]?.string,
                efforts: (model["supportedReasoningEfforts"]?.array ?? []).compactMap { $0["reasoningEffort"]?.string }
                    .filter { $0 != "persistent" },
                defaultEffort: model["defaultReasoningEffort"]?.string, isDefault: model["isDefault"]?.bool == true)
        }
    }
}

/// What a session of the Agent Client Protocol can be set to: its
/// `configOptions`, by category, or the `models` of agents from before
/// them.
struct ACPSettings {
    /// The option that sets the model; nil with the older way.
    private(set) var modelOption: String?
    private(set) var model: String?
    private(set) var models: [(id: String, name: String)] = []
    private(set) var effortOption: String?
    private(set) var effort: String?
    private(set) var efforts: [String] = []

    init(_ session: ToolValue?) {
        for option in session?["configOptions"]?.array ?? [] {
            guard let id = option["id"]?.string else { continue }
            // Some are in groups.
            let values = (option["options"]?.array ?? []).flatMap { $0["options"]?.array ?? [$0] }.compactMap { value in
                value["value"]?.string.map { (id: $0, name: value["name"]?.string ?? $0) }
            }
            switch option["category"]?.string {
            case "model" where modelOption == nil:
                (modelOption, model, models) = (id, option["currentValue"]?.string, values)
            case "thought_level" where effortOption == nil:
                (effortOption, effort, efforts) = (id, option["currentValue"]?.string, values.map(\.id))
            default:
                break
            }
        }
        if modelOption == nil, let older = session?["models"] {
            model = older["currentModelId"]?.string
            models = (older["availableModels"]?.array ?? []).compactMap { value in
                value["modelId"]?.string.map { (id: $0, name: value["name"]?.string ?? $0) }
            }
        }
    }

    /// The efforts are told for the model in use alone: another has its own.
    var listed: [ChatModelInfo] {
        models.map { model in
            let isUsed = model.id == self.model
            return ChatModelInfo(id: model.id, name: model.name, efforts: isUsed ? efforts : [],
                                 defaultEffort: isUsed ? effort : nil, isDefault: isUsed)
        }
    }
}
