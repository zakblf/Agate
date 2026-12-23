# Connecting an AI to a vault: agate-mcp

`agate-mcp` gives an AI the tools to read and change an Agate vault, over the [Model Context Protocol](https://modelcontextprotocol.io). Any MCP client can use it: Claude Code, Claude Desktop, Codex, an editor. It goes through the same code as the app (`Packages/VaultKit`), so the AI sees the bases, views and values as Agate shows them, and writes them as Agate would.

> The tools and the format may change before Agate 1.0.

## Install

With [Homebrew](https://brew.sh), from this repository, which is its own tap (Xcode 26 or its command-line tools):

```sh
brew tap zakblf/agate https://github.com/zakblf/Agate
brew install --HEAD zakblf/agate/agate-mcp
```

`brew upgrade --fetch-HEAD agate-mcp` brings it up to date. Without Homebrew, build it yourself:

```sh
git clone https://github.com/zakblf/Agate.git
cd Agate/Packages/VaultKit
swift build -c release --product agate-mcp
sudo cp .build/release/agate-mcp /usr/local/bin/
```

`agate-mcp --vault <folder>` serves one vault: the folder that holds `.agate/vault.json`. It won't make a vault of a folder that isn't one. `--read-only` offers only the tools that read.

In Agate on the Mac, **Settings › AI** gives the commands to copy, with the open vault's path.

## Connect it

Claude Code:

```sh
claude mcp add agate -- agate-mcp --vault ~/Notes
```

Claude Desktop, in `claude_desktop_config.json`, with the whole path (`/usr/local/bin` on an Intel Mac):

```json
{
  "mcpServers": {
    "agate": { "command": "/opt/homebrew/bin/agate-mcp", "args": ["--vault", "/Users/you/Notes"] }
  }
}
```

Codex, in `~/.codex/config.toml`:

```toml
[mcp_servers.agate]
command = "agate-mcp"
args = ["--vault", "/Users/you/Notes"]
```

A vault in iCloud Drive is under `~/Library/Mobile Documents/`. The first time, macOS may ask whether the client can reach it.

## The tools

| Tool | What it does |
| --- | --- |
| `vault_overview` | The bases, with their categories, fields and views. Locked bases by name only. |
| `get_base` | A base's `base.json` as on disk, with its version, every field a view can use, and what each view does. |
| `search_notes` | Notes by their words, title or values, and `#tags`, best first. |
| `read_note` | A note's values, text, links and version. |
| `query_view` | A base's notes as one of its views shows them: filtered, sorted, grouped on a board. |
| `backlinks` | The notes that link to a note. |
| `list_tags` | The tags, the most used first. |
| `create_note` | A note from its base's template, with values and text. |
| `update_note` | Values set or removed, text replaced or added to. |
| `rename_note` | A new title, with the links to the note rewritten. |
| `move_note` | To another base, with its images. |
| `trash_note` | To the system's Trash. Marked destructive, for the client to ask first. |
| `update_base` | A base's whole `base.json`, replaced. |
| `create_base` | A new base, optionally in a category. |

Paths are relative to the vault: a base's folder, then the file, `Books/Dune.md`. A note in no base, at the top of the vault, has only its file: `Idea.md`.

## What keeps the vault safe

- **Every tool that writes has `dry_run`**: it gives what it would write and writes nothing, so the AI can show the person a change first. Most MCP clients also ask the person before a tool that writes.
- **Versions**: `read_note` and `get_base` give a version. `update_note` and `update_base` take it, and write nothing when the file changed since, in Agate or on another device.
- **Checks**: values must have the shape of their field (a rating from 0 to its max, a date Agate reads, a list for a multi-select). Settings are read as the app reads them and refused when Agate would read them otherwise: a key it doesn't know, a view using a field the base lacks, an id taken twice. What Agate keeps but shows differently comes back as a warning.
- **What is locked stays locked**: a locked note gives its values, never its text, and can't be changed; a locked base gives only its name.
- **Nothing else in the folder**: paths are checked to be a note or file of a base, or a note at the top of the vault. `.agate/`, `.assets/` and anything else can't be read or written.
- **Nothing erased**: `trash_note` moves to the system's Trash.

Agate keeps earlier versions only of its own writes. Keep a way back for what an AI changes: a vault under Git, or Time Machine.

The format the tools read and write is described in [docs/format](format/README.md), for an AI that works on the files directly.

An AI that works on the files without agate-mcp, such as Claude Code in the vault's folder, can take the [agate-vault skill](../skills/agate-vault/SKILL.md): the format and the rules in one page. Copy its folder into `~/.claude/skills/` (or the skills folder of your agent).
