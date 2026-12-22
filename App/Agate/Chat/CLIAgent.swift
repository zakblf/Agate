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
    case gemini = "gemini-cli"
    case copilot
    case openCode = "opencode"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .copilot: "GitHub Copilot"
        case .openCode: "OpenCode"
        }
    }

    var command: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        case .copilot: "copilot"
        case .openCode: "opencode"
        }
    }

    /// What starts it speaking the Agent Client Protocol; nil for those
    /// with a way of their own.
    var protocolArguments: [String]? {
        switch self {
        case .claudeCode, .codex: nil
        case .gemini: ["--acp"]
        case .copilot: ["--acp", "--stdio"]
        case .openCode: ["acp"]
        }
    }

    /// The command that signs in to it, in Terminal.
    var signIn: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex login"
        case .gemini: "gemini"
        case .copilot: "copilot login"
        case .openCode: "opencode auth login"
        }
    }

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
        if self == .claudeCode, place == Self.claudeApp { return Self.claudeInItsApp() }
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

    /// Said in place of a path: the Claude Code the Claude app keeps for
    /// itself, whose folder changes at each of its updates.
    static let claudeApp = "Claude.app"

    /// The latest one there, in a folder named after its version, then in
    /// one of its own or not.
    private static func claudeInItsApp() -> URL? {
        let files = FileManager.default
        let folder = files.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Claude/claude-code")
        func folders(in url: URL) -> [URL] {
            (try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        }
        let versions = folders(in: folder)
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }
        for version in versions {
            for place in [version] + folders(in: version) {
                let claude = place.appending(path: "claude.app/Contents/MacOS/claude")
                if files.isExecutableFile(atPath: claude.path) { return claude }
            }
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

/// The agent's process, for the cancel handler to stop it from any thread.
private final class RunningProcess: @unchecked Sendable {
    private let process: Process
    init(_ process: Process) { self.process = process }
    func interrupt() { if process.isRunning { process.interrupt() } }
    func terminate() { if process.isRunning { process.terminate() } }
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
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = vault
        process.environment = environment
        process.arguments = arguments(session: session, prompt: prompt)
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        // Codex would read what comes on its input as more of the question.
        process.standardInput = tool == .claudeCode ? input : FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        if tool == .claudeCode {
            input.fileHandleForWriting.write(Data(prompt.utf8))
        }
        try? input.fileHandleForWriting.close()
        // Read as it comes, so a full pipe never holds the agent up.
        let errorHandle = errors.fileHandleForReading
        let errorText = Task.detached { errorHandle.readDataToEndOfFile() }
        let running = RunningProcess(process)

        return try await withTaskCancellationHandler {
            var reader = Reader(tool: tool, vault: vault, canEdit: canEdit)
            for try await line in output.fileHandleForReading.bytes.lines {
                for event in reader.read(line) { await update(event) }
                if let problem = reader.problem {
                    running.interrupt()
                    throw ChatError.service(status: 0, message: problem)
                }
            }
            process.waitUntilExit()
            let said = String(decoding: await errorText.value, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let failure = reader.failure { throw ChatError.service(status: Int(process.terminationStatus), message: failure) }
            guard process.terminationStatus == 0 else {
                throw ChatError.service(status: Int(process.terminationStatus),
                                        message: why(said, status: process.terminationStatus))
            }
            return reader.answer
        } onCancel: {
            // As a press of Control-C: the agent ends its turn.
            running.interrupt()
        }
    }

    /// The same with the Agent Client Protocol: the process is asked, and
    /// told to go once it has answered.
    private func respond(
        _ start: ACPTurn, start arguments: [String], update: @escaping @Sendable (Update) async -> Void
    ) async throws -> Answer {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
        process.arguments = ["-p", closedFolders(), executable.path] + arguments
        process.currentDirectoryURL = vault
        process.environment = environment
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let errorHandle = errors.fileHandleForReading
        let errorText = Task.detached { errorHandle.readDataToEndOfFile() }
        let running = RunningProcess(process)
        let writer = input.fileHandleForWriting
        // Written to once it has gone, the pipe would end Agate too.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)

        return try await withTaskCancellationHandler {
            defer {
                try? writer.close()
                running.terminate()
            }
            var turn = start
            try writer.write(contentsOf: Data((turn.start() + "\n").utf8))
            for try await line in output.fileHandleForReading.bytes.lines {
                for event in turn.read(line) {
                    switch event {
                    case .send(let line): try writer.write(contentsOf: Data((line + "\n").utf8))
                    case .text(let text): await update(.text(text))
                    case .step(let step): await update(.step(step))
                    case .finished:
                        return Answer(session: turn.session, text: turn.text, steps: turn.steps, deniedEdits: turn.deniedEdits)
                    case .failed(let why):
                        throw ChatError.service(status: 0, message: why == ACPTurn.signIn
                            ? String(localized: "Sign in to \(tool.name) first: run `\(tool.signIn)` in Terminal.") : why)
                    }
                }
            }
            // Gone before it had answered.
            try Task.checkCancellation()
            process.waitUntilExit()
            let said = String(decoding: await errorText.value, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ChatError.service(status: Int(process.terminationStatus),
                                    message: why(said, status: process.terminationStatus))
        } onCancel: {
            running.terminate()
        }
    }

    /// Why the agent stopped, from what it wrote on its way out: how to sign
    /// in when that is all it lacks, else its own words.
    private func why(_ said: String, status: Int32) -> String {
        if ["not logged in", "codex login"].contains(where: { said.localizedCaseInsensitiveContains($0) }) {
            return String(localized: "Sign in to \(tool.name) first: run `\(tool.signIn)` in Terminal.")
        }
        // Codex says this each time it starts.
        let lines = said.split(separator: "\n").filter { !$0.hasPrefix("Reading additional input from stdin") }
        return lines.isEmpty ? "\(tool.name) stopped (\(status))." : String(lines.joined(separator: "\n").suffix(400))
    }

    /// The models the agent says it has: it is started, asked, and told to
    /// go. No question is asked of a model.
    func models() async throws -> [ChatModelInfo] {
        let process = Process()
        process.currentDirectoryURL = vault
        process.environment = environment
        let query: ModelQuery
        if let start = tool.protocolArguments {
            query = ModelQuery(.agent(folder: vault))
            process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
            process.arguments = ["-p", closedFolders(), executable.path] + start
        } else {
            query = ModelQuery(tool == .codex ? .codex : .claudeCode)
            process.executableURL = executable
            process.arguments = tool == .codex ? ["app-server"]
                : ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"]
        }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let running = RunningProcess(process)
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        // One that never answers is not waited for.
        let limit = Task.detached {
            try await Task.sleep(for: .seconds(30))
            running.terminate()
        }
        defer {
            limit.cancel()
            // Its input closed, it goes by itself; told to if it doesn't.
            try? writer.close()
            Task.detached {
                try? await Task.sleep(for: .seconds(2))
                running.terminate()
            }
        }
        try writer.write(contentsOf: Data((query.start() + "\n").utf8))
        for try await line in output.fileHandleForReading.bytes.lines {
            switch query.read(line) {
            case .send(let lines): try writer.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
            case .models(let models): return models
            case .failed(let why): throw ChatError.service(status: 0, message: why)
            case nil: break
            }
        }
        return []
    }

    /// The folders the agent can't write in, held by the system whatever
    /// the agent does: these agents ask before they change a file, or not,
    /// as they are set. The person's own folders always, and the vault
    /// until they let it change notes.
    private func closedFolders() -> String {
        let home = Self.realPath(FileManager.default.homeDirectoryForCurrentUser)
        let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Library/Mobile Documents"]
            .map { "(subpath \(Self.quoted(home + "/" + $0)))" }
        let place = "(subpath \(Self.quoted(Self.realPath(vault))))"
        return """
            (version 1)
            (allow default)
            (deny file-write* \(folders.joined(separator: " ")))
            (\(canEdit ? "allow" : "deny") file-write* \(place))
            """
    }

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
            // The question comes on standard input.
            var arguments = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                             "--append-system-prompt", Self.instructions,
                             "--permission-mode", canEdit ? "acceptEdits" : "default",
                             "--allowedTools", "Read,Glob,Grep"]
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
        let vault: URL
        let canEdit: Bool
        var answer = Answer()
        var failure: String?
        /// Why there is no use waiting for the agent to end by itself.
        private(set) var problem: String?

        /// Claude Code tries ten times over some minutes. With no network,
        /// the first five, about ten seconds, say enough.
        private static let attemptsOffline = 5

        init(tool: CLITool, vault: URL, canEdit: Bool) {
            self.tool = tool
            self.vault = vault
            self.canEdit = canEdit
        }

        mutating func read(_ line: String) -> [Update] {
            guard let event = try? ToolValue.parse(Data(line.utf8)) else { return [] }
            return tool == .claudeCode ? readClaude(event) : readCodex(event)
        }

        private mutating func readClaude(_ event: ToolValue) -> [Update] {
            switch event["type"]?.string {
            case "system":
                if let id = event["session_id"]?.string { answer.session = id }
                switch event["subtype"]?.string {
                case "init":
                    if let folder = event["cwd"]?.string { checkFolder(folder) }
                case "api_retry":
                    return retry(event)
                default:
                    break
                }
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
                var updates: [Update] = []
                for block in event["message"]?["content"]?.array ?? [] where block["type"]?.string == "tool_use" {
                    let name = block["name"]?.string ?? ""
                    // Refused, a change is one it proposes, not a step.
                    if !canEdit, Self.edits.contains(name) { continue }
                    let step = Self.claudeStep(name, block["input"])
                    answer.steps.append(step)
                    updates.append(.step(step))
                }
                return updates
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

        /// A `claude` that starts the real one in a container can leave the
        /// vault behind: it would answer about, or change, other files.
        private mutating func checkFolder(_ folder: String) {
            guard URL(filePath: folder).resolvingSymlinksInPath().path != vault.resolvingSymlinksInPath().path else { return }
            problem = String(localized: "Claude Code can't see this vault: it opened \(folder) instead of \(vault.path). If it runs in a container on this Mac, share the vault's folder with it.")
        }

        /// The service did not answer, and Claude Code tries again. With no
        /// status, it was not even reached.
        private mutating func retry(_ event: ToolValue) -> [Update] {
            let attempt = Int(event["attempt"]?.number ?? 1)
            guard event["error_status"]?.number == nil else {
                return [.waiting(String(localized: "The service is busy. Trying again (\(attempt))…"))]
            }
            if attempt >= Self.attemptsOffline {
                problem = String(localized: "Claude Code can't connect. Check the network, and that `claude` answers in Terminal.")
                return []
            }
            return [.waiting(String(localized: "Can't connect. Trying again (\(attempt))…"))]
        }

        private mutating func readCodex(_ event: ToolValue) -> [Update] {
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
                    let step = "Ran " + (item["command"]?.string ?? "a command")
                    answer.steps.append(step)
                    return [.step(step)]
                case "file_change":
                    let paths = (item["changes"]?.array ?? []).compactMap { $0["path"]?.string }
                    if item["status"]?.string == "failed" {
                        answer.deniedEdits += paths
                        return []
                    }
                    let step = "Changed " + paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                    answer.steps.append(step)
                    return [.step(step)]
                case "mcp_tool_call":
                    let step = "Used " + (item["tool"]?.string ?? "a tool")
                    answer.steps.append(step)
                    return [.step(step)]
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
        static func claudeStep(_ name: String, _ input: ToolValue?) -> String {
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
