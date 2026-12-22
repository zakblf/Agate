import Foundation
import Observation
import VaultKit

/// What the person set for AI in Agate, the same in every window and vault:
/// whether it is on at all, the apps of this Mac and the providers the chat
/// can answer with, the model it uses, and whether changes wait for them.
///
/// Off, nothing of AI shows: no chat, no button, and nothing is sent. The
/// apps, providers and keys stay, so turning it back on finds them.
///
/// Agate looks for apps on this Mac only once the person allowed it, and
/// forgets what it found once they stop it. An app they added themselves is
/// theirs to remove.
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

    /// The apps the person added, which answer with their own account.
    private(set) var addedApps: [CLITool] {
        didSet { save(addedApps, as: "ai.agents") }
    }

    /// Whether the person lets Agate look for apps on this Mac.
    private(set) var findsApps: Bool {
        didSet { if keeps { defaults.set(findsApps, forKey: "ai.findsApps") } }
    }
    /// The apps it found, the last time it looked, and when that was.
    private(set) var foundApps: [CLITool] {
        didSet { save(foundApps, as: "ai.foundApps") }
    }
    private(set) var lastLook: Date? {
        didSet { save(lastLook, as: "ai.lastLook") }
    }
    private(set) var isLooking = false

    /// Where the person said an app is, by its id: a path or a command.
    private(set) var paths: [String: String] {
        didSet { save(paths, as: "ai.paths") }
    }

    /// The apps and providers turned off, by id: listed, but not used.
    private(set) var turnedOff: Set<String> {
        didSet { save(turnedOff, as: "ai.turnedOff") }
    }

    /// Every app listed, found or added.
    var apps: [CLITool] {
        CLITool.allCases.filter { foundApps.contains($0) || addedApps.contains($0) }
    }

    /// The apps the chat can use.
    var agents: [CLITool] { apps.filter { isOn($0.id) } }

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
        addedApps = Self.load([CLITool].self, "ai.agents") ?? []
        findsApps = defaults.bool(forKey: "ai.findsApps")
        foundApps = Self.load([CLITool].self, "ai.foundApps") ?? []
        lastLook = Self.load(Date.self, "ai.lastLook")
        paths = Self.load([String: String].self, "ai.paths") ?? [:]
        turnedOff = Self.load(Set<String>.self, "ai.turnedOff") ?? []
        model = Self.load(ChatModelRef.self, "ai.model")
        for app in CLITool.allCases { models[app.id] = app.models }
    }

    func isOn(_ source: String) -> Bool { !turnedOff.contains(source) }

    /// Turns an app or a provider on or off; the chat takes another model
    /// when its own goes.
    func setOn(_ isOn: Bool, _ source: String) {
        if isOn { turnedOff.remove(source) } else { turnedOff.insert(source) }
        pickModelIfNeeded()
    }

    func agent(id: String) -> CLITool? {
        agents.first { $0.id == id }
    }

    /// Adds `app`, found at `place` (a path or a command) or, with none,
    /// where Terminal finds it.
    func add(_ app: CLITool, at place: String? = nil) {
        let place = (place ?? "").trimmingCharacters(in: .whitespaces)
        paths[app.id] = place.isEmpty ? nil : place
        if !addedApps.contains(app) { addedApps.append(app) }
        turnedOff.remove(app.id)
        pickModelIfNeeded()
    }

    /// Forgets an app the person added. One Agate finds itself stays
    /// listed while it may look.
    func remove(_ app: CLITool) {
        addedApps.removeAll { $0 == app }
        paths[app.id] = nil
        if !apps.contains(app) { turnedOff.remove(app.id) }
        pickModelIfNeeded()
    }

    /// The person lets Agate look for apps: it looks now, then each time
    /// Settings › AI opens or they ask it to.
    func startFindingApps() async {
        findsApps = true
        await lookForApps()
    }

    func lookForApps() async {
        guard findsApps, !isLooking else { return }
        #if DEBUG || SCRIPTED_RUNS
        if isPreview { return }
        #endif
        isLooking = true
        await CLITool.forgetEnvironment()
        var found: [CLITool] = []
        for app in CLITool.allCases {
            if await app.locate(at: paths[app.id]) != nil { found.append(app) }
        }
        isLooking = false
        // Stopped while it looked.
        guard findsApps else { return }
        foundApps = found
        lastLook = Date()
        pickModelIfNeeded()
    }

    /// Stops looking, and forgets what was found. What the person added,
    /// the chats and the keys stay.
    func stopFindingApps() {
        findsApps = false
        foundApps = []
        lastLook = nil
        turnedOff.subtract(CLITool.allCases.filter { !addedApps.contains($0) }.map(\.id))
        pickModelIfNeeded()
    }

    /// Gives the chat a model of what is on, when it has none or its own
    /// is gone.
    private func pickModelIfNeeded() {
        guard !isReady else { return }
        if let app = agents.first {
            model = ChatModelRef(provider: app.id, model: "default")
            return
        }
        model = nil
        for provider in providers where isOn(provider.id) {
            guard let list = models[provider.id], let info = Self.preferred(in: list, provider: provider) else { continue }
            model = ChatModelRef(provider: provider.id, model: info.id)
            return
        }
    }

    func provider(id: String) -> ChatProvider? {
        providers.first { $0.id == id }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: providers and agents as if added, no key asked.
    @ObservationIgnored var isPreview = false

    func preview(providers: [ChatProvider], apps: [CLITool], models: [String: [ChatModelInfo]], model: ChatModelRef?) {
        isPreview = true
        self.providers = providers
        findsApps = !apps.isEmpty
        foundApps = apps
        addedApps = []
        turnedOff = []
        lastLook = apps.isEmpty ? nil : Date()
        self.models = models
        for app in CLITool.allCases { self.models[app.id] = app.models }
        self.model = model
    }
    #endif

    /// Whether the chat has a model to answer with.
    var isReady: Bool {
        guard let model, isOn(model.provider) else { return false }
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
        turnedOff.remove(provider.id)
        if !isReady, let first = Self.preferred(in: list, provider: provider) {
            model = ChatModelRef(provider: provider.id, model: first.id)
        }
    }

    func remove(_ provider: ChatProvider) {
        try? ChatKeychain.setKey(nil, for: provider.id)
        providers.removeAll { $0.id == provider.id }
        models[provider.id] = nil
        turnedOff.remove(provider.id)
        pickModelIfNeeded()
    }

    /// Asks each provider for its models, once, for the model picker.
    func loadModels() async {
        for provider in providers where isOn(provider.id) && models[provider.id] == nil {
            do {
                models[provider.id] = try await client(for: provider).models()
                modelErrors[provider.id] = nil
            } catch {
                modelErrors[provider.id] = error.localizedDescription
            }
        }
        pickModelIfNeeded()
    }

    func client(for provider: ChatProvider) -> ChatClient {
        ChatClient(provider: provider, key: ChatKeychain.key(for: provider.id))
    }

    /// What the chat can answer with: the apps, then the providers on.
    var sources: [ModelSource] {
        agents.map { ModelSource(id: $0.id, name: $0.name) }
            + providers.filter { isOn($0.id) }.map { ModelSource(id: $0.id, name: $0.name) }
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

/// What the chat can answer with: an app of this Mac or a provider.
struct ModelSource: Identifiable, Hashable {
    let id: String
    let name: String
}
