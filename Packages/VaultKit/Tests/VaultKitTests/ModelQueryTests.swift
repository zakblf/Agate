import Foundation
import Testing
@testable import VaultKit

/// The models an app or a provider says it has, and how hard each thinks.
struct ModelQueryTests {
    @Test func claudeCodeNamesItsModelsAndTheirEfforts() throws {
        let query = ModelQuery(.claudeCode)
        #expect(try ToolValue.parse(Data(query.start().utf8))["request"]?["subtype"]?.string == "initialize")
        #expect(query.read("Starting…") == nil)
        #expect(query.read(#"{"type":"system","subtype":"init"}"#) == nil)
        // As Claude Code 2.1 answers.
        let answer = #"{"type":"control_response","response":{"subtype":"success","request_id":"models","response":{"models":[{"value":"default","resolvedModel":"claude-opus-5-6","displayName":"Default (recommended)","description":"Use the default model (currently Opus 5.6) · $4/$20 per Mtok","supportedEffortLevels":["low","high"]},{"value":"opus","resolvedModel":"claude-opus-5-6","displayName":"Opus","description":"Opus 5.6 · For complex work","supportedEffortLevels":["low","high"]},{"value":"custom","resolvedModel":"mine","displayName":"Mine","description":"Custom model"}]}}}"#
        #expect(query.read(answer) == .models([
            ChatModelInfo(id: "opus", name: "Opus 5.6", efforts: ["low", "high"], isDefault: true),
            ChatModelInfo(id: "custom", name: "Mine"),
        ]))
    }

    @Test func codexIsAskedOnceItIsReady() throws {
        let query = ModelQuery(.codex)
        guard case .send(let lines)? = query.read(#"{"id":1,"result":{"userAgent":"codex"}}"#) else { Issue.record("Nothing to send"); return }
        #expect(try lines.map { try ToolValue.parse(Data($0.utf8))["method"]?.string } == ["initialized", "model/list"])
        #expect(query.read(#"{"method":"account/updated","params":{}}"#) == nil)
        let answer = #"{"id":2,"result":{"data":[{"id":"a","model":"a","displayName":"Model A","hidden":false,"isDefault":true,"defaultReasoningEffort":"medium","supportedReasoningEfforts":[{"reasoningEffort":"low","description":""},{"reasoningEffort":"medium","description":""},{"reasoningEffort":"persistent","description":""}]},{"id":"b","model":"b","displayName":"B","hidden":true}],"nextCursor":null}}"#
        #expect(query.read(answer) == .models([
            ChatModelInfo(id: "a", name: "Model A", efforts: ["low", "medium"], defaultEffort: "medium", isDefault: true),
        ]))
    }

    @Test func anAgentTellsTheEffortsOfTheModelInUse() {
        let query = ModelQuery(.agent(folder: URL(filePath: "/tmp")))
        let answer = #"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s","configOptions":[{"id":"m","category":"model","currentValue":"x","options":[{"value":"x","name":"X"},{"value":"y","name":"Y"}]},{"id":"t","category":"thought_level","currentValue":"low","options":[{"value":"low","name":"Low"},{"value":"high","name":"High"}]}]}}"#
        #expect(query.read(answer) == .models([
            ChatModelInfo(id: "x", name: "X", efforts: ["low", "high"], defaultEffort: "low", isDefault: true),
            ChatModelInfo(id: "y", name: "Y"),
        ]))
        let older = #"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"s","models":{"currentModelId":"x","availableModels":[{"modelId":"x","name":"X"}]}}}"#
        #expect(query.read(older) == .models([ChatModelInfo(id: "x", name: "X", isDefault: true)]))
        #expect(query.read(#"{"jsonrpc":"2.0","id":2,"error":{"code":-32000,"message":"Authentication required"}}"#) == .failed("Authentication required"))
    }

    @Test func providersTellTheirEffortsFromTheLeastToTheMost() {
        let anthropic: ToolValue = ["data": [["id": "a", "display_name": "A", "capabilities": ["effort": [
            "supported": true, "high": ["supported": true], "low": ["supported": true], "max": ["supported": false], "xhigh": .null,
        ]]], ["id": "b"]]]
        #expect(AnthropicWire.models(from: anthropic).map(\.efforts) == [["low", "high"], []])
        let router: ToolValue = ["data": [
            ["id": "a", "reasoning": ["mandatory": false, "supported_efforts": ["high", "low"], "default_effort": "low"]],
            ["id": "b", "reasoning": ["mandatory": false, "supported_efforts": .null]], ["id": "c"],
        ]]
        #expect(OpenAIWire.models(from: router).map(\.efforts) == [["low", "high"], ["low", "medium", "high"], []])
        #expect(OpenAIWire.models(from: router).first?.defaultEffort == "low")
    }

    @Test func theEffortIsSentWhenOneIsPicked() throws {
        func body(_ provider: ChatProvider, effort: String?) throws -> ToolValue {
            let chat = ChatRequest(model: "m", effort: effort, system: "", messages: [], tools: [])
            let client = ChatClient(provider: provider, key: "k")
            let request = try provider.format == .anthropic ? AnthropicWire.request(chat, client: client) : OpenAIWire.request(chat, client: client)
            return try ToolValue.parse(request.httpBody ?? Data())
        }
        let anthropic = ChatProvider.presets[0], router = ChatProvider.presets[4]
        #expect(try body(anthropic, effort: "max")["output_config"]?["effort"]?.string == "max")
        #expect(try body(anthropic, effort: nil)["output_config"] == nil)
        #expect(try body(router, effort: "high")["reasoning"]?["effort"]?.string == "high")
        #expect(try body(router, effort: nil)["reasoning"] == nil)
    }
}
