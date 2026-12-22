import Foundation
import Observation
import VaultKit

/// The chats of the open vault, kept on this Mac, newest first: what the
/// sidebar lists and the chat opens again. Not in the vault: a chat is
/// kept as a note only when the person saves it as one.
@MainActor
@Observable
final class ChatLibrary {
    private(set) var conversations: [ChatConversation] = []
    @ObservationIgnored private let folder: URL

    /// The chats of the vault whose space is `spaceID`.
    init(spaceID: String) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appending(path: "Agate/Chats/\(spaceID)", directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        conversations = files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(ChatConversation.self, from: Data(contentsOf: $0)) }
            .sorted { $0.updated > $1.updated }
    }

    func save(_ conversation: ChatConversation) {
        guard !conversation.messages.isEmpty else { return }
        conversations.removeAll { $0.id == conversation.id }
        conversations.insert(conversation, at: 0)
        let file = folder.appending(path: conversation.id.uuidString + ".json")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(conversation).write(to: file, options: .atomic)
        } catch {
            // The chat stays in the list until Agate quits.
        }
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: folder.appending(path: id.uuidString + ".json"))
    }
}

/// The chat of one window: the conversation it shows, the answer being
/// written, and the changes waiting for the person.
@MainActor
@Observable
final class ChatSession {
    private(set) var conversation = ChatConversation()
    /// The text of the answer as it streams in, until it is whole.
    private(set) var streaming = ""
    private(set) var isRunning = false
    /// The changes the AI asked for, until the person applies or discards
    /// them.
    private(set) var pending: [ProposedChange] = []
    /// What happened to the last changes asked for, said under them.
    private(set) var decisions: [UUID: Bool] = [:]
    var error: String?
    /// What the person is writing.
    var draft = ""
    /// Whether what the window shows goes with the question.
    var attachesContext = true

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Where the chat is kept as it changes: the open vault's chats.
    @ObservationIgnored private weak var library: ChatLibrary?
    @ObservationIgnored private var approval: CheckedContinuation<Bool, Never>?
    /// The message the pending changes were asked in.
    @ObservationIgnored private var pendingMessage: UUID?

    var isEmpty: Bool { conversation.messages.isEmpty }

    /// Asks the question being written, about what `window` shows.
    func send(in model: AppModel, window: WindowModel) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = AISettings.shared
        guard !text.isEmpty, !isRunning, settings.isOn else { return }
        guard let ref = settings.model, let provider = settings.provider(id: ref.provider) else {
            error = String(localized: "Pick a model first: add a provider in Settings › AI.")
            return
        }
        guard let store = model.store, let index = model.index else { return }
        let tools = AgateTools(store: store, index: index, refreshesIndex: true, history: NoteHistory(store: store))
        let agent = ChatAgent(client: settings.client(for: provider), model: ref.model, tools: tools, asksBeforeChanging: settings.asksBeforeChanging)

        draft = ""
        error = nil
        conversation.model = ref
        conversation.messages.append(ChatMessage(
            role: .user, blocks: [.text(text)], context: attachesContext ? Self.context(of: window) : nil))
        conversation.updated = Date()
        isRunning = true
        streaming = ""
        let messages = conversation.messages
        let id = conversation.id
        library = model.chats

        // Off the main thread: the tools read and write files.
        let work = Task.detached {
            try await agent.respond(to: messages, update: { [weak self] update in
                await self?.receive(update, in: id)
            }, approve: { [weak self] changes in
                await self?.ask(changes) ?? false
            })
        }
        task = Task { [weak self] in
            do {
                try await withTaskCancellationHandler {
                    _ = try await work.value
                } onCancel: {
                    work.cancel()
                }
            } catch is CancellationError {
            } catch {
                self?.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            guard let self, conversation.id == id else { return }
            isRunning = false
            streaming = ""
            library?.save(conversation)
        }
    }

    /// Stops the answer being written. What came already stays.
    func stop() {
        approval?.resume(returning: false)
        approval = nil
        pending = []
        task?.cancel()
    }

    /// Applies or discards the changes waiting.
    func decide(_ apply: Bool) {
        if let pendingMessage { decisions[pendingMessage] = apply }
        pending = []
        approval?.resume(returning: apply)
        approval = nil
    }

    /// An empty chat, the one shown saved first.
    func startNew() {
        leave()
        conversation = ChatConversation()
        decisions = [:]
        error = nil
    }

    func open(_ conversation: ChatConversation) {
        guard conversation.id != self.conversation.id else { return }
        leave()
        self.conversation = conversation
        decisions = [:]
        error = nil
    }

    /// Stops what runs, and keeps the chat as it is, before another shows.
    private func leave() {
        stop()
        isRunning = false
        streaming = ""
        library?.save(conversation)
    }

    /// What the AI sends, for the chat `id`: nothing once another shows.
    private func receive(_ update: ChatAgent.Update, in id: UUID) {
        guard conversation.id == id else { return }
        switch update {
        case .text(let text):
            streaming += text
        case .message(let message):
            streaming = ""
            conversation.messages.append(message)
            conversation.updated = Date()
        }
    }

    private func ask(_ changes: [ProposedChange]) async -> Bool {
        await withCheckedContinuation { continuation in
            approval?.resume(returning: false)
            approval = continuation
            pending = changes
            pendingMessage = conversation.messages.last?.id
        }
    }

    /// What the window shows, as the AI is told it.
    static func context(of window: WindowModel) -> String? {
        guard let base = window.selectedBase else { return "The person is on Home, which lists the whole vault." }
        if let item = window.selectedItem {
            return "The person has the note “\(item.title)” open (path “\(item.id)”), in the base “\(base.name)”."
        }
        if let view = window.currentView {
            return "The person is looking at the base “\(base.name)”, in its view “\(view.name)”."
        }
        return "The person is looking at the base “\(base.name)”."
    }

    /// What the context chip says: the base and its view, or the note.
    static func label(of window: WindowModel) -> String? {
        guard let base = window.selectedBase else { return nil }
        if let item = window.selectedItem { return item.title }
        if let view = window.currentView { return "\(base.name) · \(view.name)" }
        return base.name
    }
}

// MARK: Save as Note

extension ChatSession {
    /// The chat as a note in the base “Chats”, made the first time, then
    /// opened.
    func saveAsNote(in model: AppModel) {
        guard !isEmpty, let store = model.store, let index = model.index else { return }
        let conversation = conversation
        let modelName = conversation.model.map { AISettings.shared.name(of: $0) } ?? ""
        Task {
            do {
                let path = try await Task.detached {
                    try Self.writeNote(conversation, modelName: modelName, store: store, index: index)
                }.value
                if let item = model.item(atPath: path) { model.open(item) }
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    nonisolated static let chatsBase = "Chats"

    nonisolated private static func writeNote(
        _ conversation: ChatConversation, modelName: String, store: VaultStore, index: SearchIndex
    ) throws -> String {
        let tools = AgateTools(store: store, index: index, refreshesIndex: true, history: NoteHistory(store: store))
        if !FileManager.default.fileExists(atPath: store.root.appending(path: chatsBase).path) {
            let config = BaseConfig(icon: "bubble.left.and.text.bubble.right", fields: [
                FieldDefinition(id: "model", name: "Model", type: .text),
            ])
            let settings = try ToolValue.parse(JSONEncoder().encode(config))
            _ = try tools.call("create_base", arguments: ["name": .string(chatsBase), "settings": settings])
        }
        var arguments: [String: ToolValue] = [
            "base": .string(chatsBase),
            "title": .string(conversation.displayTitle),
            "body": .string(transcript(of: conversation)),
        ]
        if !modelName.isEmpty { arguments["properties"] = ["model": .string(modelName)] }
        let result = try tools.call("create_note", arguments: .object(arguments))
        guard let path = result["path"]?.string else { throw ChatError.badResponse }
        return path
    }

    /// The questions and answers, as Markdown: what the tools did is left
    /// out.
    nonisolated static func transcript(of conversation: ChatConversation) -> String {
        conversation.messages.compactMap { message in
            let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return message.role == .user ? "> " + text.replacingOccurrences(of: "\n", with: "\n> ") : text
        }
        .joined(separator: "\n\n")
    }
}
