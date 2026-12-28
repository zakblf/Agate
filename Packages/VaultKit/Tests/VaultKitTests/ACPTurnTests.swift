import Foundation
import Testing
@testable import VaultKit

/// A question to an agent that speaks the Agent Client Protocol: the lines
/// written to it, and what is read of its own.
struct ACPTurnTests {
    let vault = FileManager.default.temporaryDirectory.appending(path: "acp-vault")

    func make(session: String? = nil, canEdit: Bool = false) -> ACPTurn {
        ACPTurn(folder: vault, question: "Which?", opening: "You are in Agate. Which?", session: session, canEdit: canEdit)
    }

    /// The message of a `send`.
    func sent(_ events: [ACPTurn.Event]) throws -> JSONValue {
        guard case .send(let line)? = events.first else { return .null }
        return try JSONValue.parse(Data(line.utf8))
    }

    /// Up to the question asked, in a new session.
    func asked(canEdit: Bool = false) -> ACPTurn {
        var turn = make(canEdit: canEdit)
        _ = turn.start()
        _ = turn.read(#"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentCapabilities":{}}}"#)
        _ = turn.read(#"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s1"}}"#)
        return turn
    }

    @Test func aNewSessionIsOpenedThenAsked() throws {
        var turn = make()
        let first = try JSONValue.parse(Data(turn.start().utf8))
        #expect(first["method"]?.string == "initialize")
        #expect(first["params"]?["protocolVersion"]?.number == 1)
        // What an agent prints that isn't a message.
        #expect(turn.read("Loaded cached credentials.").isEmpty)
        let open = try sent(turn.read(#"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":true}}}"#))
        #expect(open["method"]?.string == "session/new")
        #expect(open["params"]?["cwd"]?.string == vault.path)
        let prompt = try sent(turn.read(#"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s1"}}"#))
        #expect(prompt["method"]?.string == "session/prompt")
        #expect(prompt["params"]?["sessionId"]?.string == "s1")
        #expect(prompt["params"]?["prompt"]?.array?.first?["text"]?.string == "You are in Agate. Which?")
        #expect(turn.session == "s1")
    }

    @Test func theAnswerIsReadAsItComes() {
        var turn = asked()
        func say(_ text: String, _ id: String) -> [ACPTurn.Event] {
            turn.read(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s1","update":{"sessionUpdate":"agent_message_chunk","messageId":"\#(id)","content":{"type":"text","text":"\#(text)"}}}}"#)
        }
        #expect(say("Let me", "a") == [.text("Let me")])
        #expect(say(" look.", "a") == [.text(" look.")])
        #expect(turn.read(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s1","update":{"sessionUpdate":"tool_call","toolCallId":"c1","title":"Read file","kind":"read","status":"pending","locations":[{"path":"/v/Reads/Dune.md"}]}}}"#).isEmpty)
        #expect(turn.read(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"c1","status":"completed"}}}"#) == [.step("Read Dune.md")])
        #expect(say("Dune.", "b") == [.text("\n\nDune.")])
        #expect(turn.read(#"{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}"#) == [.finished])
        #expect(turn.text == "Let me look.\n\nDune.")
        #expect(turn.steps == ["Read Dune.md"])
    }

    @Test func aSessionIsTakenUpAgain() throws {
        var turn = make(session: "old")
        _ = turn.start()
        let load = try sent(turn.read(#"{"jsonrpc":"2.0","id":1,"result":{"agentCapabilities":{"loadSession":true}}}"#))
        #expect(load["method"]?.string == "session/load")
        // What was said is told again, and not shown twice.
        #expect(turn.read(#"{"jsonrpc":"2.0","method":"session/update","params":{"update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Before"}}}}"#).isEmpty)
        let prompt = try sent(turn.read(#"{"jsonrpc":"2.0","id":2,"result":null}"#))
        #expect(prompt["params"]?["prompt"]?.array?.first?["text"]?.string == "Which?")

        var other = make(session: "old")
        _ = other.start()
        let resume = try sent(other.read(#"{"jsonrpc":"2.0","id":1,"result":{"agentCapabilities":{"loadSession":true,"sessionCapabilities":{"resume":{}}}}}"#))
        #expect(resume["method"]?.string == "session/resume")
        // Gone: a new one, told everything.
        let open = try sent(other.read(#"{"jsonrpc":"2.0","id":2,"error":{"code":-32602,"message":"No such session"}}"#))
        #expect(open["method"]?.string == "session/new")
    }

    /// The option picked when the agent asks to do `call`.
    func picked(_ call: String, canEdit: Bool, denied: [String] = []) throws -> String? {
        var turn = asked(canEdit: canEdit)
        let reply = try sent(turn.read(#"{"jsonrpc":"2.0","id":9,"method":"session/request_permission","params":{"sessionId":"s1","toolCall":\#(call),"options":[{"optionId":"always","kind":"allow_always"},{"optionId":"once","kind":"allow_once"},{"optionId":"no","kind":"reject_once"}]}}"#))
        #expect(reply["id"]?.number == 9)
        #expect(turn.deniedEdits == denied)
        return reply["result"]?["outcome"]?["optionId"]?.string
    }

    @Test func onlyTheVaultIsChangedAndOnlyWhenAllowed() throws {
        let note = vault.appending(path: "Reads/Dune.md").path
        let edit = #"{"toolCallId":"c","kind":"edit","locations":[{"path":"\#(note)"}]}"#
        #expect(try picked(edit, canEdit: true) == "once")
        #expect(try picked(edit, canEdit: false, denied: [note]) == "no")
        #expect(try picked(#"{"toolCallId":"c","kind":"read","locations":[{"path":"\#(note)"}]}"#, canEdit: false) == "once")
        #expect(try picked(#"{"toolCallId":"c","kind":"search","locations":[{"path":"\#(vault.path)"}]}"#, canEdit: false) == "once")
        // It reads nothing out of the vault, even when it may change notes.
        for path in ["/etc/hosts", vault.path + "/../other.md", vault.path + "2/Dune.md"] {
            #expect(try picked(#"{"toolCallId":"c","kind":"read","locations":[{"path":"\#(path)"}]}"#, canEdit: true) == "no")
        }
        let image = vault.path + "/Reads/.assets/dune.jpg"
        #expect(try picked(#"{"toolCallId":"c","kind":"edit","locations":[{"path":"\#(image)"}]}"#, canEdit: true) == "once")
        // Out of the vault, by the way of it, in its settings or another
        // app's, or nowhere said.
        for path in ["/etc/hosts"] + ["/../other.md", "/.agate/space.json", "/.Agate/space.json", "/.git/hooks/pre-commit", "/Reads/.claude/x"]
            .map({ vault.path + $0 }) {
            #expect(try picked(#"{"toolCallId":"c","kind":"edit","locations":[{"path":"\#(path)"}]}"#, canEdit: true, denied: [path]) == "no")
        }
        #expect(try picked(#"{"toolCallId":"c","kind":"edit"}"#, canEdit: true) == "no")
        // No command, and nothing it doesn't name.
        #expect(try picked(#"{"toolCallId":"c","kind":"execute","title":"rm -rf ."}"#, canEdit: true) == "no")
        #expect(try picked(#"{"toolCallId":"c","title":"Something"}"#, canEdit: true) == "no")
    }

    @Test func whatGoesWrongIsSaid() throws {
        var turn = make()
        _ = turn.start()
        _ = turn.read(#"{"jsonrpc":"2.0","id":1,"result":{}}"#)
        #expect(turn.read(#"{"jsonrpc":"2.0","id":2,"error":{"code":-32000,"message":"Authentication required"}}"#) == [.failed(ACPTurn.signIn)])

        var other = asked()
        // What it asks of a client Agate isn't.
        let reply = try sent(other.read(#"{"jsonrpc":"2.0","id":4,"method":"terminal/create","params":{}}"#))
        #expect(reply["error"]?["code"]?.number == -32601)
        #expect(other.read(#"{"jsonrpc":"2.0","id":3,"error":{"code":-32603,"message":"Out of credits"}}"#) == [.failed("Out of credits")])
    }

    @Test func theModelThenTheEffortAreSetBeforeTheQuestion() throws {
        func options(_ model: String, _ effort: String) -> String {
            #""configOptions":[{"id":"m","category":"model","type":"select","currentValue":"\#(model)","options":[{"group":"g","name":"G","options":[{"value":"fast","name":"Fast"},{"value":"deep","name":"Deep"}]}]},{"id":"t","category":"thought_level","type":"select","currentValue":"\#(effort)","options":[{"value":"low","name":"Low"},{"value":"high","name":"High"}]}]"#
        }
        var turn = ACPTurn(folder: vault, question: "Which?", opening: "Which?", session: nil, canEdit: false, model: "deep", effort: "high")
        _ = turn.start()
        _ = turn.read(#"{"jsonrpc":"2.0","id":1,"result":{}}"#)
        let model = try sent(turn.read(#"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s1",\#(options("fast", "low"))}}"#))
        #expect(model["method"]?.string == "session/set_config_option")
        #expect(model["params"]?["configId"]?.string == "m")
        #expect(model["params"]?["value"]?.string == "deep")
        let effort = try sent(turn.read(#"{"jsonrpc":"2.0","id":3,"result":{\#(options("deep", "low"))}}"#))
        #expect(effort["params"]?["configId"]?.string == "t")
        #expect(effort["params"]?["value"]?.string == "high")
        let prompt = try sent(turn.read(#"{"jsonrpc":"2.0","id":4,"result":{\#(options("deep", "high"))}}"#))
        #expect(prompt["method"]?.string == "session/prompt")
    }

    @Test func aModelItNoLongerHasIsNotAsked() throws {
        var turn = ACPTurn(folder: vault, question: "Which?", opening: "Which?", session: nil, canEdit: false, model: "gone", effort: "high")
        _ = turn.start()
        _ = turn.read(#"{"jsonrpc":"2.0","id":1,"result":{}}"#)
        let prompt = try sent(turn.read(#"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s1"}}"#))
        #expect(prompt["method"]?.string == "session/prompt")
    }
}
