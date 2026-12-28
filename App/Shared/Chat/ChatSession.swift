import Foundation
import Observation
import VaultKit

/// The chat of one window: the conversation it shows, the answer being
/// written, and the changes waiting for the person.
@MainActor
@Observable
final class ChatSession {
    private(set) var conversation = ChatConversation()
    /// The text of the answer as it streams in, until it is whole.
    private(set) var streaming = ""
    /// What came of it since it was last drawn.
    @ObservationIgnored private var arrived = ""
    private(set) var isRunning = false
    /// The changes the AI asked for, until the person applies or discards
    /// them.
    private(set) var pending: [ProposedChange] = []
    /// The answers whose changes the person discarded, said under them:
    /// those applied are said by what changed.
    private(set) var discarded: Set<UUID> = []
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
    /// Whether one of these lists is over the field.
    var showsList: Bool { picker.isShown || shortcuts.isShown || models.isShown }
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
    func send(in place: ChatPlace?) {
        let mentions = draft.mentions
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = AISettings.shared
        guard let place, draft.hasQuestion, !isRunning, settings.isOn, settings.isReady, let ref = settings.model else { return }
        let store = place.store
        draft = ChatDraft()
        error = nil
        agentEdits = nil
        changed = nil
        conversation.model = ref
        conversation.messages.append(ChatMessage(
            role: .user, blocks: [.text(text)], context: Self.context(of: mentions, in: place),
            mentions: mentions.isEmpty ? nil : mentions))
        conversation.updated = Date()
        library = place.library

        #if os(macOS)
        if let tool = settings.agent(id: ref.provider) {
            askAgent(AgentSetup(tool: tool, model: ref.model, effort: settings.effort(of: ref), store: store),
                     canEdit: !settings.asksBeforeChanging)
            return
        }
        #endif
        guard let provider = settings.provider(id: ref.provider) else { return }
        let asks = settings.asksBeforeChanging
        let agent = ChatAgent(client: settings.client(for: provider), model: ref.model, effort: settings.effort(of: ref),
                              tools: place.tools, asksBeforeChanging: asks)
        let messages = conversation.messages
        let id = conversation.id
        // Off the main thread: the tools read and write files.
        run(in: store, Task.detached { [weak self] in
            if !asks { await self?.keepCheckpoint(VaultCheckpoint(of: store), in: id) }
            try await agent.respond(to: messages, update: { [weak self] update in
                await self?.receive(update, in: id)
            }, approve: { [weak self] changes in
                guard await self?.ask(changes, in: id) == true else { return false }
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
        clearAnswer()
        task = Task { [weak self] in
            do {
                try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
            } catch is CancellationError {
            } catch {
                self?.error = error.localizedDescription
            }
            guard let self, conversation.id == id else { return }
            // Stopped or failed, it may have changed notes all the same.
            if let checkpoint {
                let changes = await Task.detached { checkpoint.changes() }.value
                guard conversation.id == id else { return }
                changed = changes.isEmpty ? nil : ChangedNotes(changes: changes, store: store)
            }
            isRunning = false
            clearAnswer()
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
            agentEdits = nil
            if apply { edits.allow() } else { discarded.insert(edits.message) }
            return
        }
        if !apply, let pendingMessage { discarded.insert(pendingMessage) }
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
                self?.error = error.localizedDescription
            }
        }
    }

    private func keepCheckpoint(_ checkpoint: VaultCheckpoint, in id: UUID) {
        guard conversation.id == id else { return }
        self.checkpoint = checkpoint
    }

    /// An empty chat, about what the window shows.
    func startNew() {
        show(ChatConversation())
        begin()
    }

    func open(_ conversation: ChatConversation) {
        guard conversation.id != self.conversation.id else { return }
        show(conversation)
        draft = ChatDraft()
    }

    /// The list of every chat, whatever was being written.
    func showAll() {
        editing = nil
        history.open()
    }

    /// In place of the chat shown, whose answer stops where it is.
    private func show(_ conversation: ChatConversation) {
        stop()
        if isRunning { library?.save(self.conversation) }
        self.conversation = conversation
        isRunning = false
        clearAnswer()
        pendingMessage = nil
        changed = nil
        discarded = []
        error = nil
        editing = nil
    }

    /// Nothing being written.
    private func clearAnswer() {
        checkpoint = nil
        streaming = ""
        arrived = ""
        liveSteps = []
        waiting = nil
    }

    /// Adds to the answer, drawn at most 25 times a second: its text is
    /// read again whole each time, and a model sends it word by word.
    private func stream(_ text: String) {
        let isWaited = !arrived.isEmpty
        arrived += text
        guard !isWaited else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self, !arrived.isEmpty else { return }
            streaming += arrived
            arrived = ""
        }
    }

    /// What the AI sends, for the chat `id`: nothing once another shows.
    private func receive(_ update: ChatAgent.Update, in id: UUID) {
        guard conversation.id == id else { return }
        switch update {
        case .text(let text):
            stream(text)
        case .message(let message):
            streaming = ""
            arrived = ""
            conversation.messages.append(message)
            conversation.updated = Date()
        }
    }

    /// Waits for the person's answer; no when the chat was stopped, or
    /// another shows.
    private func ask(_ changes: [ProposedChange], in id: UUID) async -> Bool {
        guard conversation.id == id, !Task.isCancelled else { return false }
        return await withCheckedContinuation { continuation in
            approval?.resume(returning: false)
            approval = continuation
            pending = changes
            pendingMessage = conversation.messages.last?.id
        }
    }

    /// What the question names, as the AI is told it.
    static func context(of mentions: [ChatMention], in place: ChatPlace) -> String? {
        guard !mentions.isEmpty else { return nil }
        let named = mentions.map { mention in
            guard mention.isBase else { return "the note “\(mention.name)” (path “\(mention.id)”)" }
            let base = "the base “\(mention.name)”"
            guard let shown = place.shownView, shown.base == mention.id else { return base }
            return base + ", open in its view “\(shown.view)”"
        }
        return "The question names, with “@”: " + named.joined(separator: "; ") + "."
    }
}

/// Where a question is asked: the open vault, and what of it shows.
struct ChatPlace: Sendable {
    let store: VaultStore
    let index: SearchIndex
    /// Where the chat is kept.
    let library: ChatLibrary?
    /// The base shown, by its id, and the name of its view.
    var shownView: (base: String, view: String)?

    /// What the AI reads and changes the vault with.
    var tools: AgateTools {
        AgateTools(store: store, index: index, refreshesIndex: true, history: NoteHistory(store: store))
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

/// The files a command-line agent wants to change.
struct AgentEdits {
    /// The agent's name.
    let agent: String
    let files: [String]
    /// The message it asked in.
    let message: UUID
    /// Lets it, this once.
    let allow: @MainActor () -> Void
}

// MARK: Command-line agents

#if os(macOS)
/// A command-line agent as it is asked: with which model, how hard it
/// thinks, and on which vault.
struct AgentSetup: Sendable {
    let tool: CLITool
    let model: String
    let effort: String?
    let store: VaultStore
}

extension ChatSession {
    /// Asks a command-line agent the last question, in the vault's folder.
    fileprivate func askAgent(_ setup: AgentSetup, canEdit: Bool, prompt: String? = nil) {
        let tool = setup.tool
        let store = setup.store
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
                                 vault: store.root, model: setup.model, effort: setup.effort, canEdit: canEdit)
            let answer = try await agent.respond(to: question, opening: opening, session: session) { [weak self] update in
                await self?.receiveAgent(update, in: id)
            }
            await self?.finishAgent(answer, of: setup, owner: owner, canEdit: canEdit, in: id)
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
        case .text(let text): stream(text)
        case .step(let step): liveSteps.append(step)
        case .waiting(let why): waiting = why
        }
    }

    private func finishAgent(_ answer: CLIAgent.Answer, of setup: AgentSetup, owner: String, canEdit: Bool, in id: UUID) {
        guard conversation.id == id else { return }
        let message = ChatMessage(role: .assistant, blocks: [.text(answer.text)], steps: answer.steps.isEmpty ? nil : answer.steps)
        conversation.messages.append(message)
        if let session = answer.session { conversation.agentSession = owner + session }
        conversation.updated = Date()
        streaming = ""
        arrived = ""
        if !canEdit, !answer.deniedEdits.isEmpty {
            var seen = Set<String>()
            let files = answer.deniedEdits.filter { seen.insert($0).inserted }
            agentEdits = AgentEdits(agent: setup.tool.name, files: files, message: message.id) { [weak self] in
                self?.askAgent(setup, canEdit: true, prompt:
                    "The person allowed the changes. Make them now, as you said, then say briefly what you changed.")
            }
        }
    }
}
#endif
