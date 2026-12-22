# Third-party code

Agate is under the [MIT license](LICENSE). It includes or links the following code, each under its own license.

## Swift packages

Fetched by Swift Package Manager when the project is built (`Packages/VaultKit/Package.swift`, `project.yml`).

| Package | Used for | License |
| --- | --- | --- |
| [GRDB.swift](https://github.com/groue/GRDB.swift), Gwendal Roué | The search index, in SQLite | MIT |
| [Yams](https://github.com/jpsim/Yams), JP Simard | Reading and writing the YAML of notes | MIT |
| [shiki-swift](https://github.com/fayazara/shiki-swift), Fayaz Ahmed | Coloring code blocks | MIT |
| [Shiki's grammars and themes](https://github.com/shikijs/textmate-grammars-themes), shipped with shiki-swift | The code languages Agate colors | MIT, and each grammar's own license |

## JavaScript in the apps

| File | What it is | License |
| --- | --- | --- |
| `App/Shared/Pele/pele.global.js` | [Pele](https://github.com/obsidianmd/pele) 1.13.0, by kepano: Mermaid diagrams | MIT, in `App/Shared/Pele/Pele-LICENSE.txt` |
| `App/AgateShare/Share.js` | The Share extension's page reader, built from [Save to Agate](https://github.com/zakblf/save-to-agate) (`npm run build`, then `dist-ios/Share.js`). It bundles [Defuddle](https://github.com/kepano/defuddle) by Steph Ango, with [Turndown](https://github.com/mixmark-io/turndown) by Dom Christie and [mathml-to-latex](https://github.com/asnunes/mathml-to-latex) | MIT, each |

## Images

| Files | What they are | License |
| --- | --- | --- |
| `App/Agate/Assets.xcassets/model-*` | The logos of the apps and providers the chat answers with, drawn from [Lobe Icons](https://github.com/lobehub/lobe-icons) | MIT; each logo is its owner's trademark, shown only to name it |

The full text of each license is in its project's repository.
