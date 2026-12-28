import Foundation
import Observation
import VaultKit

/// What the person set for AI in Agate, the same in every window and vault:
/// whether it is on at all, the providers and, on the Mac, the apps the chat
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
        didSet { if keeps { defaults.set(asksBeforeChanging, forKey: "ai.asksBeforeChanging") } }
    }

    /// The providers added, in the order they were. Their keys are in the
    /// keychain.
    private(set) var providers: [ChatProvider] {
        didSet { save(providers, as: "ai.providers") }
    }

    /// The apps and providers turned off, by id: listed, but not used.
    private(set) var turnedOff: Set<String> {
        didSet { save(turnedOff, as: "ai.turnedOff") }
    }

    #if os(macOS)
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

    /// Every app listed, found or added.
    var apps: [CLITool] {
        CLITool.allCases.filter { foundApps.contains($0) || addedApps.contains($0) }
    }

    /// The apps the chat can use.
    var agents: [CLITool] { apps.filter { isOn($0.id) } }
    #endif

    /// The model the chat uses: the last one picked.
    var model: ChatModelRef? {
        didSet { save(model, as: "ai.model") }
    }

    /// The models each app and provider offers, by its id: as it last said,
    /// so the list is there at once.
    private(set) var models: [String: [ChatModelInfo]] {
        didSet { save(models, as: "ai.models") }
    }
    /// What went wrong asking a provider for its models.
    private(set) var modelErrors: [String: String] = [:]
    /// Those asked for their models since Agate opened.
    @ObservationIgnored private var asked: Set<String> = []

    /// The models the person starred, the last one last.
    private(set) var favorites: [ChatModelRef] {
        didSet { save(favorites, as: "ai.favorites") }
    }

    /// How hard each model was asked to think; the others think as they do.
    private(set) var efforts: [ChatModelRef: String] {
        didSet { save(efforts, as: "ai.efforts") }
    }

    private init() {
        isOn = defaults.object(forKey: "ai.isOn") as? Bool ?? true
        asksBeforeChanging = defaults.object(forKey: "ai.asksBeforeChanging") as? Bool ?? true
        // A service is as Agate knows it now, not as it was when added.
        providers = (Self.load([ChatProvider].self, "ai.providers") ?? []).map { added in
            ChatProvider.presets.first { $0.id == added.id } ?? added
        }
        turnedOff = Self.load(Set<String>.self, "ai.turnedOff") ?? []
        model = Self.load(ChatModelRef.self, "ai.model")
        favorites = Self.load([ChatModelRef].self, "ai.favorites") ?? []
        efforts = Self.load([ChatModelRef: String].self, "ai.efforts") ?? [:]
        var known = Self.load([String: [ChatModelInfo]].self, "ai.models") ?? [:]
        #if os(macOS)
        addedApps = Self.loadApps("ai.agents")
        findsApps = defaults.bool(forKey: "ai.findsApps")
        foundApps = Self.loadApps("ai.foundApps")
        lastLook = Self.load(Date.self, "ai.lastLook")
        paths = Self.load([String: String].self, "ai.paths") ?? [:]
        known.merge(CLITool.allCases.map { ($0.id, $0.models) }) { said, _ in said }
        #endif
        models = known
    }

    func isOn(_ source: String) -> Bool { !turnedOff.contains(source) }

    /// Turns an app or a provider on or off; the chat takes another model
    /// when its own goes.
    func setOn(_ isOn: Bool, _ source: String) {
        if isOn { turnedOff.remove(source) } else { turnedOff.insert(source) }
        pickModelIfNeeded()
    }

    /// Gives the chat a model of what is on, when it has none or its own
    /// is gone.
    private func pickModelIfNeeded() {
        guard !isReady else { return }
        model = sources.lazy.compactMap { source in
            Self.preferred(in: self.models[source.id] ?? []).map { ChatModelRef(provider: source.id, model: $0.id) }
        }.first
    }

    func provider(id: String) -> ChatProvider? {
        providers.first { $0.id == id }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: providers and agents as if added, no key asked.
    @ObservationIgnored var isPreview = false

    func preview(providers: [ChatProvider], models: [String: [ChatModelInfo]], model: ChatModelRef?,
                 favorites: [ChatModelRef] = [], efforts: [ChatModelRef: String] = [:]) {
        isPreview = true
        self.providers = providers
        turnedOff = []
        self.models = models
        self.model = model
        self.favorites = favorites
        self.efforts = efforts
    }
    #endif

    /// Whether the chat has a model to answer with. A provider listed has
    /// its key: one gone from the keychain since is said at the question.
    var isReady: Bool {
        model.map { model in sources.contains { $0.id == model.provider } } ?? false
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
        pickModelIfNeeded()
    }

    func remove(_ provider: ChatProvider) {
        try? ChatKeychain.setKey(nil, for: provider.id)
        providers.removeAll { $0.id == provider.id }
        models[provider.id] = nil
        modelErrors[provider.id] = nil
        asked.remove(provider.id)
        turnedOff.remove(provider.id)
        pickModelIfNeeded()
    }

    /// Asks each app and provider for its models, all at once, once since
    /// Agate opened: what they offer changes, and by account.
    func loadModels() async {
        // Off, nothing is asked of anyone.
        guard isOn else { return }
        #if DEBUG || SCRIPTED_RUNS
        if isPreview { return }
        #endif
        await withTaskGroup(of: Void.self) { group in
            #if os(macOS)
            for app in agents where asked.insert(app.id).inserted { group.addTask { await self.askModels(of: app) } }
            #endif
            for provider in providers where isOn(provider.id) && asked.insert(provider.id).inserted {
                group.addTask { await self.askModels(of: provider) }
            }
        }
        pickModelIfNeeded()
    }

    private func askModels(of provider: ChatProvider) async {
        do {
            models[provider.id] = try await client(for: provider).models()
            modelErrors[provider.id] = nil
        } catch {
            modelErrors[provider.id] = error.localizedDescription
            asked.remove(provider.id)
        }
    }

    func client(for provider: ChatProvider) -> ChatClient {
        ChatClient(provider: provider, key: ChatKeychain.key(for: provider.id))
    }

    /// What the chat can answer with: the apps, then the providers on.
    var sources: [ModelSource] {
        let services = providers.filter { isOn($0.id) }.map(\.source)
        #if os(macOS)
        return agents.map(\.source) + services
        #else
        return services
        #endif
    }

    func info(of model: ChatModelRef) -> ChatModelInfo? {
        models[model.provider]?.first { $0.id == model.model }
    }

    /// The effort picked for `model`, while it still has it.
    func effort(of model: ChatModelRef) -> String? {
        efforts[model].flatMap { info(of: model)?.efforts.contains($0) == true ? $0 : nil }
    }

    /// Nil leaves the model to its own.
    func setEffort(_ effort: String?, of model: ChatModelRef) { efforts[model] = effort }

    func toggleFavorite(_ model: ChatModelRef) {
        if let index = favorites.firstIndex(of: model) { favorites.remove(at: index) } else { favorites.append(model) }
    }

    /// The model in use and how hard it thinks, when that was picked.
    var modelTitle: String? {
        model.map { model in
            [name(of: model), effort(of: model).map(ModelPicker.title(ofEffort:))].compactMap(\.self).joined(separator: " · ")
        }
    }

    /// A model's name, as its provider lists it.
    func name(of model: ChatModelRef) -> String {
        info(of: model)?.name ?? model.model
    }

    /// The model an app or a provider is first used with: its own choice,
    /// or the newest of its main family, which are listed first, else the
    /// first it lists.
    private static func preferred(in list: [ChatModelInfo]) -> ChatModelInfo? {
        let families = ["claude-opus", "gpt-", "gemini-", "mistral-large"]
        return list.first(where: \.isDefault)
            ?? list.first { model in families.contains { model.id.hasPrefix($0) } } ?? list.first
    }

    // MARK: The apps of this Mac

    #if os(macOS)
    func agent(id: String) -> CLITool? {
        agents.first { $0.id == id }
    }

    /// Adds `app`, found at `place` (a path or a command) or, with none,
    /// where Terminal finds it.
    func add(_ app: CLITool, at place: String? = nil) {
        let place = (place ?? "").trimmingCharacters(in: .whitespaces)
        paths[app.id] = place.isEmpty ? nil : place
        // Elsewhere, it may have other models.
        asked.remove(app.id)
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
        guard isOn, findsApps, !isLooking else { return }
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

    /// Looks for apps again, and asks each what models it has now.
    func refresh() async {
        asked = []
        await lookForApps()
        await loadModels()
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

    /// An app that can't say keeps the names it is known to take.
    private func askModels(of app: CLITool) async {
        guard let list = try? await app.askModels(at: paths[app.id]), !list.isEmpty else { return }
        models[app.id] = list
        // The app's own choice is now known by its name.
        if model?.provider == app.id, let id = model?.model, !list.contains(where: { $0.id == id }),
           let standard = list.first(where: \.isDefault) ?? list.first {
            model = ChatModelRef(provider: app.id, model: standard.id)
        }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: `apps` as if found, after `preview`.
    func previewApps(_ apps: [CLITool]) {
        findsApps = !apps.isEmpty
        foundApps = apps
        addedApps = []
        lastLook = apps.isEmpty ? nil : Date()
        models.merge(CLITool.allCases.map { ($0.id, $0.models) }) { given, _ in given }
    }
    #endif
    #endif

    // MARK: Kept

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

    #if os(macOS)
    /// Without the apps Agate no longer knows, such as Gemini CLI.
    private static func loadApps(_ key: String) -> [CLITool] {
        (load([String].self, key) ?? []).compactMap(CLITool.init(rawValue:))
    }
    #endif

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

/// What the chat can answer with: an app of this Mac or a provider.
struct ModelSource: Identifiable, Hashable {
    /// Where its answers come from: an app of this Mac with the person's
    /// account, a service with their key, or a server of theirs.
    enum Kind { case app, api, local }

    let id: String
    let name: String
    let kind: Kind
}

#if os(macOS)
extension CLITool {
    var source: ModelSource { ModelSource(id: id, name: name, kind: .app) }
}
#endif

extension ChatProvider {
    var source: ModelSource {
        ModelSource(id: id, name: name, kind: Self.presets.contains { $0.id == id } ? .api : .local)
    }
}
