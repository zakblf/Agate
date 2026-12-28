<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/lockup-white.svg">
    <img src="docs/brand/lockup-black.svg" width="320" alt="agate">
  </picture>
</p>

# Agate

A simple notes app for Mac and iPhone. Notes are Markdown files in folders you own, grouped in bases with views you shape (list, table, cards, kanban, checklist). Agate syncs reliably through iCloud Drive, encrypts what you choose, and has no server of its own: nothing leaves your devices, except what you ask an AI you connected.

- A chat that works on the vault, with the AI each person connects: an API key, a local model or, on Mac, an app such as Claude Code
- Interface rules, to read before touching the design: [docs/DESIGN.md](docs/DESIGN.md)
- The documentation site, for people and for AIs: [zakblf.github.io/Agate](https://zakblf.github.io/Agate/), with [llms.txt](https://zakblf.github.io/Agate/llms.txt). It is built from the pages below (`site/`).
- The file format, for anyone (person, script or AI) who reads or changes a vault without the app: [docs/format](docs/format/README.md)
- Connecting an AI to a vault over MCP: [docs/mcp.md](docs/mcp.md)
- For an AI working on the files: the [agate-vault skill](skills/agate-vault/SKILL.md)
- Brand (icon, logo, colors, type): [docs/BRAND.md](docs/BRAND.md)
- Privacy policy: [docs/PRIVACY.md](docs/PRIVACY.md) ([en français](docs/PRIVACY.fr.md))
- Targets macOS 26 and iOS 26 (Liquid Glass), in Swift and SwiftUI
- Status: v1, in daily use on Mac and iPhone; a TestFlight beta is next

## Building the app

You need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open Agate.xcodeproj
```

Then ⌘R in Xcode. The apps are signed with the team in `project.yml` (`DEVELOPMENT_TEAM`): replace it with yours.

The Xcode project isn't checked in: it is generated from `project.yml`. Run `xcodegen generate` again after adding or removing a file.

## How the code is laid out

| Folder | What's in it |
| --- | --- |
| `Packages/VaultKit` | All the logic, without interface: reading and writing notes, `base.json`, the SQLite index and search, watching the folder, encryption. Tested with `swift test`. |
| `App/Agate` | The Mac app, in SwiftUI and AppKit: sidebar, List, Table, Cards, Kanban and Checklist views, note panel, Markdown editor. |
| `App/AgateMobile` | The iPhone app, in SwiftUI and UIKit. |
| `App/AgateShare` | The iPhone Share extension, to save a web page or some text as a note in a base. |
| `App/Shared` | What both apps share: Markdown rendering, tables, colors and icons, translations. |
| `docs` | The design system, the brand, the file format, agate-mcp, the privacy policy and the speed measurements (`docs/perf`). |
| `site` | The documentation site, in [Starlight](https://starlight.astro.build): it copies in the pages of `docs` and the skill, and makes `llms.txt`. `npm run dev` in it shows it. |
| `skills` | The agate-vault skill, for an AI that works on a vault's files. |
| `scripts` | Demo and benchmark vaults, the speed measurements of both apps, and the CI build script. |

## Tests

```sh
cd Packages/VaultKit
swift test
```

CI runs these tests and builds both apps on every pull request that is ready for review, and runs the Mac app's benchmark on a 2,000-note vault every Monday or on demand (`.github/workflows/ci.yml`).

## License

Copyright (C) 2026 Zakaria BEL FAIDA.

The code is open source, under the [GNU Affero General Public License, version 3](LICENSE) only (`AGPL-3.0-only`): you can read, build, change and share it, and whoever distributes the app, or lets people use a changed version over a network, must offer its source under the same license. It comes without any warranty.

The name Agate, its icon and its logo are not under that license: see [TRADEMARKS.md](TRADEMARKS.md) before publishing a version of your own. The code Agate includes from others is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
