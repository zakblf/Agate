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
    /// What a command-line agent does as it answers, one line each.
    private(set) var liveSteps: [String] = []
    /// Why a command-line agent has nothing to show yet.
    private(set) var waiting: String?
    /// The files a command-line agent asked to change, not being allowed
    /// to: the person lets it, or not.
    private(set) var agentEdits: AgentEdits?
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
        guard let ref = settings.model, settings.provider(id: ref.provider) != nil || settings.agent(id: ref.provider) != nil else {
            error = String(localized: "Pick a model first: add a provider in Settings › AI.")
            return
        }
        guard let store = model.store, let index = model.index else { return }
        draft = ""
        error = nil
        agentEdits = nil
        conversation.model = ref
        conversation.messages.append(ChatMessage(
            role: .user, blocks: [.text(text)], context: attachesContext ? Self.context(of: window) : nil))
        conversation.updated = Date()
        library = model.chats

        if let tool = settings.agent(id: ref.provider) {
            askAgent(tool, model: ref.model, vault: store.root, canEdit: !settings.asksBeforeChanging)
            return
        }
        guard let provider = settings.provider(id: ref.provider) else { return }
        let tools = AgateTools(store: store, index: index, refreshesIndex: true, history: NoteHistory(store: store))
        let agent = ChatAgent(client: settings.client(for: provider), model: ref.model, tools: tools, asksBeforeChanging: settings.asksBeforeChanging)
        let messages = conversation.messages
        let id = conversation.id
        // Off the main thread: the tools read and write files.
        run(Task.detached { [weak self] in
            try await agent.respond(to: messages, update: { [weak self] update in
                await self?.receive(update, in: id)
            }, approve: { [weak self] changes in
                await self?.ask(changes) ?? false
            })
        })
    }

    /// Waits on `work`, the answer to the chat shown, then keeps the chat.
    private func run(_ work: Task<Void, any Error>) {
        let id = conversation.id
        isRunning = true
        streaming = ""
        liveSteps = []
        waiting = nil
        task = Task { [weak self] in
            do {
                try await withTaskCancellationHandler {
                    try await work.value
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
            liveSteps = []
            library?.save(conversation)
        }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: a chat shown as if it had been had.
    func preview(_ conversation: ChatConversation, pending: [ProposedChange] = [], draft: String = "") {
        self.conversation = conversation
        self.pending = pending
        self.draft = draft
        pendingMessage = conversation.messages.last?.id
    }
    #endif

    /// Stops the answer being written. What came already stays.
    func stop() {
        agentEdits = nil
        approval?.resume(returning: false)
        approval = nil
        pending = []
        task?.cancel()
    }

    /// Applies or discards the changes waiting.
    func decide(_ apply: Bool) {
        if let edits = agentEdits {
            decideAgent(edits, apply: apply)
            return
        }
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
        guard let path = result["path"]?.string else { throw ChatError.badResponse("The note was not made.") }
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

// MARK: Command-line agents

/// The files a command-line agent wants to change, and with what it asked.
struct AgentEdits: Sendable {
    var tool: CLITool
    var model: String
    var vault: URL
    var files: [String]
    /// The message it asked in.
    var message: UUID
}

extension ChatSession {
    /// Asks Claude Code or Codex the last question, in the vault's folder.
    fileprivate func askAgent(_ tool: CLITool, model: String, vault: URL, canEdit: Bool, prompt: String? = nil) {
        let session = conversation.agentSession.flatMap { saved -> String? in
            saved.hasPrefix(tool.id + ":") ? String(saved.dropFirst(tool.id.count + 1)) : nil
        }
        var question = prompt ?? ""
        if prompt == nil, let last = conversation.messages.last {
            question = (last.context.map { "<context>\($0)</context>\n\n" } ?? "") + last.text
            // Begun with another model: the agent reads what came before.
            if session == nil, conversation.messages.count > 1 {
                let before = ChatConversation(messages: Array(conversation.messages.dropLast()))
                question = "The conversation so far:\n\n" + Self.transcript(of: before) + "\n\n" + question
            }
        }
        let id = conversation.id
        run(Task.detached { [weak self] in
            guard let executable = await tool.locate() else {
                throw ChatError.service(status: 0, message: String(localized: "\(tool.name) isn't installed on this Mac, or isn't where Terminal finds it."))
            }
            let agent = CLIAgent(tool: tool, executable: executable, environment: await CLITool.shellEnvironment(),
                                 vault: vault, model: model, canEdit: canEdit)
            let answer = try await agent.respond(to: question, session: session) { [weak self] update in
                await self?.receiveAgent(update, in: id)
            }
            await self?.finishAgent(answer, tool: tool, model: model, vault: vault, canEdit: canEdit, in: id)
        })
    }

    private func receiveAgent(_ update: CLIAgent.Update, in id: UUID) {
        guard conversation.id == id else { return }
        waiting = nil
        switch update {
        case .text(let text): streaming += text
        case .step(let step): liveSteps.append(step)
        case .waiting(let why): waiting = why
        }
    }

    private func finishAgent(_ answer: CLIAgent.Answer, tool: CLITool, model: String, vault: URL, canEdit: Bool, in id: UUID) {
        guard conversation.id == id else { return }
        let message = ChatMessage(role: .assistant, blocks: [.text(answer.text)], steps: answer.steps.isEmpty ? nil : answer.steps)
        conversation.messages.append(message)
        if let session = answer.session { conversation.agentSession = tool.id + ":" + session }
        conversation.updated = Date()
        streaming = ""
        if !canEdit, !answer.deniedEdits.isEmpty {
            var seen = Set<String>()
            let files = answer.deniedEdits.filter { seen.insert($0).inserted }
            agentEdits = AgentEdits(tool: tool, model: model, vault: vault, files: files, message: message.id)
        }
    }

    /// Lets the agent make the changes it asked to, this once, or not.
    fileprivate func decideAgent(_ edits: AgentEdits, apply: Bool) {
        agentEdits = nil
        decisions[edits.message] = apply
        guard apply else { return }
        askAgent(edits.tool, model: edits.model, vault: edits.vault, canEdit: true,
                 prompt: "The person allowed the changes. Make them now, as you said, then say briefly what you changed.")
    }
}
