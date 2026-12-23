---
name: agate-vault
description: Read and change an Agate vault (notes in Markdown with YAML frontmatter, in bases with a base.json) the way the Agate app expects. Use when a folder has .agate/vault.json, or the person mentions Agate, its bases, fields or views.
---

# Working on an Agate vault

Agate is a notes app for Mac and iPhone that keeps everything in plain files: notes are Markdown, settings are JSON. The app reads the same files you do, so a change you make shows at once, as long as you follow the format.

The full format: https://github.com/zakblf/Agate/tree/main/docs/format (raw pages under `https://raw.githubusercontent.com/zakblf/Agate/main/docs/format/`). Read the page you need before writing something new to you.

## Prefer the tools when you have them

If the `agate` MCP server is connected (tools named `vault_overview`, `read_note`, `query_view`, `update_note`, `update_base`…), use it rather than editing files: it reads views as the app does, checks values and settings before writing, refuses what is locked, and guards against overwriting a note changed since you read it. Start with `vault_overview`. Pass the `version` that `read_note` or `get_base` gave to `update_note` or `update_base`. Use `dry_run` to show the person a change first, and ask before `trash_note`. Setup: https://github.com/zakblf/Agate/blob/main/docs/mcp.md

Without it, work on the files with the rules below.

## The layout

```
My Vault/
├── .agate/vault.json      the sidebar: categories, base order, favorites, tag colors
├── Reads/                 a base: a folder at the top of the vault…
│   ├── base.json          …with a base.json: fields, views, templates
│   ├── Dune.md            a note: its title is its file name
│   ├── Lease.pdf          a PDF or an image is an item too
│   └── .assets/dune.jpg   images the base's notes show
└── Journal.lockedbase/    a locked base: encrypted, never touch
```

- A **base** is a folder at the top of the vault with a `base.json`. Bases are flat: subfolders are ignored, except `.assets/`.
- A **note** is a `.md` file directly in a base. Its values are in YAML frontmatter, each under the **id** of one of the base's fields.
- `base.json` holds `fields` (`id`, `name`, `type`, `options`, `max`) and `views` (`list`, `table`, `cards`; a board is `cards` with `groupBy` a select field, a checklist a `list` with `checkbox`).

## Values by field type

| type | value | example |
| --- | --- | --- |
| text, url, image | a text | `author: Frank Herbert` |
| number | a number | `pages: 412` |
| rating | a number from 0 to `max` (default 5) | `rating: 4` |
| date | `YYYY-MM-DD` or ISO 8601 | `due: 2026-10-04` |
| select | one text, usually one of `options` | `status: Reading` |
| multiSelect | a list of texts, even of one | `genres: [sf]` |
| checkbox | `true` or `false` | `done: true` |
| link | `"[[Title]]"`, quoted | `sequel: "[[Dune Messiah]]"` |

`title`, `created` and `modified` are every item's own: `title` is the file name, `modified` the file's date, and a new note gets `created: 2026-10-04T09:12:00+02:00`.

## Rules

1. Read a file right before changing it, and change only what you mean to. Keep keys you don't know, and their order.
2. Write whole files at once (to a temporary file, then rename), in UTF-8 with `\n`.
3. Keep JSON valid, and use only the keys the format lists. Check `base.json` against `https://raw.githubusercontent.com/zakblf/Agate/main/docs/format/schema/base.schema.json`.
4. Keep the frontmatter valid YAML, from the file's first line.
5. To rename a field, change its `name`, never its `id`: notes hold their values under the id.
6. To rename a note, rename its file and rewrite the `[[links]]` to it. To move one, move its file and copy the images it shows from the old base's `.assets/`.
7. To delete, move to the Trash. Never erase.
8. Never touch what is locked: `.locked` files, `.lockedbase` folders, `agate-locked` blocks, `lock.json`, `base.sealed`, `.sealed/`. Never write `id` or `keyCheck` in `vault.json`, or anything in `.agate/deleted/`.
9. Never put a note in a subfolder of a base: Agate won't see it. At the top of the vault it is a note in no base, seen in Recent and in search only.

Agate keeps earlier versions only of its own writes: before a large change, make sure the person has a way back (Git, a copy, Time Machine).

The complete rules: https://github.com/zakblf/Agate/blob/main/docs/format/writing-safely.md
