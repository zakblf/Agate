import Foundation
import VaultKit

// agate-mcp: Agate's tools for an AI, over the Model Context Protocol on
// standard input and output. An MCP client (Claude, Codex, an editor)
// starts it with the vault to work on:
//
//     agate-mcp --vault ~/Notes [--read-only]
//
// Messages are JSON-RPC, one a line. Nothing but messages goes to standard
// output; what goes wrong is said on standard error.

let usage = """
    Usage: agate-mcp --vault <folder> [--read-only]

    Serves the tools of Agate (https://github.com/zakblf/Agate) to an AI over MCP, on
    standard input and output.

      --vault <folder>  The vault: the folder that holds .agate/vault.json. AGATE_VAULT
                        can name it instead.
      --read-only       Offer only the tools that read.
      --version         Print the version.

    """

func fail(_ message: String, code: Int32 = 64) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

var vaultPath = ProcessInfo.processInfo.environment["AGATE_VAULT"]
var readOnly = false
var arguments = CommandLine.arguments.dropFirst().makeIterator()
while let argument = arguments.next() {
    switch argument {
    case "--vault":
        guard let path = arguments.next() else { fail("--vault needs a folder.\n\n" + usage) }
        vaultPath = path
    case "--read-only":
        readOnly = true
    case "--version":
        print("agate-mcp \(MCPServer.version)")
        exit(0)
    case "--help", "-h":
        print(usage, terminator: "")
        exit(0)
    default:
        fail("Unknown argument: \(argument)\n\n" + usage)
    }
}

guard let vaultPath, !vaultPath.isEmpty else { fail("Name the vault with --vault.\n\n" + usage) }
let root = URL(fileURLWithPath: (vaultPath as NSString).expandingTildeInPath).standardizedFileURL
// A folder that isn't a vault yet is not made into one: VaultStore would
// add .agate/vault.json to it.
let config = root.appendingPathComponent(VaultLayout.configDirectory).appendingPathComponent(VaultLayout.vaultConfigFile)
let placeholder = config.deletingLastPathComponent().appendingPathComponent("." + VaultLayout.vaultConfigFile + ".icloud")
guard FileManager.default.fileExists(atPath: config.path) || FileManager.default.fileExists(atPath: placeholder.path) else {
    fail("\(root.path) is not an Agate vault: it has no .agate/vault.json. Open it in Agate once first.", code: 66)
}

let server: MCPServer
do {
    let store = try VaultStore(root: root)
    // Its own index, out of the vault and next to the app's: rebuilt from
    // the files when missing.
    let index = try SearchIndex(url: SearchIndex.defaultLocation(forVault: root, reader: "mcp"))
    server = MCPServer(tools: AgateTools(store: store, index: index), readOnly: readOnly)
} catch {
    fail("Can't open the vault at \(root.path): \(error.localizedDescription)", code: 66)
}

let output = FileHandle.standardOutput
while let line = readLine(strippingNewline: true) {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
    if let answer = server.handle(line: line) {
        output.write(Data((answer + "\n").utf8))
    }
}
