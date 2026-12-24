# The vault

A vault is a folder, anywhere: in iCloud Drive to sync between the Mac and the iPhone, or on one device only. Agate opens any folder as a vault. The first time, it adds `.agate/vault.json`; it changes nothing else.

## What Agate reads at the top of the vault

| Entry | What Agate does with it |
| --- | --- |
| A folder with a `base.json` | A base, named after the folder ([Bases](bases.md)) |
| A folder named `Name.lockedbase` | A locked base ([Locked notes and bases](locking.md)) |
| `.agate/` | The vault's own settings and the items deleted a moment ago |
| Any other folder | Ignored: not shown, never changed |
| A `.md` file | A note in no base: it shows in Recent and in search, until it is moved to a base ([Notes](notes.md)) |
| Any other file at the top | Ignored: a PDF or an image must be in a base |
| Hidden files and folders (`.obsidian`, `.git`…) | Ignored |

So a vault can be shared with another app, such as Obsidian: Agate only looks at the folders that have a `base.json`, and at the notes beside them.

## Names

A base's folder name is its name and its id everywhere else (in `vault.json`, in favorites). A note's file name is its title. Agate writes names that work on macOS, iOS and in iCloud Drive:

- `/` and `:` become `-`, a line break a space.
- No leading dot (it would hide the file), no spaces at either end.
- At most 200 characters.
- When a name is taken, the next one is `Name 2`, then `Name 3`, and so on.

Names are compared without regard to case: `Dune.md` and `dune.md` are the same note on a Mac.

## `.agate/vault.json`

The vault's settings: its icon, which bases are in which category, their order, the favorites and the colors of tags.

```json vault.json
{
  "version": 2,
  "icon": "books.vertical",
  "categories": [
    { "name": "Reading", "bases": ["Reads", "Articles"] },
    { "name": "Work", "bases": ["Projects"] }
  ],
  "baseOrder": ["Inbox", "Journal"],
  "favorites": ["Reads", "Inbox"],
  "tagColors": { "sf": "purple", "urgent": "red" }
}
```

| Key | Type | Meaning |
| --- | --- | --- |
| `version` | number | `2`. Version 1 kept bases inside group folders; Agate brings them to the top on opening. |
| `icon` | text | What the vault is drawn with in the lists of vaults: an emoji, or the name of one of Apple's symbols, as a base's `icon`. Without one, a box (`archivebox`). |
| `categories` | list | The sidebar's categories, in order. Each has a `name` and its `bases`, by folder name, in order. A base is in one category at most. |
| `baseOrder` | list of names | The order of the bases in no category. Bases it doesn't name come after, by name. |
| `favorites` | list of names | The bases shown on Home, by folder name. |
| `tagColors` | object | A color picked for a tag or a choice value, by its text. See the colors below. Without one, a value takes a color derived from its text. |
| `id`, `keyCheck` | text | Set once, when encryption is turned on. **Never write, change or remove them**: without them, no locked note can be opened again. |
| `order` | object | Read once from version 1, never written again. |

A category is only a label in this file: moving a base to another category moves no file. A name that matches no folder is kept, so a base put back from the Trash returns to its place.

Missing keys take their default (empty), so a hand-written `vault.json` with only `"version": 2` is valid.

## Colors

Tags and choice values take one of nine colors, written by these names:

| Name in the files | Shown as |
| --- | --- |
| `orange` | Apricot |
| `red` | Coral |
| `pink` | Rose |
| `purple` | Lilac |
| `blue` | Sky |
| `teal` | Lagoon |
| `green` | Mint |
| `yellow` | Honey |
| `gray` | Ash |

Any other name is ignored.
