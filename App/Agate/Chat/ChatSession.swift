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
        // Where it was, when only looked at again.
        let place = conversations.firstIndex { $0.updated <= conversation.updated } ?? conversations.endIndex
        conversations.insert(conversation, at: place)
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
    /// What the last answer changed in the vault, until the next question.
    private(set) var changed: ChangedNotes?
    /// What the person is writing, with the bases and notes it names.
    var draft = ChatDraft()
    /// What “@” proposes in it.
    let picker = MentionPicker()
    /// The shortcuts “/” proposes in it.
    let shortcuts = ShortcutPicker()
    /// The models the robot lists.
    let models = ModelPicker()
    /// The list of every chat, and its search.
    let history = ChatHistory()
    /// The shortcut being made or changed, in the field's place.
    var editing: ChatShortcut?
    /// What the window shows, which a new question begins with.
    private(set) var shown: ChatMention?

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Where the chat is kept as it changes: the open vault's chats.
    @ObservationIgnored private weak var library: ChatLibrary?
    @ObservationIgnored private var approval: CheckedContinuation<Bool, Never>?
    /// The vault before the answer being written could change it.
    @ObservationIgnored private var checkpoint: VaultCheckpoint?
    /// The message the pending changes were asked in.
    @ObservationIgnored private var pendingMessage: UUID?

    var isEmpty: Bool { conversation.messages.isEmpty }

    /// Follows what the window shows: a question not begun yet names it
    /// already. One begun, or whose name was taken out, stays as it is.
    func follow(_ mention: ChatMention?) {
        guard mention != shown else { return }
        shown = mention
        if !draft.hasQuestion, draft.mentions.count <= 1 { begin() }
    }

    /// The field as a new question finds it.
    private func begin() {
        draft = shown.map(ChatDraft.init(mention:)) ?? ChatDraft()
    }

    /// The field with nothing asked in it.
    func resetDraft() {
        if isEmpty { begin() } else { draft = ChatDraft() }
    }

    /// Asks the question being written, about what it names.
    func send(in model: AppModel, window: WindowModel) {
        let mentions = draft.mentions
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = AISettings.shared
        guard draft.hasQuestion, !isRunning, settings.isOn else { return }
        guard let ref = settings.model, settings.isOn(ref.provider),
              settings.provider(id: ref.provider) != nil || settings.agent(id: ref.provider) != nil else {
            error = String(localized: "Pick a model first: connect one in Settings › AI.")
            return
        }
        guard let store = model.store, let index = model.index else { return }
        draft = ChatDraft()
        error = nil
        agentEdits = nil
        changed = nil
        conversation.model = ref
        conversation.messages.append(ChatMessage(
            role: .user, blocks: [.text(text)], context: Self.context(of: mentions, in: window),
            mentions: mentions.isEmpty ? nil : mentions))
        conversation.updated = Date()
        library = model.chats

        if let tool = settings.agent(id: ref.provider) {
            askAgent(tool, model: ref.model, effort: settings.effort(of: ref), store: store, canEdit: !settings.asksBeforeChanging)
            return
        }
        guard let provider = settings.provider(id: ref.provider) else { return }
        let tools = AgateTools(store: store, index: index, refreshesIndex: true, history: NoteHistory(store: store))
        let agent = ChatAgent(client: settings.client(for: provider), model: ref.model, effort: settings.effort(of: ref),
                              tools: tools, asksBeforeChanging: settings.asksBeforeChanging)
        let messages = conversation.messages
        let id = conversation.id
        let asks = settings.asksBeforeChanging
        // Off the main thread: the tools read and write files.
        run(in: store, Task.detached { [weak self] in
            if !asks { await self?.keepCheckpoint(VaultCheckpoint(of: store), in: id) }
            try await agent.respond(to: messages, update: { [weak self] update in
                await self?.receive(update, in: id)
            }, approve: { [weak self] changes in
                guard await self?.ask(changes) == true else { return false }
                if await self?.checkpoint == nil { await self?.keepCheckpoint(VaultCheckpoint(of: store), in: id) }
                return true
            })
        })
    }

    /// Waits on `work`, the answer to the chat shown, then keeps the chat,
    /// and what it changed in the vault to undo it.
    private func run(in store: VaultStore, _ work: Task<Void, any Error>) {
        let id = conversation.id
        isRunning = true
        checkpoint = nil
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
            // Stopped or failed, it may have changed notes all the same.
            if let checkpoint {
                let changes = await Task.detached { checkpoint.changes() }.value
                guard conversation.id == id else { return }
                changed = changes.isEmpty ? nil : ChangedNotes(changes: changes, store: store)
            }
            checkpoint = nil
            isRunning = false
            streaming = ""
            liveSteps = []
            library?.save(conversation)
        }
    }

    #if DEBUG || SCRIPTED_RUNS
    /// For screenshots: a chat shown as if it had been had.
    func preview(_ conversation: ChatConversation, pending: [ProposedChange] = [], draft: ChatDraft = ChatDraft()) {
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

    /// Takes back what the last answer changed in the vault.
    func undoChanges() {
        guard let changed, !changed.isUndone, !isRunning else { return }
        self.changed?.isUndone = true
        let id = conversation.id
        Task { [weak self] in
            do {
                let left = try await Task.detached {
                    try VaultCheckpoint.undo(changed.changes, in: changed.store, history: NoteHistory(store: changed.store))
                }.value
                guard let self, conversation.id == id, !left.isEmpty else { return }
                let names = left.map { ChangedNotes.name(of: $0) }.formatted()
                error = String(localized: "Changed again since, and left as is: \(names).")
            } catch {
                self?.changed?.isUndone = false
                self?.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func keepCheckpoint(_ checkpoint: VaultCheckpoint, in id: UUID) {
        guard conversation.id == id else { return }
        self.checkpoint = checkpoint
    }

    /// An empty chat, the one shown saved first.
    func startNew() {
        leave()
        editing = nil
        conversation = ChatConversation()
        decisions = [:]
        error = nil
        begin()
    }

    func open(_ conversation: ChatConversation) {
        guard conversation.id != self.conversation.id else { return }
        leave()
        editing = nil
        self.conversation = conversation
        decisions = [:]
        error = nil
        draft = ChatDraft()
    }

    /// Stops what runs, and keeps the chat as it is, before another shows.
    private func leave() {
        stop()
        isRunning = false
        streaming = ""
        changed = nil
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

    /// What the question names, as the AI is told it.
    static func context(of mentions: [ChatMention], in window: WindowModel) -> String? {
        guard !mentions.isEmpty else { return nil }
        let named = mentions.map { mention in
            guard mention.isBase else { return "the note “\(mention.name)” (path “\(mention.id)”)" }
            let base = "the base “\(mention.name)”"
            guard window.selectedBaseID == mention.id, let view = window.currentView else { return base }
            return base + ", open in its view “\(view.name)”"
        }
        return "The question names, with “@”: " + named.joined(separator: "; ") + "."
    }
}

extension WindowModel {
    /// The note open, else the base, as the chat names it; nil on Home,
    /// and for what is locked, which no AI reads.
    var chatMention: ChatMention? {
        guard let base = selectedBase, base.kind == .base else { return nil }
        if let item = selectedItem {
            return item.isLocked ? nil : ChatMention(id: item.id, name: item.title, isBase: false)
        }
        return ChatMention(id: base.id, name: base.name, isBase: true)
    }
}

// MARK: Save as Note

extension ChatSession {
    /// A chat as a note in the base “Chats”, made the first time, then
    /// opened.
    func saveAsNote(_ conversation: ChatConversation, in model: AppModel) {
        guard !conversation.messages.isEmpty, let store = model.store, let index = model.index else { return }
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

// MARK: What an answer changed

/// The notes and bases an answer changed, and whether the person took the
/// changes back.
struct ChangedNotes: Sendable {
    let changes: [VaultCheckpoint.Change]
    let store: VaultStore
    var isUndone = false

    /// The note's title, or its base's name for the base's settings.
    static func name(of change: VaultCheckpoint.Change) -> String {
        let path = change.path as NSString
        let isBase = path.lastPathComponent == VaultLayout.baseConfigFile
        let name = isBase ? path.deletingLastPathComponent : path.deletingPathExtension
        return "“\((name as NSString).lastPathComponent)”"
    }

    var line: String {
        if isUndone { return String(localized: "Changes undone.") }
        guard changes.count > 1 else { return String(localized: "Changed \(changes.first.map(Self.name) ?? "").") }
        return String(localized: "Changed \(changes.count) notes.")
    }
}

// MARK: Command-line agents

/// The files a command-line agent wants to change, and with what it asked.
struct AgentEdits: Sendable {
    var tool: CLITool
    var model: String
    var effort: String?
    var store: VaultStore
    var files: [String]
    /// The message it asked in.
    var message: UUID
}

extension ChatSession {
    /// Asks a command-line agent the last question, in the vault's folder.
    fileprivate func askAgent(_ tool: CLITool, model: String, effort: String?, store: VaultStore, canEdit: Bool, prompt: String? = nil) {
        let path = AISettings.shared.paths[tool.id]
        let owner = Self.owner(of: tool, at: path)
        let session = conversation.agentSession.flatMap { saved -> String? in
            saved.hasPrefix(owner) ? String(saved.dropFirst(owner.count)) : nil
        }
        let last = prompt == nil ? conversation.messages.last : nil
        let question = prompt ?? last.map { ($0.context.map { "<context>\($0)</context>\n\n" } ?? "") + $0.text } ?? ""
        // Begun with another model, or in a session the agent lost: it
        // reads what came before.
        let before = ChatConversation(messages: last == nil ? conversation.messages : Array(conversation.messages.dropLast()))
        let opening = before.messages.isEmpty ? question
            : "The conversation so far:\n\n" + Self.transcript(of: before) + "\n\n" + question
        let id = conversation.id
        run(in: store, Task.detached { [weak self] in
            guard let executable = await tool.locate(at: path) else {
                throw ChatError.service(status: 0, message: String(localized: "\(tool.name) isn't installed on this Mac, or isn't where Terminal finds it."))
            }
            if canEdit { await self?.keepCheckpoint(VaultCheckpoint(of: store), in: id) }
            let agent = CLIAgent(tool: tool, executable: executable, environment: await CLITool.shellEnvironment(),
                                 vault: store.root, model: model, effort: effort, canEdit: canEdit)
            let answer = try await agent.respond(to: question, opening: opening, session: session) { [weak self] update in
                await self?.receiveAgent(update, in: id)
            }
            await self?.finishAgent(answer, owner: owner, tool: tool, model: model, effort: effort, store: store, canEdit: canEdit, in: id)
        })
    }

    /// Whose a session is, as it is kept with the chat: one of an agent
    /// installed elsewhere is not known to it.
    private static func owner(of tool: CLITool, at path: String?) -> String {
        tool.id + (path.map { "@" + $0 } ?? "") + ":"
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

    private func finishAgent(
        _ answer: CLIAgent.Answer, owner: String, tool: CLITool, model: String, effort: String?, store: VaultStore, canEdit: Bool, in id: UUID
    ) {
        guard conversation.id == id else { return }
        let message = ChatMessage(role: .assistant, blocks: [.text(answer.text)], steps: answer.steps.isEmpty ? nil : answer.steps)
        conversation.messages.append(message)
        if let session = answer.session { conversation.agentSession = owner + session }
        conversation.updated = Date()
        streaming = ""
        if !canEdit, !answer.deniedEdits.isEmpty {
            var seen = Set<String>()
            let files = answer.deniedEdits.filter { seen.insert($0).inserted }
            agentEdits = AgentEdits(tool: tool, model: model, effort: effort, store: store, files: files, message: message.id)
        }
    }

    /// Lets the agent make the changes it asked to, this once, or not.
    fileprivate func decideAgent(_ edits: AgentEdits, apply: Bool) {
        agentEdits = nil
        decisions[edits.message] = apply
        guard apply else { return }
        askAgent(edits.tool, model: edits.model, effort: edits.effort, store: edits.store, canEdit: true,
                 prompt: "The person allowed the changes. Make them now, as you said, then say briefly what you changed.")
    }
}
