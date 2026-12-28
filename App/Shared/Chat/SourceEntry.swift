import SwiftUI
import VaultKit

/// What the chat can answer with, being added or changed in Settings › AI,
/// on its own row of the list: where an app of the Mac is, a provider's
/// key, or a server's address. It is tried before it is kept.
@MainActor
@Observable
final class SourceEntry {
    enum Kind {
        #if os(macOS)
        case app(CLITool)
        #endif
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
        #if os(macOS)
        case .app(let app):
            text = AISettings.shared.paths[app.id] ?? ""
            isAsking = isChanging
        #endif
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
        Server(name: "Ollama", address: URL(string: "http://\(host):11434/v1")!),
        Server(name: "LM Studio", address: URL(string: "http://\(host):1234/v1")!),
    ]

    #if os(macOS)
    static let host = "localhost"
    #else
    /// To be replaced by the name of the person's Mac.
    static let host = "my-mac.local"
    #endif

    struct Server {
        let name: String
        let address: URL
    }

    /// A server to add. Without a name, it takes its host's.
    static func server(name: String = "", address: URL = URL(string: "http://\(host)")!) -> SourceEntry {
        SourceEntry(.server(.custom(name: name, baseURL: address)))
    }

    var source: ModelSource {
        switch kind {
        #if os(macOS)
        case .app(let app): app.source
        #endif
        case .key(let provider), .server(let provider): provider.source
        }
    }

    #if os(macOS)
    var isApp: Bool { if case .app = kind { true } else { false } }
    #endif
    var isKey: Bool { if case .key = kind { true } else { false } }
    var isServer: Bool { if case .server = kind { true } else { false } }

    var canSave: Bool {
        guard !isTrying else { return false }
        return switch kind {
        #if os(macOS)
        case .app: true
        #endif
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

    /// What went wrong, or nil once it is kept.
    private func tryIt() async -> String? {
        switch kind {
        #if os(macOS)
        case .app(let app):
            await CLITool.forgetEnvironment()
            let place = await app.locate(at: text)
            guard !Task.isCancelled else { return nil }
            guard place != nil else {
                isAsking = true
                return trimmedText.isEmpty ? String(localized: "\(app.name) isn't where Terminal finds it. Say where it is.")
                    : String(localized: "\(app.name) isn't there.")
            }
            AISettings.shared.add(app, at: text)
            return nil
        #endif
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
    }

    private func add(_ provider: ChatProvider, key: String) async -> String? {
        do {
            try await AISettings.shared.add(provider, key: key)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The server's address, once it is one.
    private var address: URL? {
        guard let url = URL(string: trimmedText), ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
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

    #if os(macOS)
    private static let height = Theme.controlHeight
    #else
    private static let height = Theme.buttonSize
    #endif

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ModelLogo(source: entry.source)
                .frame(height: Self.height)
            if entry.isAsking {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        field
                            .focused($isTyping)
                        #if os(macOS)
                        if entry.isApp {
                            Button("Choose…", action: choose)
                                .buttonBorderShape(.capsule)
                        }
                        #endif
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
                .frame(height: Self.height)
            }
            HStack(spacing: 6) {
                DiscButton(symbol: "xmark", help: String(localized: "Cancel"), isProminent: false, action: close)
                if entry.isAsking {
                    DiscButton(symbol: "checkmark", help: String(localized: "Save"), action: save)
                        .opacity(entry.isTrying ? 0 : entry.canSave ? 1 : 0.35)
                        .disabled(!entry.canSave)
                        .overlay { if entry.isTrying { ProgressView().controlSize(.small) } }
                }
            }
            .frame(height: Self.height)
        }
        #if os(macOS)
        .onExitCommand(perform: close)
        #endif
    }

    @ViewBuilder
    private var field: some View {
        switch entry.kind {
        #if os(macOS)
        case .app: TextField("Path or command", text: $entry.text)
        #endif
        case .key(let provider): SecureField("Paste your \(provider.name) key", text: $entry.text)
        case .server:
            TextField("Address", text: $entry.text)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
        }
    }

    private func save() { entry.save(done: close) }

    #if os(macOS)
    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        // Where these are installed is often hidden: ~/.local/bin.
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        entry.text = url.path
        save()
    }
    #endif
}

/// Under the list while something is added to it: what went wrong, and
/// where a key is made or that a server asks for one.
struct SourceEntryNote: View {
    let entry: SourceEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem = entry.problem {
                Text(problem)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #if os(iOS)
            if entry.isServer {
                Text("Your Mac's name is in its Settings › General › Sharing. The server must be open to your network.")
                    .foregroundStyle(Theme.secondaryText)
            }
            #endif
            if let page = entry.keyPage {
                Link("Get a key from \(entry.source.name)", destination: page)
                    .foregroundStyle(.primary)
            } else if entry.isServer, !entry.asksServerKey {
                Button("Add a Key…") { entry.asksServerKey = true }
                    .buttonStyle(.plain)
            }
        }
        .font(Theme.small)
        .padding(.horizontal, 4)
    }
}
