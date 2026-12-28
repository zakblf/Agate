# Notes

A note is a Markdown file, `.md` (or `.markdown`), directly inside a base's folder, or at the top of the vault for a file put there by hand, in no base yet: Agate makes every note in a base, and shows this one in Recent and in search only. Its **title is its file name** without the extension: renaming the file renames the note. There is no title inside the file.

```markdown note
---
created: 2026-10-04T09:12:00+02:00
tags: [sf, classic]
author: Frank Herbert
status: Done
rating: 5
finished: 2026-11-02
---
A desert planet, a spice, and a boy who sees too far.

## Quotes

> Fear is the mind-killer.

See also [[Foundation]] and #to-lend.

![](.assets/dune.jpg)
```

## Properties

The block between the two `---` lines at the very top is the note's **frontmatter**, in YAML. Each `key: value` line is a property. The base's `fields` give some of these keys a name and a type ([Fields](fields.md)); the key is the field's `id`, not its name.

- The block must start on the first line, with `---`, and end with a line `---` (or `...`).
- A note may have no frontmatter at all: it is then all text.
- A note may hold keys the base has no field for. Agate keeps them, writes them back unchanged and shows them nowhere.
- When the YAML can't be read, Agate keeps the whole file as text and changes none of its properties until it is fixed. It never rewrites a block it can't read.
- When a note is saved and its properties didn't change, their text is written back byte for byte: comments, quotes and order survive. When one changes, Agate writes the block again, keeping the order of the keys.

How a value is read:

| In the file | Read as |
| --- | --- |
| `true`, `false` | a checkbox's value |
| `12`, `4.5`, `-3` | a number |
| `12.50` | the number 12.5, written back as `12.50` while it doesn't change |
| `+33612345678`, `0612345678`, a number of more than 15 digits | text: a number would lose the `+`, the leading zero or digits |
| `2026-10-04` | text, which a Date field reads as a day |
| `[a, b]` or a `- a` list | a list of texts |
| `[1, 2]`, `[true, false]` | kept exactly as written; under `tags`, a list of texts |
| `"12"`, `'true'` | text: quotes keep it from being a number or a checkbox |
| `null`, `~`, nothing | no value |
| anything deeper (an object, a list of lists) | kept as it is, shown nowhere |

## The keys Agate reads itself

| Key | Meaning |
| --- | --- |
| `created` | When the note was made, as an ISO 8601 date-time: `2026-10-04T09:12:00+02:00`. Agate writes it in every new note. Without it, the file's creation date is used. |
| *modified* | Not a property: it is the file's modification date. Any write changes it. |
| `bannerPosition` | `top`, `middle` or `bottom`: the part of its banner the note shows when the picture is cut ([`banner`](bases.md)). Without it, the top of a picture taller than wide, the middle of any other. |

`title`, `created`, `modified` and `bannerPosition` are reserved: no field can use these ids.

## Tags

A note's tags are its `tags` property, a list, and the `#tags` written in its text (outside code). `#2026` alone is not a tag: a tag needs at least one character that isn't a digit. A base shows and edits tags when it has a field with the id `tags` (see [Fields](fields.md)).

```yaml
tags: [sf, classic]
```

Tags may hold a `/` to nest them, as `#reading/fiction`.

## Links

`[[Title]]` links to the note or file of that title, anywhere in the vault. `[[Title|shown text]]` and `[[Title#Heading]]` link to the same note. Titles are matched without regard to case. When several items have the title, the link goes to the one in the same base, then to a note rather than a file, then to the one changed last.

When Agate renames a note, it rewrites the links to it in every other note, leaving those in code alone. A tool that renames a file without Agate leaves those links pointing to nothing.

## Images and other files

Images shown in a note's text live in its base's `.assets/` folder and are written as standard Markdown, with a path relative to the base:

```markdown
![](.assets/dune.jpg)
![The cover](.assets/Pasted%202026-10-04%2009.12.00.png)
```

Spaces in the path are written `%20`. Agate also shows an image anywhere in the vault by its file name, `![[dune.jpg]]`, and a web image (`![](https://…)`) when the person has allowed images from the web in Settings.

## The text

The rest of the file is Markdown, as GitHub writes it, with these additions Agate understands: `[[links]]`, `#tags`, task lists (`- [ ]`, `- [x]`), tables, math between `$…$` and `$$…$$`, and Mermaid diagrams in a ` ```mermaid ` block.

A note whose text starts with a ` ```agate-locked ` block is locked: its text is encrypted. See [Locked notes and bases](locking.md).

## Encoding

UTF-8. Windows line endings (`\r\n`) are read, and written back as `\n` when Agate saves the note. A byte order mark at the start is ignored.
