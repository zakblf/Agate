import Foundation

/// One question to an agent that speaks the Agent Client Protocol (Antigravity,
/// GitHub Copilot, OpenCode): JSON-RPC, one message a line, over its
/// standard input and output (https://agentclientprotocol.com). It opens a
/// session, or takes one up again, asks, and reads what comes until the
/// agent is done.
///
/// Only the messages: the process they go to and come from is the app's.
public struct ACPTurn: Sendable {
    public enum Event: Sendable, Equatable {
        /// To write to the agent, a line.
        case send(String)
        case text(String)
        case step(String)
        /// The answer is whole.
        case finished
        case failed(String)
    }

    /// The session, to take up again at the next question.
    public private(set) var session: String?
    public private(set) var text = ""
    public private(set) var steps: [String] = []
    /// The files it asked to change, not being allowed to.
    public private(set) var deniedEdits: [String] = []

    private let folder: URL
    private let question: String
    /// The question for a new session: with the instructions, and what was
    /// said before.
    private let opening: String
    private let canEdit: Bool
    /// The model and the effort to answer with; nil leaves the agent's.
    private let model: String?
    private let effort: String?

    private enum Stage { case starting, opening, resuming, setting, asking, done }
    private var stage = Stage.starting
    /// The request waited for.
    private var request = 0
    private var message: String?
    /// What to ask once the session is set: the opening, or the question.
    private var asked = ""
    /// The settings asked for, once each.
    private var isModelAsked = false
    private var isEffortAsked = false
    /// Whether it used a tool since it last wrote.
    private var hasWorked = false
    /// The tool calls told of, by id, with what is known of them.
    private var calls: [String: Call] = [:]

    private struct Call {
        var title = ""
        var kind = "other"
        var paths: [String] = []
        var isTold = false
    }

    public init(folder: URL, question: String, opening: String, session: String?, canEdit: Bool, model: String? = nil, effort: String? = nil) {
        self.folder = folder
        self.question = question
        self.opening = opening
        self.session = session
        self.canEdit = canEdit
        self.model = model
        self.effort = effort
    }

    /// The first line to write.
    public mutating func start() -> String { ask("initialize", Self.introduction) }

    static let introduction: [String: JSONValue] = [
        "protocolVersion": 1,
        // It reads and writes the files itself.
        "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
        "clientInfo": ["name": "agate", "title": "Agate", "version": "1"],
    ]

    public mutating func read(_ line: String) -> [Event] {
        // What isn't a message is something the agent printed.
        guard stage != .done, let value = try? JSONValue.parse(Data(line.utf8)), value.object != nil else { return [] }
        if let method = value["method"]?.string {
            if let id = value["id"], id != .null { return answer(id, method, value["params"]) }
            return method == "session/update" && stage == .asking ? update(value["params"]?["update"]) : []
        }
        guard value["id"]?.number == Double(request) else { return [] }
        if let error = value["error"], error != .null { return failed(error) }
        return next(value["result"])
    }

    // MARK: Asking

    private mutating func ask(_ method: String, _ params: [String: JSONValue]) -> String {
        request += 1
        return Self.line(["jsonrpc": "2.0", "id": .number(Double(request)), "method": .string(method), "params": .object(params)])
    }

    private static func line(_ message: JSONValue) -> String { message.json() }

    private mutating func next(_ result: JSONValue?) -> [Event] {
        switch stage {
        case .starting:
            guard session != nil else { return [open()] }
            let capabilities = result?["agentCapabilities"]
            let resumes = capabilities?["sessionCapabilities"]?["resume"]?.object != nil
            guard resumes || capabilities?["loadSession"]?.bool == true else { return [open()] }
            stage = .resuming
            return [.send(ask(resumes ? "session/resume" : "session/load", place(in: session)))]
        case .opening:
            guard let id = result?["sessionId"]?.string else {
                stage = .done
                return [.failed("The agent did not open a session.")]
            }
            session = id
            asked = opening
            return [configure(ACPSettings(result))]
        case .resuming:
            asked = question
            return [configure(ACPSettings(result))]
        case .setting:
            return [configure(ACPSettings(result))]
        case .asking:
            stage = .done
            if text.isEmpty, result?["stopReason"]?.string == "refusal" { return [.failed("The agent refused to answer.")] }
            return [.finished]
        case .done:
            return []
        }
    }

    /// Asks for the model, then for the effort, each when the agent offers
    /// it and has another; then the question. What an agent can't set, it
    /// keeps as its own.
    private mutating func configure(_ settings: ACPSettings) -> Event {
        let session: JSONValue = .string(session ?? "")
        if !isModelAsked {
            isModelAsked = true
            if let model, settings.model != model, settings.models.contains(where: { $0.id == model }) {
                stage = .setting
                guard let option = settings.modelOption else {
                    isEffortAsked = true
                    return .send(ask("session/set_model", ["sessionId": session, "modelId": .string(model)]))
                }
                return .send(ask("session/set_config_option", ["sessionId": session, "configId": .string(option), "value": .string(model)]))
            }
        }
        if !isEffortAsked {
            isEffortAsked = true
            if let effort, let option = settings.effortOption, settings.effort != effort, settings.efforts.contains(effort) {
                stage = .setting
                return .send(ask("session/set_config_option", ["sessionId": session, "configId": .string(option), "value": .string(effort)]))
            }
        }
        return prompt(asked)
    }

    private mutating func open() -> Event {
        stage = .opening
        session = nil
        return .send(ask("session/new", place(in: nil)))
    }

    private mutating func prompt(_ text: String) -> Event {
        stage = .asking
        return .send(ask("session/prompt", [
            "sessionId": .string(session ?? ""), "prompt": [["type": "text", "text": .string(text)]],
        ]))
    }

    private func place(in session: String?) -> [String: JSONValue] {
        var params: [String: JSONValue] = ["cwd": .string(folder.path), "mcpServers": []]
        if let session { params["sessionId"] = .string(session) }
        return params
    }

    private mutating func failed(_ error: JSONValue) -> [Event] {
        // A session it no longer has: another, told what was said.
        if stage == .resuming, error["code"]?.number != Self.signInNeeded { return [open()] }
        stage = .done
        if error["code"]?.number == Self.signInNeeded { return [.failed(Self.signIn)] }
        return [.failed(error["message"]?.string ?? "The agent could not answer.")]
    }

    private static let signInNeeded = -32000.0
    /// What `failed` says when the person has yet to sign in to the agent.
    public static let signIn = "sign-in"

    // MARK: Being asked

    private mutating func answer(_ id: JSONValue, _ method: String, _ params: JSONValue?) -> [Event] {
        guard method == "session/request_permission" else {
            return [.send(Self.line([
                "jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": .string("\(method) isn't supported")],
            ]))]
        }
        let known = note(params?["toolCall"])
        let isAllowed = allows(known)
        if !isAllowed, Self.changes.contains(known.kind) { deny(known.paths) }
        // This time only: the person may change their mind.
        let wanted = isAllowed ? ["allow_once", "allow_always"] : ["reject_once", "reject_always"]
        let options = params?["options"]?.array ?? []
        let picked = wanted.lazy.compactMap { kind in options.first { $0["kind"]?.string == kind }?["optionId"]?.string }.first
        var outcome: JSONValue = ["outcome": "cancelled"]
        if let picked { outcome = ["outcome": "selected", "optionId": .string(picked)] }
        return [.send(Self.line(["jsonrpc": "2.0", "id": id, "result": ["outcome": outcome]]))]
    }

    private static let changes: Set = ["edit", "move", "delete"]

    /// It reads in the vault only, which a note may try to lead it out of;
    /// it changes the vault's notes when it may, and nothing else. No
    /// command, whatever it says it does.
    private func allows(_ call: Call) -> Bool {
        switch call.kind {
        case "think": true
        case "read", "search": call.paths.allSatisfy { partsInVault($0) != nil }
        case "edit", "move": canEdit && !call.paths.isEmpty && call.paths.allSatisfy(isInside)
        default: false
        }
    }

    /// In the vault, and in none of its hidden folders but the images':
    /// not Agate's settings, nor another app's, which may start commands.
    private func isInside(_ path: String) -> Bool {
        guard let parts = partsInVault(path), !parts.isEmpty else { return false }
        return parts.allSatisfy { !$0.hasPrefix(".") || $0 == VaultLayout.assetsDirectory }
    }

    /// The names that lead to `path` from the vault, its links followed;
    /// nil out of it.
    private func partsInVault(_ path: String) -> [Substring]? {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath().path
        let place = URL(filePath: path, relativeTo: folder).standardizedFileURL.resolvingSymlinksInPath().path
        guard place == root || place.hasPrefix(root + "/") else { return nil }
        return place.dropFirst(root.count).split(separator: "/")
    }

    private mutating func deny(_ paths: [String]) {
        for path in paths where !deniedEdits.contains(path) { deniedEdits.append(path) }
    }

    // MARK: Listening

    private mutating func update(_ update: JSONValue?) -> [Event] {
        switch update?["sessionUpdate"]?.string {
        case "agent_message_chunk":
            guard let words = update?["content"]?["text"]?.string, !words.isEmpty else { return [] }
            let id = update?["messageId"]?.string
            // Another message, or one after a tool: not all have an id.
            let isNew = !text.isEmpty && (id != message || hasWorked) && !text.hasSuffix("\n\n")
            message = id
            hasWorked = false
            let said = (isNew ? "\n\n" : "") + words
            text += said
            return [.text(said)]
        case "tool_call", "tool_call_update":
            guard let id = update?["toolCallId"]?.string else { return [] }
            hasWorked = true
            var call = note(update)
            let status = update?["status"]?.string
            if status == "failed" {
                // Stopped by the folder being closed to it, or by itself.
                if !canEdit, Self.changes.contains(call.kind) { deny(call.paths) }
                return []
            }
            guard status == "completed", !call.isTold, let step = Self.step(for: call) else { return [] }
            call.isTold = true
            calls[id] = call
            steps.append(step)
            return [.step(step)]
        default:
            return []
        }
    }

    /// What a message adds to what is known of a tool call.
    @discardableResult
    private mutating func note(_ update: JSONValue?) -> Call {
        let id = update?["toolCallId"]?.string ?? ""
        var call = calls[id] ?? Call()
        if let title = update?["title"]?.string { call.title = title }
        if let kind = update?["kind"]?.string { call.kind = kind }
        let places = (update?["locations"]?.array ?? []) + (update?["content"]?.array ?? []).filter { $0["type"]?.string == "diff" }
        for path in places.compactMap({ $0["path"]?.string }) where !call.paths.contains(path) { call.paths.append(path) }
        calls[id] = call
        return call
    }

    private static func step(for call: Call) -> String? {
        let names = call.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        switch call.kind {
        case "think", "switch_mode": return nil
        case "read" where !names.isEmpty: return "Read " + names
        case "edit" where !names.isEmpty: return "Changed " + names
        case "move" where !names.isEmpty: return "Moved " + names
        case "delete" where !names.isEmpty: return "Deleted " + names
        default: return call.title.isEmpty ? nil : call.title
        }
    }
}
