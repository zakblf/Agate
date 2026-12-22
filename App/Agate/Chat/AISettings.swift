import Foundation
import Observation
import VaultKit

/// What the person set for AI in Agate, the same in every window and vault:
/// whether it is on at all, the providers they added a key for, the model
/// the chat uses, and whether changes wait for them.
///
/// Off, nothing of AI shows: no chat, no button, and nothing is sent. The
/// providers and keys stay, so turning it back on finds them.
@MainActor
@Observable
final class AISettings {
    static let shared = AISettings()

    private let defaults = UserDefaults.standard

    var isOn: Bool {
        didSet { if keeps { defaults.set(isOn, forKey: "ai.isOn") } }
    }

    var asksBeforeChanging: Bool {
        didSet { defaults.set(asksBeforeChanging, forKey: "ai.asksBeforeChanging") }
    }

    /// The providers added, in the order they were. Their keys are in the
    /// keychain.
    private(set) var providers: [ChatProvider] {
        didSet { save(providers, as: "ai.providers") }
    }

    /// The command-line agents turned on, which answer with the person's
    /// own Claude or ChatGPT account.
    private(set) var agents: [CLITool] {
        didSet { save(agents, as: "ai.agents") }
    }

    /// The model the chat uses: the last one picked.
    var model: ChatModelRef? {
        didSet { save(model, as: "ai.model") }
    }

    /// The models each provider offers, by provider id, once asked.
    private(set) var models: [String: [ChatModelInfo]] = [:]
    /// What went wrong asking a provider for its models.
    private(set) var modelErrors: [String: String] = [:]

    private init() {
        isOn = defaults.object(forKey: "ai.isOn") as? Bool ?? true
        asksBeforeChanging = defaults.object(forKey: "ai.asksBeforeChanging") as? Bool ?? true
        providers = Self.load([ChatProvider].self, "ai.providers") ?? []
        agents = Self.load([CLITool].self, "ai.agents") ?? []
        model = Self.load(ChatModelRef.self, "ai.model")
        for agent in agents { models[agent.id] = agent.models }
    }

    func agent(id: String) -> CLITool? {
        agents.first { $0.id == id }
    }

    /// Turns on `agent`, once it is found on this Mac.
    func add(_ agent: CLITool) async throws {
        guard await agent.locate() != nil else {
            throw ChatError.service(status: 0, message: String(localized: "\(agent.name) isn't installed on this Mac, or isn't where Terminal finds it."))
        }
        if !agents.contains(agent) { agents.append(agent) }
        models[agent.id] = agent.models
        if !isReady { model = ChatModelRef(provider: agent.id, model: "default") }
    }

    func remove(_ agent: CLITool) {
        agents.removeAll { $0 == agent }
        models[agent.id] = nil
        if model?.provider == agent.id { model = nil }
    }

    func provider(id: String) -> ChatProvider? {
        providers.first { $0.id == id }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: providers and agents as if added, no key asked.
    @ObservationIgnored var isPreview = false

    func preview(providers: [ChatProvider], agents: [CLITool], models: [String: [ChatModelInfo]], model: ChatModelRef?) {
        isPreview = true
        self.providers = providers
        self.agents = agents
        self.models = models
        for agent in agents { self.models[agent.id] = agent.models }
        self.model = model
    }
    #endif

    /// Whether the chat has a model to answer with.
    var isReady: Bool {
        guard let model else { return false }
        #if DEBUG || SCRIPTED_RUNS
        if isPreview { return true }
        #endif
        if agent(id: model.provider) != nil { return true }
        guard let provider = provider(id: model.provider) else { return false }
        return !provider.needsKey || ChatKeychain.hasKey(for: provider.id)
    }

    /// Adds `provider` with its key, or changes the key of one added, then
    /// asks it for its models. The first one added gives the chat its model.
    func add(_ provider: ChatProvider, key: String) async throws {
        let client = ChatClient(provider: provider, key: key)
        // A wrong key is said now, not at the first question.
        let list = try await client.models()
        try ChatKeychain.setKey(key, for: provider.id)
        if let index = providers.firstIndex(where: { $0.id == provider.id }) {
            providers[index] = provider
        } else {
            providers.append(provider)
        }
        models[provider.id] = list
        modelErrors[provider.id] = nil
        if !isReady, let first = Self.preferred(in: list, provider: provider) {
            model = ChatModelRef(provider: provider.id, model: first.id)
        }
    }

    func remove(_ provider: ChatProvider) {
        try? ChatKeychain.setKey(nil, for: provider.id)
        providers.removeAll { $0.id == provider.id }
        models[provider.id] = nil
        if model?.provider == provider.id {
            model = providers.first.flatMap { other in
                models[other.id].flatMap { Self.preferred(in: $0, provider: other) }.map { ChatModelRef(provider: other.id, model: $0.id) }
            }
        }
    }

    /// Asks each provider for its models, once, for the model picker.
    func loadModels() async {
        for provider in providers where models[provider.id] == nil {
            do {
                models[provider.id] = try await client(for: provider).models()
                modelErrors[provider.id] = nil
            } catch {
                modelErrors[provider.id] = error.localizedDescription
            }
        }
    }

    func client(for provider: ChatProvider) -> ChatClient {
        ChatClient(provider: provider, key: ChatKeychain.key(for: provider.id))
    }

    /// The name of the model in use, as the picker shows it.
    var modelName: String? { model.map(name(of:)) }

    /// A model's name, as its provider lists it.
    func name(of model: ChatModelRef) -> String {
        models[model.provider]?.first { $0.id == model.model }?.name ?? model.model
    }

    /// The model a provider is first used with: its best known one, else
    /// the first it lists.
    static func preferred(in list: [ChatModelInfo], provider: ChatProvider) -> ChatModelInfo? {
        let wanted = ["claude-opus-5-6", "claude-sonnet-5-6", "gpt-5", "gemini-3-pro", "mistral-large-latest"]
        for id in wanted {
            if let match = list.first(where: { $0.id == id || $0.id.hasPrefix(id + "-") }) { return match }
        }
        return list.first
    }

    /// Whether changes are written: not those a scripted run makes.
    private var keeps: Bool { !ScriptedRun.isActive }

    private func save<T: Encodable>(_ value: T?, as key: String) {
        guard keeps else { return }
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
