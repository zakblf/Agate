import Foundation

/// `AgateTools` served over the Model Context Protocol: one JSON-RPC
/// message in, its answer out, for `agate-mcp` to read from its standard
/// input and write to its output, a message a line.
///
/// It speaks both eras of the protocol: the stateless one of 2026-07-28,
/// where each request carries its version in `_meta` and `server/discover`
/// tells what the server supports, and the earlier ones, opened with an
/// `initialize` handshake, which most clients still send.
public struct MCPServer: Sendable {
    public static let name = "agate"
    public static let version = "0.1.0"
    /// Versions said in each request's `_meta`.
    public static let modernVersions = ["2026-07-28"]
    /// Versions agreed on by `initialize`, newest first.
    public static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    public let tools: AgateTools
    /// Whether only the tools that read are offered: `--read-only`.
    public var readOnly: Bool

    public init(tools: AgateTools, readOnly: Bool = false) {
        self.tools = tools
        self.readOnly = readOnly
    }

    static let metaVersion = "io.modelcontextprotocol/protocolVersion"
    static let metaServerInfo = "io.modelcontextprotocol/serverInfo"

    /// What an AI is told of the server once, before it calls a tool.
    public static let instructions = """
        This server works on an Agate vault: notes kept as Markdown files with YAML frontmatter, \
        in bases (the folders at the top of the vault), each with a base.json that defines its \
        fields and views. Start with vault_overview. Read before you write: update_note and \
        update_base take the version that read_note and get_base gave, and write nothing when the \
        file changed since. Use dry_run to show the person a change before making it, and ask \
        before trash_note. Locked notes and bases can only be opened in Agate. The format is \
        described at \(AgateTools.formatDocs).
        """

    static var serverInfo: ToolValue {
        ["name": .string(name), "title": "Agate", "version": .string(version)]
    }

    /// The tools offered.
    var definitions: [ToolDefinition] {
        AgateTools.definitions.filter { !readOnly || $0.isReadOnly }
    }

    // MARK: Messages

    /// The answer to one line of JSON, as a line of JSON; nil when there is
    /// none to give: a notification, or a client's answer.
    public func handle(line: String) -> String? {
        guard let message = try? ToolValue.parse(Data(line.utf8)) else {
            return Self.error(id: .null, code: -32700, message: "The message is not JSON.").json()
        }
        return handle(message)?.json()
    }

    /// The answer to one JSON-RPC message.
    public func handle(_ message: ToolValue) -> ToolValue? {
        guard let object = message.object else {
            return Self.error(id: .null, code: -32600, message: "A message is one JSON object.")
        }
        // A notification, or the client's answer to a request: nothing to say.
        guard let method = object["method"]?.string else { return nil }
        guard let id = object["id"], id != .null else { return nil }
        let params = object["params"]?.object ?? [:]
        let requested = params["_meta"]?["io.modelcontextprotocol/protocolVersion"]?.string
        if let requested, !Self.modernVersions.contains(requested) {
            return Self.error(id: id, code: -32022, message: "Unsupported protocol version", data: [
                "supported": ToolValue(Self.modernVersions + Self.legacyVersions), "requested": .string(requested),
            ])
        }
        let isModern = requested != nil
        do {
            var result = try answer(method, params: params)
            if isModern {
                result["resultType"] = "complete"
                var meta = result["_meta"]?.object ?? [:]
                meta[Self.metaServerInfo] = Self.serverInfo
                result["_meta"] = .object(meta)
            }
            return ["jsonrpc": "2.0", "id": id, "result": .object(result)]
        } catch let error as RPCError {
            return Self.error(id: id, code: error.code, message: error.message)
        } catch {
            return Self.error(id: id, code: -32603, message: error.localizedDescription)
        }
    }

    struct RPCError: Error {
        var code: Int
        var message: String
    }

    func answer(_ method: String, params: [String: ToolValue]) throws -> [String: ToolValue] {
        switch method {
        case "initialize":
            let asked = params["protocolVersion"]?.string ?? ""
            return [
                "protocolVersion": .string(Self.legacyVersions.contains(asked) ? asked : Self.legacyVersions[0]),
                "capabilities": ["tools": [:]],
                "serverInfo": Self.serverInfo,
                "instructions": .string(Self.instructions),
            ]
        case "ping":
            return [:]
        case "server/discover":
            return [
                "supportedVersions": ToolValue(Self.modernVersions),
                "capabilities": ["tools": [:]],
                "instructions": .string(Self.instructions),
                "ttlMs": 3_600_000,
                "cacheScope": "private",
            ]
        case "tools/list":
            return ["tools": .array(definitions.map(Self.describe)), "ttlMs": 3_600_000, "cacheScope": "private"]
        case "tools/call":
            guard let name = params["name"]?.string else { throw RPCError(code: -32602, message: "tools/call needs the tool's name.") }
            guard let definition = AgateTools.definition(named: name) else {
                throw RPCError(code: -32602, message: "Unknown tool: \(name).")
            }
            if readOnly, !definition.isReadOnly {
                return Self.toolError("agate-mcp was started with --read-only: \(name) can't change the vault.")
            }
            do {
                let value = try tools.call(name, arguments: params["arguments"] ?? .object([:]))
                return [
                    "content": [["type": "text", "text": .string(value.json())]],
                    "structuredContent": value,
                    "isError": false,
                ]
            } catch let error as ToolError {
                return Self.toolError(error.localizedDescription)
            } catch {
                return Self.toolError("Agate couldn't do it: \(error.localizedDescription)")
            }
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method).")
        }
    }

    /// A tool, as `tools/list` gives it.
    static func describe(_ definition: ToolDefinition) -> ToolValue {
        [
            "name": .string(definition.name),
            "title": .string(definition.title),
            "description": .string(definition.description),
            "inputSchema": definition.inputSchema,
            "annotations": [
                "title": .string(definition.title),
                "readOnlyHint": .bool(definition.isReadOnly),
                "destructiveHint": .bool(definition.isDestructive),
                "idempotentHint": .bool(definition.isReadOnly),
                "openWorldHint": false,
            ],
        ]
    }

    /// A tool's failure, which the AI reads to correct its call.
    static func toolError(_ message: String) -> [String: ToolValue] {
        ["content": [["type": "text", "text": .string(message)]], "isError": true]
    }

    static func error(id: ToolValue, code: Int, message: String, data: ToolValue? = nil) -> ToolValue {
        var error: [String: ToolValue] = ["code": .number(Double(code)), "message": .string(message)]
        if let data { error["data"] = data }
        return ["jsonrpc": "2.0", "id": id, "error": .object(error)]
    }
}
