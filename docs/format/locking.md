# Locked notes and bases

A person can lock a note, a PDF or image, or a whole base. What is locked is encrypted on the device with AES-256-GCM before it is written. Each locked item has a key of its own, stored next to it, itself encrypted with the vault's key. The vault's key never leaves the device's keychain.

**A tool without the vault's key can't read what is locked, and must never change it.** A single byte changed makes it impossible to open again. Read around it: what is listed below as in clear.

## What is on disk

### A locked note

The note keeps its file and its name. Its frontmatter stays in clear, so views can list, sort and filter it. Its text is replaced by one block:

````markdown
---
created: 2026-10-04T09:12:00+02:00
status: Private
---
```agate-locked
id: 6f1c…
key: <the note's key, encrypted with the vault's key>
<the text, encrypted with the note's key, over several lines>
```
````

The images only that note shows are encrypted too, each in a file of its own in `.assets/`.

| In clear | Encrypted |
| --- | --- |
| Title (file name), properties, cover | Text, the images only it shows |

### A locked PDF or image

`Name.pdf.locked`, `Photo.jpg.locked`: its name in clear, then its key and its bytes, encrypted. Its values stay in `base.json`, under `files`, by that `.locked` name.

### A locked base

A folder `Name.lockedbase/` at the top of the vault:

| File | What it holds |
| --- | --- |
| `lock.json` | In clear: the base's `icon`, `color` and its key (encrypted) |
| `base.sealed` | The base's settings (its `base.json`), encrypted |
| `<random>.locked` | One per note or file: its name and content, encrypted |
| `.sealed/` | Its other files, encrypted |

Only the base's name (the folder's), icon and color can be seen while it is locked. Its notes' titles and values can't.

### The vault's key check

`.agate/vault.json` holds `id` and `keyCheck` once encryption is set up. They are how each device finds the vault's key in its keychain and checks a recovery key. Never change or remove them.

## Rules for tools

- Never edit, rename, move or delete a `.locked` file, a `.lockedbase` folder, a `lock.json`, a `base.sealed`, or anything in `.sealed/`.
- Never change a note's ` ```agate-locked ` block, or add text before or after it.
- Never move a note into or out of a `.lockedbase` folder: a note in clear there is not part of the base, and is not protected.
- Never write the contents of a locked item anywhere, even after the person has opened it in the app.
- A locked note's properties are in clear and Agate changes them like any other note's. A tool may too, provided the block under them stays exactly as it is. When in doubt, leave locked notes alone.

Notes locked by the very first builds have a random name, `<random>.locked`, and show nothing until they are opened in the app, which converts them.
