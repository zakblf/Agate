import Foundation
import Testing
@testable import VaultKit

/// `agate-mcp`'s answers, as an MCP client gets them: from a client of
/// either era of the protocol, on the vault of books of `AgateToolsTests`.
@Suite struct MCPServerTests {
    typealias Library = AgateToolsTests.Library

    func server(_ library: Library, readOnly: Bool = false) -> MCPServer {
        MCPServer(tools: library.tools, readOnly: readOnly)
    }

    func request(_ method: String, _ params: ToolValue = [:], id: ToolValue = 1) -> ToolValue {
        ["jsonrpc": "2.0", "id": id, "method": .string(method), "params": params]
    }

    /// Params of a 2026-07-28 request: its version in `_meta`.
    func modern(_ params: [String: ToolValue] = [:]) -> ToolValue {
        var params = params
        params["_meta"] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [:]]
        return .object(params)
    }

    // MARK: Opening

    @Test func aClientThatSaysInitializeGetsItsVersion() throws {
        let library = try Library()
        let answer = try #require(server(library).handle(request("initialize", [
            "protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"],
        ])))
        #expect(answer["id"] == 1)
        #expect(answer["result"]?["protocolVersion"] == "2025-06-18")
        #expect(answer["result"]?["capabilities"]?["tools"] != nil)
        #expect(answer["result"]?["serverInfo"]?["name"] == "agate")
        #expect(answer["result"]?["instructions"]?.string?.contains("vault_overview") == true)
        // A version it doesn't know gets the newest it does.
        let newer = try #require(server(library).handle(request("initialize", ["protocolVersion": "2099-01-01"])))
        #expect(newer["result"]?["protocolVersion"] == "2025-11-25")
        // The notification that follows gets no answer.
        #expect(server(library).handle(["jsonrpc": "2.0", "method": "notifications/initialized"]) == nil)
        #expect(server(library).handle(request("ping"))?["result"] == [:])
    }

    @Test func aStatelessClientDiscoversTheServer() throws {
        let library = try Library()
        let answer = try #require(server(library).handle(request("server/discover", modern())))
        let result = try #require(answer["result"])
        #expect(result["resultType"] == "complete")
        #expect(result["supportedVersions"] == ["2026-07-28"])
        #expect(result["capabilities"]?["tools"] != nil)
        #expect(result["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "agate")
        #expect(result["ttlMs"] != nil)
        #expect(result["cacheScope"] == "private")
    }

    @Test func aVersionTheServerDoesntSpeakIsRefusedWithThoseItDoes() throws {
        let library = try Library()
        var params = [String: ToolValue]()
        params["_meta"] = ["io.modelcontextprotocol/protocolVersion": "1900-01-01"]
        let answer = try #require(server(library).handle(request("tools/list", .object(params))))
        #expect(answer["error"]?["code"] == -32022)
        #expect(answer["error"]?["data"]?["requested"] == "1900-01-01")
        #expect(answer["error"]?["data"]?["supported"]?.array?.contains("2026-07-28") == true)
    }

    // MARK: Tools

    @Test func theToolsAreListedWithWhatTheyMayDo() throws {
        let library = try Library()
        let tools = try #require(server(library).handle(request("tools/list"))?["result"]?["tools"]?.array)
        #expect(tools.compactMap { $0["name"]?.string } == AgateTools.definitions.map(\.name))
        let read = try #require(tools.first { $0["name"] == "read_note" })
        #expect(read["annotations"]?["readOnlyHint"] == true)
        #expect(read["inputSchema"]?["required"] == ["path"])
        let trash = try #require(tools.first { $0["name"] == "trash_note" })
        #expect(trash["annotations"]?["readOnlyHint"] == false)
        #expect(trash["annotations"]?["destructiveHint"] == true)

        // Read-only: only those that read.
        let readOnly = try #require(server(library, readOnly: true).handle(request("tools/list"))?["result"]?["tools"]?.array)
        #expect(readOnly.allSatisfy { $0["annotations"]?["readOnlyHint"] == true })
        #expect(readOnly.count == AgateTools.definitions.filter(\.isReadOnly).count)
    }

    @Test func aToolCallGivesItsResultAsTextAndAsJSON() throws {
        let library = try Library()
        let answer = try #require(server(library).handle(request("tools/call", modern([
            "name": "read_note", "arguments": ["path": "Books/Dune.md"],
        ]))))
        let result = try #require(answer["result"])
        #expect(result["isError"] == false)
        #expect(result["resultType"] == "complete")
        #expect(result["structuredContent"]?["title"] == "Dune")
        let text = try #require(result["content"]?.array?.first?["text"]?.string)
        #expect(try ToolValue.parse(Data(text.utf8)) == result["structuredContent"])
    }

    @Test func aToolThatFailsSaysWhyToTheAI() throws {
        let library = try Library()
        let missing = try #require(server(library).handle(request("tools/call", ["name": "read_note", "arguments": [:]]))?["result"])
        #expect(missing["isError"] == true)
        #expect(missing["content"]?.array?.first?["text"] == "The argument “path” is required.")

        // A write, from a server started read-only.
        let write = try #require(server(library, readOnly: true).handle(request("tools/call", [
            "name": "trash_note", "arguments": ["path": "Books/Dune.md"],
        ]))?["result"])
        #expect(write["isError"] == true)
        #expect(FileManager.default.fileExists(atPath: library.books.appendingPathComponent("Dune.md").path))

        // A tool there isn't, or a method: an error of the protocol.
        #expect(server(library).handle(request("tools/call", ["name": "nope"]))?["error"]?["code"] == -32602)
        #expect(server(library).handle(request("resources/list"))?["error"]?["code"] == -32601)
    }

    @Test func linesAreReadAndWrittenAsJSON() throws {
        let library = try Library()
        let line = try #require(server(library).handle(line: #"{"jsonrpc":"2.0","id":"a","method":"ping"}"#))
        #expect(line == #"{"id":"a","jsonrpc":"2.0","result":{}}"#)
        #expect(!line.contains("\n"))
        let broken = try #require(server(library).handle(line: "{not json"))
        #expect(try ToolValue.parse(Data(broken.utf8))["error"]?["code"] == -32700)
        #expect(server(library).handle(line: #"{"jsonrpc":"2.0","id":3,"result":{}}"#) == nil)
        // A note's text with lines in it stays on one line.
        let call = #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"read_note","arguments":{"path":"Books/Dune.md","raw":true}}}"#
        #expect(try #require(server(library).handle(line: call)).contains("\n") == false)
    }
}
