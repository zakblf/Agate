# Agate's file format

Agate keeps everything in plain files, in a folder you own: notes are Markdown, settings are JSON. These pages describe those files exactly, so that a person, a script or an AI can read and change a vault without the app, and the app still opens it as it was meant.

> **Before 1.0, the format can still change.** Each settings file carries a `version`. When the format changes, these pages change in the same pull request, with a note on what moved.

## Pages

| Page | What it covers |
| --- | --- |
| [The vault](vault.md) | The folder, its bases and categories, `.agate/vault.json` |
| [Notes](notes.md) | Note files, their properties (frontmatter), tags, links, images |
| [Bases](bases.md) | A base's folder and its `base.json`: icon, color, templates, PDFs and images |
| [Fields](fields.md) | The ten field types and the shape of their values |
| [Views](views.md) | List, Cards, Table, and the board and checklist they become; sorts, filters, groups |
| [Locked notes and bases](locking.md) | What encryption writes to disk, and what never to touch |
| [Sync, conflicts and history](sync.md) | iCloud Drive, conflict copies, deleted items, earlier versions |
| [Changing a vault safely](writing-safely.md) | The rules for any tool that writes to a vault |
| [Recipes](recipes.md) | Complete examples: a reading list, a task board, importing notes |

## In short

```
My Vault/
├── .agate/
│   └── vault.json          the sidebar: categories, order, favorites, tag colors
├── Reads/                  a base: a folder at the top of the vault…
│   ├── base.json           …with a base.json: fields, views, templates
│   ├── Dune.md             a note: its title is its file name
│   ├── Foundation.md
│   ├── Lease.pdf           a PDF or an image is an item too
│   └── .assets/
│       └── dune.jpg        images shown in the base's notes
├── Journal.lockedbase/     a locked base: encrypted, never edit
└── Idea.md                 a note in no base yet
```

- A **base** is a folder at the top of the vault that holds a `base.json`. A folder without one is not shown.
- A **note** is a `.md` file directly inside a base, or at the top of the vault for one in no base yet. Its title is its file name. Its values are in a YAML frontmatter block at the top, each under the id of the base's field.
- A base is **flat**: files in its subfolders are not part of it, except images in `.assets/`.
- `base.json` says which **fields** a base has and how its **views** show its notes. Notes can hold other values too; the base's fields are the ones the views show and edit.
- Anything **locked** (`.locked`, `.lockedbase`, a `agate-locked` block) is encrypted: read around it, never change it.

## JSON Schemas

[`schema/base.schema.json`](schema/base.schema.json) and [`schema/vault.schema.json`](schema/vault.schema.json) describe `base.json` and `vault.json` in [JSON Schema](https://json-schema.org) (2020-12), so an editor or a tool can check a file before writing it. They name every key and value this version of Agate reads, and only those: a key they don't know is most likely a typo. An editor finds them with a `$schema` key at the top of the file, which Agate keeps:

```json
{ "$schema": "https://raw.githubusercontent.com/zakblf/Agate/main/docs/format/schema/base.schema.json" }
```

## Where this comes from

These pages describe what `Packages/VaultKit` reads and writes. The examples on them are read by VaultKit's tests (`FormatDocsTests`): an example that the app would read differently from what the page says breaks the build. `FormatSchemaTests` checks that the schemas name exactly the keys and values the code knows.
