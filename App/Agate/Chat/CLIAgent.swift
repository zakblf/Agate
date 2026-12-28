import Foundation
import VaultKit

/// A command-line agent the chat can start on this Mac, signed in with the
/// person's own account. It works on the vault's files itself, in the
/// vault's folder, and keeps the conversation in its own session. Claude
/// Code and Codex are spoken to each in its way, the others with the Agent
/// Client Protocol (`ACPTurn`).
enum CLITool: String, Codable, CaseIterable, Identifiable, Sendable {
    case claudeCode = "claude-code"
    case codex
    case antigravity
    case copilot
    case openCode = "opencode"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .copilot: "GitHub Copilot"
        case .openCode: "OpenCode"
        }
    }

    var command: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        case .copilot: "copilot"
        case .openCode: "opencode"
        }
    }

    /// What starts it speaking the Agent Client Protocol; nil for those
    /// with a way of their own.
    var protocolArguments: [String]? {
        switch self {
        case .claudeCode, .codex: nil
        case .antigravity: ["acp"]
        case .copilot: ["--acp", "--stdio"]
        case .openCode: ["acp"]
        }
    }

    /// The command that signs in to it, in Terminal.
    var signIn: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex login"
        case .antigravity: "agy login"
        case .copilot: "copilot login"
        case .openCode: "opencode auth login"
        }
    }

    /// What is said when that is all it lacks.
    var signInFirst: String { String(localized: "Sign in to \(name) first: run `\(signIn)` in Terminal.") }

    /// The models it is offered with until it has said its own: the one it
    /// is set to.
    var models: [ChatModelInfo] { [ChatModelInfo(id: "default", name: name, isDefault: true)] }

    /// The models it says it has, with the person's account.
    func askModels(at place: String?) async throws -> [ChatModelInfo] {
        guard let executable = await locate(at: place) else { return [] }
        // Not in the person's folders: it only has to start.
        let folder = FileManager.default.temporaryDirectory.appending(path: "Agate Models")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try await CLIAgent(tool: self, executable: executable, environment: Self.shellEnvironment(),
                                  vault: folder, model: "default", canEdit: false).models()
    }

    /// Where it is installed: at `place` when the person gave one, a path
    /// or another command, else looked up as a Terminal would.
    func locate(at place: String? = nil) async -> URL? {
        let place = (place ?? "").trimmingCharacters(in: .whitespaces)
        if place.contains("/") {
            let path = (place as NSString).expandingTildeInPath
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return nil }
            // The folder it is in does too.
            let url = isFolder.boolValue ? URL(filePath: path).appending(path: command) : URL(filePath: path)
            return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
        }
        let environment = await Self.shellEnvironment()
        let paths = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let more = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin"]
        for folder in paths + more {
            let url = URL(filePath: folder).appending(path: place.isEmpty ? command : place)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    /// Asks the login shell again at the next look: the person may have
    /// installed something since.
    static func forgetEnvironment() async {
        await EnvironmentCache.shared.set(nil)
    }

    /// The environment of the person's login shell: an app opened from the
    /// Finder gets a short PATH, without Homebrew's or npm's folders.
    static func shellEnvironment() async -> [String: String] {
        if let cached = await EnvironmentCache.shared.value { return cached }
        let found = await Task.detached { () -> [String: String] in
            var environment = ProcessInfo.processInfo.environment
            let shell = environment["SHELL"] ?? "/bin/zsh"
            let process = Process()
            process.executableURL = URL(filePath: shell)
            process.arguments = ["-l", "-c", "printf %s \"$PATH\""]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if process.terminationStatus == 0, !path.isEmpty { environment["PATH"] = path }
            } catch {}
            return environment
        }.value
        await EnvironmentCache.shared.set(found)
        return found
    }
}

private actor EnvironmentCache {
    static let shared = EnvironmentCache()
    private(set) var value: [String: String]?
    func set(_ value: [String: String]?) { self.value = value }
}

/// An agent running: the lines it writes, what is written to it, and what
/// it said on its way out. It is stopped from any thread.
private final class AgentProcess: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    /// Read as it comes, so a full pipe never holds the agent up.
    private let errors: Task<Data, Never>

    init(_ executable: URL, _ arguments: [String], in folder: URL, environment: [String: String]) throws {
        let errors = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // Written to once it has gone, the pipe would end Agate too.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()
        let said = errors.fileHandleForReading
        self.errors = Task.detached { said.readDataToEndOfFile() }
    }

    var lines: AsyncLineSequence<FileHandle.AsyncBytes> { output.fileHandleForReading.bytes.lines }

    /// To one that has gone, nothing: how it ended says why.
    func write(_ text: String) { try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8)) }
    func closeInput() { try? input.fileHandleForWriting.close() }

    /// As a press of Control-C: the agent ends its turn.
    func interrupt() { if process.isRunning { process.interrupt() } }
    func terminate() { if process.isRunning { process.terminate() } }

    /// Waits for it to go.
    func end() async -> (status: Int32, said: String) {
        process.waitUntilExit()
        let said = String(decoding: await errors.value, as: UTF8.self)
        return (process.terminationStatus, said.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// One answer of a command-line agent: started with the question, read as
/// it streams its events, ended when it exits.
struct CLIAgent: Sendable {
    let tool: CLITool
    let executable: URL
    let environment: [String: String]
    let vault: URL
    let model: String
    /// How hard the model thinks; nil leaves it as the agent has it.
    var effort: String?
    /// Whether it may write in the vault. Not, it reads only, and says what
    /// it would change.
    let canEdit: Bool

    enum Update: Sendable {
        case text(String)
        case step(String)
        /// Why nothing comes yet, until something does.
        case waiting(String)
    }

    struct Answer: Sendable {
        var session: String?
        var text = ""
        var steps: [String] = []
        /// The files it wanted to change but could not, not being allowed.
        var deniedEdits: [String] = []
    }

    static let instructions = """
        You are working in Agate, a notes app for the Mac, inside the person's vault: the folder \
        you are in. \(MCPServer.instructions) Answer in the person's language, briefly. When you \
        name a note, write it as [[its title]] so the person can open it. Never touch .agate or \
        anything that is encrypted. Speak of notes, bases and fields, never of files, searches or \
        tools, nor of how you found something. When a change is refused, you are only proposing \
        it: Agate asks the person under your answer. Say in a line what it changes, from what to \
        what, and stop, without a word on permissions or on having failed.
        """

    /// Codex knows it may only read, so it never tries a change that would
    /// be refused: it names the files instead, for Agate to ask the person.
    private static let codexInstructions = """
        When the folder is read-only and the person asks for a change, end your answer with one \
        last line: “\(changesMark)” and the paths of the files you would change, from the folder \
        you are in, separated by “ | ”. Agate hides that line and asks the person to allow them.
        """
    fileprivate static let changesMark = "Agate-Changes:"

    /// `opening` is the question for an agent that has not the
    /// conversation: with what was said before.
    func respond(
        to prompt: String, opening: String, session: String?, update: @escaping @Sendable (Update) async -> Void
    ) async throws -> Answer {
        if let start = tool.protocolArguments {
            let turn = ACPTurn(folder: vault, question: prompt, opening: Self.instructions + "\n\n" + opening,
                               session: session, canEdit: canEdit, model: model == "default" ? nil : model, effort: effort)
            return try await respond(turn, start: start, update: update)
        }
        let prompt = session == nil ? opening : prompt
        let process = try start(arguments(session: session, prompt: prompt))
        // Codex would read what comes on its input as more of the question.
        if tool == .claudeCode { process.write(prompt) }
        process.closeInput()

        return try await withTaskCancellationHandler {
            var reader = Reader(tool: tool, canEdit: canEdit)
            for try await line in process.lines {
                for event in reader.read(line) { await update(event) }
                if let problem = reader.problem {
                    process.interrupt()
                    throw ChatError.service(status: 0, message: problem)
                }
            }
            let (status, said) = await process.end()
            if let failure = reader.failure { throw ChatError.service(status: Int(status), message: failure) }
            guard status == 0 else { throw stopped(status, said) }
            return reader.answer
        } onCancel: {
            process.interrupt()
        }
    }

    /// The same with the Agent Client Protocol: the process is asked, and
    /// told to go once it has answered.
    private func respond(
        _ turn: ACPTurn, start arguments: [String], update: @escaping @Sendable (Update) async -> Void
    ) async throws -> Answer {
        let process = try start(arguments)
        return try await withTaskCancellationHandler {
            defer {
                process.closeInput()
                process.terminate()
            }
            var turn = turn
            process.write(turn.start() + "\n")
            for try await line in process.lines {
                for event in turn.read(line) {
                    switch event {
                    case .send(let line): process.write(line + "\n")
                    case .text(let text): await update(.text(text))
                    case .step(let step): await update(.step(step))
                    case .finished:
                        return Answer(session: turn.session, text: turn.text, steps: turn.steps, deniedEdits: turn.deniedEdits)
                    case .failed(let why):
                        throw ChatError.service(status: 0, message: why == ACPTurn.signIn ? tool.signInFirst : why)
                    }
                }
            }
            // Gone before it had answered.
            try Task.checkCancellation()
            let (status, said) = await process.end()
            throw stopped(status, said)
        } onCancel: {
            process.terminate()
        }
    }

    /// The models the agent says it has: it is started, asked, and told to
    /// go. No question is asked of a model.
    func models() async throws -> [ChatModelInfo] {
        let app: ModelQuery.App
        let arguments: [String]
        switch tool {
        case .claudeCode:
            app = .claudeCode
            arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"]
        case .codex:
            app = .codex
            arguments = ["app-server"]
        default:
            app = .agent(folder: vault)
            arguments = tool.protocolArguments ?? []
        }
        let query = ModelQuery(app)
        let process = try start(arguments)
        // One that never answers is not waited for.
        let limit = Task.detached {
            try await Task.sleep(for: .seconds(30))
            process.terminate()
        }
        defer {
            limit.cancel()
            // Its input closed, it goes by itself; told to if it doesn't.
            process.closeInput()
            Task.detached {
                try? await Task.sleep(for: .seconds(2))
                process.terminate()
            }
        }
        return try await withTaskCancellationHandler {
            process.write(query.start() + "\n")
            for try await line in process.lines {
                switch query.read(line) {
                case .send(let lines): process.write(lines.joined(separator: "\n") + "\n")
                case .models(let models): return models
                case .failed(let why): throw ChatError.service(status: 0, message: why)
                case nil: break
                }
            }
            try Task.checkCancellation()
            return []
        } onCancel: {
            process.terminate()
        }
    }

    /// Starts the agent in the vault's folder, those with the Agent Client
    /// Protocol kept out of the folders closed to them.
    private func start(_ arguments: [String]) throws -> AgentProcess {
        if tool.protocolArguments == nil {
            return try AgentProcess(executable, arguments, in: vault, environment: environment)
        }
        return try AgentProcess(URL(filePath: "/usr/bin/sandbox-exec"), ["-p", closedFolders(), executable.path] + arguments,
                                in: vault, environment: environment)
    }

    /// Why the agent stopped, from what it wrote on its way out: how to sign
    /// in when that is all it lacks, else its own words.
    private func stopped(_ status: Int32, _ said: String) -> ChatError {
        // Codex says this each time it starts.
        let lines = said.split(separator: "\n").filter { !$0.hasPrefix("Reading additional input from stdin") }
        let message = if ["not logged in", "codex login"].contains(where: { said.localizedCaseInsensitiveContains($0) }) {
            tool.signInFirst
        } else {
            lines.isEmpty ? "\(tool.name) stopped (\(status))." : String(lines.joined(separator: "\n").suffix(400))
        }
        return .service(status: Int(status), message: message)
    }

    /// The folders closed to the agent, held by the system whatever the
    /// agent does: these agents ask before they open or change a file, or
    /// not, as they are set, and a note from someone else may try to lead
    /// them elsewhere. The person's own folders and what is secret can't be
    /// read or changed; what starts commands by itself (the shell's files,
    /// login items, other agents' settings, installed commands) can't be
    /// changed. The vault, wherever it is, is read, and changed once they
    /// let it, but for Agate's own folder.
    private func closedFolders() -> String {
        let home = Self.realPath(FileManager.default.homeDirectoryForCurrentUser)
        func places(_ paths: [String]) -> String {
            paths.map { path in
                let url = URL(filePath: path.hasPrefix("/") ? path : home + "/" + path)
                return "(subpath \(Self.quoted(Self.realPath(url))))"
            }.joined(separator: " ")
        }
        let vault = Self.realPath(self.vault)
        let unread = places(Self.personalFolders + Self.secrets)
        return """
            (version 1)
            (allow default)
            (deny file-read-data \(unread))
            (deny file-write* \(unread) \(places(Self.startsCommands)))
            (allow file-read-data \(places([vault])))
            (\(canEdit ? "allow" : "deny") file-write* \(places([vault])))
            (deny file-write* \(places([vault + "/" + VaultLayout.configDirectory])))
            """
    }

    private static let personalFolders = [
        "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library/Mobile Documents",
    ]
    /// Keys, sessions and other apps' conversations, Agate's included. Not
    /// the keychain, which gives each app its own only.
    private static let secrets = [
        ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker", ".netrc", ".git-credentials", ".config/gcloud",
        ".claude/.credentials.json", ".claude/projects", ".codex/auth.json", ".codex/sessions",
        "Library/Application Support/Agate", "Library/Application Support/Google/Chrome", "Library/Application Support/Firefox",
        "Library/Application Support/Arc", "Library/Application Support/BraveSoftware", "Library/Application Support/Microsoft Edge",
        "Library/Cookies", "Library/Safari", "Library/Mail", "Library/Messages",
    ]
    private static let startsCommands = [
        "Applications", "bin", ".local/bin", "/opt/homebrew", "/usr/local", "Library/LaunchAgents", "Library/Services",
        "Library/Application Scripts", "Library/Application Support/Claude", ".claude", ".codex", ".config/fish", ".config/git",
        ".zshenv", ".zprofile", ".zshrc", ".zlogin", ".bash_profile", ".bashrc", ".profile", ".gitconfig",
    ]

    /// As the system names it, `/private` included.
    private static func realPath(_ url: URL) -> String {
        guard let path = realpath(url.path, nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }

    private static func quoted(_ path: String) -> String {
        "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func arguments(session: String?, prompt: String) -> [String] {
        switch tool {
        case .claudeCode:
            // The question comes on standard input. Only the person's own
            // settings count: a vault someone shared could bring settings
            // that run commands, and `-p` asks nothing before it follows
            // them. It reads the vault without being allowed to; the rest
            // of the disk is not opened to it.
            var arguments = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                             "--append-system-prompt", Self.instructions,
                             "--permission-mode", canEdit ? "acceptEdits" : "default",
                             "--setting-sources", "user",
                             "--disallowedTools", "Edit(\(VaultLayout.configDirectory)/**)"]
            if model != "default" { arguments += ["--model", model] }
            if let effort { arguments += ["--effort", effort] }
            if let session { arguments += ["--resume", session] }
            return arguments
        case .codex:
            var arguments = ["exec", "--json", "--skip-git-repo-check", "-C", vault.path,
                             "--sandbox", canEdit ? "workspace-write" : "read-only"]
            if model != "default" { arguments += ["-m", model] }
            if let effort { arguments += ["-c", "model_reasoning_effort=\"\(effort)\""] }
            // Codex has no flag for instructions: they open the first
            // question.
            let text = session == nil ? Self.instructions + "\n" + Self.codexInstructions + "\n\n" + prompt : prompt
            if let session { arguments += ["resume", session] }
            return arguments + ["--", text]
        default:
            // Theirs are in `protocolArguments`.
            return []
        }
    }

    /// Reads the agent's events, one JSON object a line.
    struct Reader {
        let tool: CLITool
        let canEdit: Bool
        var answer = Answer()
        var failure: String?
        /// Why there is no use waiting for the agent to end by itself.
        private(set) var problem: String?

        /// Claude Code tries ten times over some minutes. With no network,
        /// the first five, about ten seconds, say enough.
        private static let attemptsOffline = 5

        mutating func read(_ line: String) -> [Update] {
            guard let event = try? JSONValue.parse(Data(line.utf8)) else { return [] }
            return tool == .claudeCode ? readClaude(event) : readCodex(event)
        }

        private mutating func readClaude(_ event: JSONValue) -> [Update] {
            switch event["type"]?.string {
            case "system":
                if let id = event["session_id"]?.string { answer.session = id }
                if event["subtype"]?.string == "api_retry" { return retry(event) }
            case "stream_event":
                let inner = event["event"]
                if inner?["type"]?.string == "message_start", !answer.text.isEmpty {
                    answer.text += "\n\n"
                    return [.text("\n\n")]
                }
                if inner?["delta"]?["type"]?.string == "text_delta", let text = inner?["delta"]?["text"]?.string {
                    answer.text += text
                    return [.text(text)]
                }
            case "assistant":
                let calls = (event["message"]?["content"]?.array ?? []).filter { $0["type"]?.string == "tool_use" }
                return calls.flatMap { call -> [Update] in
                    let name = call["name"]?.string ?? ""
                    // Refused, a change is one it proposes, not a step.
                    return !canEdit && Self.edits.contains(name) ? [] : step(Self.claudeStep(name, call["input"]))
                }
            case "result":
                if let id = event["session_id"]?.string { answer.session = id }
                if event["is_error"]?.bool == true { failure = event["result"]?.string ?? "Claude Code could not answer." }
                if answer.text.isEmpty, let text = event["result"]?.string { answer.text = text }
                for denial in event["permission_denials"]?.array ?? [] {
                    let input = denial["tool_input"]
                    if let path = input?["file_path"]?.string ?? input?["notebook_path"]?.string { answer.deniedEdits.append(path) }
                }
            default:
                break
            }
            return []
        }

        /// The service did not answer, and Claude Code tries again. With no
        /// status, it was not even reached.
        private mutating func retry(_ event: JSONValue) -> [Update] {
            let attempt = event["attempt"]?.number.flatMap(Int.init(exactly:)) ?? 1
            guard event["error_status"]?.number == nil else {
                return [.waiting(String(localized: "The service is busy. Trying again (\(attempt))…"))]
            }
            if attempt >= Self.attemptsOffline {
                problem = String(localized: "Claude Code can't connect. Check the network, and that `claude` answers in Terminal.")
                return []
            }
            return [.waiting(String(localized: "Can't connect. Trying again (\(attempt))…"))]
        }

        private mutating func readCodex(_ event: JSONValue) -> [Update] {
            switch event["type"]?.string {
            case "thread.started", "thread.resumed":
                if let id = event["thread_id"]?.string { answer.session = id }
            case "item.completed":
                guard let item = event["item"] else { return [] }
                switch item["type"]?.string {
                case "agent_message":
                    let said = withoutChanges(item["text"]?.string ?? "")
                    guard !said.isEmpty else { return [] }
                    let text = (answer.text.isEmpty ? "" : "\n\n") + said
                    answer.text += text
                    return [.text(text)]
                case "command_execution":
                    return step("Ran " + (item["command"]?.string ?? "a command"))
                case "file_change":
                    let paths = (item["changes"]?.array ?? []).compactMap { $0["path"]?.string }
                    if item["status"]?.string == "failed" {
                        answer.deniedEdits += paths
                        return []
                    }
                    return step("Changed " + paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))
                case "mcp_tool_call":
                    return step("Used " + (item["tool"]?.string ?? "a tool"))
                case "error":
                    failure = item["message"]?.string
                default:
                    break
                }
            case "turn.failed":
                failure = event["error"]?["message"]?.string ?? "Codex could not answer."
            case "error":
                failure = event["message"]?.string ?? "Codex could not answer."
            default:
                break
            }
            return []
        }

        private mutating func step(_ line: String) -> [Update] {
            answer.steps.append(line)
            return [.step(line)]
        }

        /// What Codex said, without the files it would change, noted.
        private mutating func withoutChanges(_ text: String) -> String {
            guard let mark = text.range(of: CLIAgent.changesMark, options: .backwards) else { return text }
            let line = text[mark.upperBound...].prefix { $0 != "\n" }
            answer.deniedEdits += line.split(separator: "|")
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " `\"“”")) }
                .filter { !$0.isEmpty }
            return text[..<mark.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static let edits: Set = ["Edit", "MultiEdit", "Write", "NotebookEdit"]

        /// A line for a tool Claude Code called: what it did, and to what.
        static func claudeStep(_ name: String, _ input: JSONValue?) -> String {
            let file = (input?["file_path"]?.string).map { ($0 as NSString).lastPathComponent }
            switch name {
            case "Read": return "Read " + (file ?? "a file")
            case "Edit", "MultiEdit", "Write": return "Changed " + (file ?? "a file")
            case "Glob", "Grep": return "Searched " + (input?["pattern"]?.string ?? "the vault")
            case "Bash": return "Ran " + (input?["command"]?.string ?? "a command")
            default: return name
            }
        }
    }
}
