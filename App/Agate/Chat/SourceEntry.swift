import SwiftUI
import VaultKit

/// What the chat can answer with, being added or changed in Settings › AI,
/// on its own row of the list: where an app is, a provider's key, or a
/// server's address. It is tried before it is kept.
@MainActor
@Observable
final class SourceEntry {
    enum Kind {
        case app(CLITool)
        case key(ChatProvider)
        case server(ChatProvider)
    }

    let kind: Kind
    /// The key, the address, or where the app is: a path or a command.
    var text: String
    /// A server's key, when it asks for one.
    var serverKey = ""
    var asksServerKey = false
    /// Whether something is to be typed: not for an app until Terminal
    /// doesn't find it.
    private(set) var isAsking: Bool
    private(set) var isTrying = false
    private(set) var problem: String?
    @ObservationIgnored private var trial: Task<Void, Never>?

    init(_ kind: Kind, isChanging: Bool = false) {
        self.kind = kind
        switch kind {
        case .app(let app):
            text = AISettings.shared.paths[app.id] ?? ""
            isAsking = isChanging
        case .key:
            text = ""
            isAsking = true
        case .server(let provider):
            text = provider.baseURL.absoluteString
            asksServerKey = provider.needsKey
            isAsking = true
        }
    }

    /// The servers Add Server… names, each at the address it starts with.
    static let servers = [
        Server(name: "Ollama", address: URL(string: "http://localhost:11434/v1")!),
        Server(name: "LM Studio", address: URL(string: "http://localhost:1234/v1")!),
    ]

    struct Server {
        let name: String
        let address: URL
    }

    /// A server to add. Without a name, it takes its host's.
    static func server(name: String = "", address: URL = URL(string: "http://localhost")!) -> SourceEntry {
        SourceEntry(.server(.custom(name: name, baseURL: address)))
    }

    var source: ModelSource {
        switch kind {
        case .app(let app): ModelSource(id: app.id, name: app.name)
        case .key(let provider), .server(let provider): ModelSource(id: provider.id, name: provider.name)
        }
    }

    var canSave: Bool {
        guard !isTrying else { return false }
        return switch kind {
        case .app: true
        case .key: !trimmedText.isEmpty
        case .server: address != nil
        }
    }

    /// Tries it, keeps it, then calls `done`; or says what went wrong.
    func save(done: @escaping () -> Void) {
        guard canSave else { return }
        isTrying = true
        problem = nil
        trial = Task {
            let problem = await tryIt()
            guard !Task.isCancelled else { return }
            isTrying = false
            self.problem = problem
            if problem == nil { done() }
        }
    }

    func cancel() { trial?.cancel() }

    /// Whether the Claude app may have what is looked for: only said, as
    /// Agate doesn't look there until asked to.
    var canUseClaudeApp: Bool {
        guard case .app(.claudeCode) = kind else { return false }
        return isAsking && !isTrying && trimmedText != CLITool.claudeApp
    }

    /// What went wrong, or nil once it is kept.
    private func tryIt() async -> String? {
        let settings = AISettings.shared
        switch kind {
        case .app(let app):
            await CLITool.forgetEnvironment()
            let place = await app.locate(at: text)
            guard !Task.isCancelled else { return nil }
            guard place != nil else {
                isAsking = true
                return trimmedText.isEmpty ? String(localized: "\(app.name) isn't where Terminal finds it. Say where it is.")
                    : String(localized: "\(app.name) isn't there.")
            }
            settings.add(app, at: text)
        case .key(let provider):
            return await add(provider, key: trimmedText)
        case .server(var provider):
            guard let address else { return nil }
            let key = serverKey.trimmingCharacters(in: .whitespacesAndNewlines)
            provider.baseURL = address
            provider.needsKey = asksServerKey
            if provider.name.isEmpty { provider.name = address.host() ?? String(localized: "Server") }
            // Left empty, the key it had stays.
            return await add(provider, key: asksServerKey && key.isEmpty ? ChatKeychain.key(for: provider.id) ?? "" : key)
        }
        return nil
    }

    private func add(_ provider: ChatProvider, key: String) async -> String? {
        do {
            try await AISettings.shared.add(provider, key: key)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The server's address, once it is one.
    private var address: URL? {
        guard let url = URL(string: trimmedText), url.scheme?.hasPrefix("http") == true, url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Where a key is made, on the provider's site.
    var keyPage: URL? {
        guard case .key(let provider) = kind else { return nil }
        return switch provider.id {
        case "anthropic": URL(string: "https://console.anthropic.com/settings/keys")
        case "openai": URL(string: "https://platform.openai.com/api-keys")
        case "google": URL(string: "https://aistudio.google.com/apikey")
        case "mistral": URL(string: "https://console.mistral.ai/api-keys")
        case "openrouter": URL(string: "https://openrouter.ai/keys")
        default: nil
        }
    }
}

/// The entry's row, where it will be listed: its logo, what to type, then
/// Cancel and Save, as a shortcut is written in the chat.
struct SourceEntryRow: View {
    @Bindable var entry: SourceEntry
    let close: () -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ModelLogo(source: entry.source)
                .frame(height: Theme.controlHeight)
            if entry.isAsking {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        field
                            .focused($isTyping)
                        if case .app = entry.kind {
                            Button("Choose…", action: choose)
                                .buttonBorderShape(.capsule)
                        }
                    }
                    if entry.asksServerKey {
                        SecureField("API Key", text: $entry.serverKey)
                    }
                }
                .textFieldStyle(.gray)
                .onSubmit(save)
                .onAppear { isTyping = true }
            } else {
                HStack(spacing: 8) {
                    Text(entry.source.name)
                    Text("Checking…")
                        .font(Theme.small)
                        .foregroundStyle(Theme.secondaryText)
                    Spacer(minLength: 0)
                }
                .frame(height: Theme.controlHeight)
            }
            HStack(spacing: 6) {
                button("xmark", String(localized: "Cancel"), ink: .primary, fill: Theme.fill, action: close)
                if entry.isAsking {
                    button("checkmark", String(localized: "Save"), ink: Theme.onAccent, fill: Theme.accent, action: save)
                        .opacity(entry.isTrying ? 0 : entry.canSave ? 1 : 0.35)
                        .disabled(!entry.canSave)
                        .overlay { if entry.isTrying { ProgressView().controlSize(.small) } }
                }
            }
            .frame(height: Theme.controlHeight)
        }
        .onExitCommand(perform: close)
    }

    @ViewBuilder
    private var field: some View {
        switch entry.kind {
        case .app: TextField("Path or command", text: $entry.text)
        case .key(let provider): SecureField("Paste your \(provider.name) key", text: $entry.text)
        case .server: TextField("Address", text: $entry.text)
        }
    }

    private func button(_ symbol: String, _ help: String, ink: Color, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 24, height: 24)
                .background(fill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func save() { entry.save(done: close) }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        // Where these are installed is often hidden: ~/.local/bin.
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        entry.text = url.path
        save()
    }
}

/// Under the list while something is added to it: what went wrong, and
/// where a key is made or that a server asks for one.
struct SourceEntryNote: View {
    let entry: SourceEntry
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem = entry.problem {
                Text(problem)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let page = entry.keyPage {
                Link("Get a key from \(entry.source.name)", destination: page)
                    .foregroundStyle(.primary)
            } else if case .server = entry.kind, !entry.asksServerKey {
                Button("Add a Key…") { entry.asksServerKey = true }
                    .buttonStyle(.plain)
            } else if entry.canUseClaudeApp {
                Button("Use the One in the Claude App") {
                    entry.text = CLITool.claudeApp
                    entry.save(done: close)
                }
                .buttonStyle(.plain)
            }
        }
        .font(Theme.small)
        .padding(.horizontal, 4)
    }
}
