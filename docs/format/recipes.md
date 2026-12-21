# Recipes

Complete examples of common changes, made with files only. Each follows [Changing a vault safely](writing-safely.md).

## Make a reading list

A base `Reads` with an author, a status, a rating and a cover, shown as a list, a board by status, and a table of the books read.

1. Make the folder `Reads/` at the top of the vault.
2. Write `Reads/base.json`:

```json base.json
{
  "version": 1,
  "icon": "📚",
  "color": "green",
  "fields": [
    { "id": "author", "name": "Author", "type": "text" },
    { "id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Done"] },
    { "id": "rating", "name": "Rating", "type": "rating", "max": 5 },
    { "id": "cover", "name": "Cover", "type": "image" },
    { "id": "tags", "name": "Tags", "type": "multiSelect" }
  ],
  "views": [
    { "id": "list", "name": "All", "type": "list", "sort": [{ "field": "title", "dir": "asc" }] },
    { "id": "cards", "name": "Board", "type": "cards", "groupBy": "status", "cover": "cover", "show": ["author", "rating"] },
    {
      "id": "table", "name": "Read", "type": "table",
      "filter": [{ "field": "status", "op": "is", "value": "Done" }],
      "sort": [{ "field": "rating", "dir": "desc" }],
      "show": ["author", "rating", "tags"],
      "showsTotals": false
    }
  ],
  "templates": [
    { "id": "book", "name": "Book", "text": "---\nstatus: To read\n---\n## Notes\n" }
  ]
}
```

3. Add a note per book, `Reads/Dune.md`:

```markdown note
---
created: 2026-10-04T09:12:00+02:00
author: Frank Herbert
status: Done
rating: 5
cover: https://covers.openlibrary.org/b/isbn/9780441172719-L.jpg
tags: [sf, classic]
---
## Notes

The spice must flow.
```

4. To show it in a category, add it in `.agate/vault.json`:

```json vault.json
{
  "version": 2,
  "categories": [{ "name": "Home", "bases": ["Reads"] }]
}
```

Keep the other keys of `vault.json` as they are: read it, change `categories`, write it back.

## Make a task list with a board

A `Tasks` base shown as a checklist of what's left, and as a board by priority.

```json base.json
{
  "version": 1,
  "icon": "checklist",
  "color": "orange",
  "fields": [
    { "id": "done", "name": "Done", "type": "checkbox" },
    { "id": "priority", "name": "Priority", "type": "select", "options": ["High", "Normal", "Low"] },
    { "id": "due", "name": "Due", "type": "date" }
  ],
  "views": [
    {
      "id": "list", "name": "To do", "type": "list", "checkbox": "done", "hideChecked": true,
      "sort": [{ "field": "due", "dir": "asc" }], "show": ["due"]
    },
    { "id": "cards", "name": "By priority", "type": "cards", "groupBy": "priority", "show": ["due"], "showsContent": false },
    {
      "id": "list2", "name": "Late", "type": "list",
      "filter": [{ "field": "done", "op": "isEmpty" }, { "field": "due", "op": "before", "value": "2026-12-21" }]
    }
  ]
}
```

```markdown note
---
created: 2026-12-01T18:00:00+01:00
done: false
priority: High
due: 2026-12-24
---
Buy the presents.
```

## Add a field to every note

To give each note of `Reads` a `pages` number:

1. Add the field to `Reads/base.json`, keeping everything else: `{ "id": "pages", "name": "Pages", "type": "number" }` at the end of `fields`.
2. Optionally show it in a view: add `"pages"` to that view's `show`.
3. For each note, read it, add or change `pages: 412` in its frontmatter, keep every other line as it is, and write it back.

A note without the value is fine: it shows empty.

## Bring in Markdown notes from elsewhere

1. Copy the `.md` files into the base's folder, flat (no subfolders). Rename any whose name is taken: `Name 2.md`.
2. Give each a `created` value if it has none, from the file's date.
3. Turn `tags` into a list (`tags: [a, b]`), and other values into the shapes the base's fields expect.
4. Copy the images they show into the base's `.assets/`, and point the notes at them: `![](.assets/name.png)`.
5. Change links by path (`[[Folder/Note]]`) into links by title (`[[Note]]`).

On the Mac, Agate's own importer (Import Notes…) does all of this from a folder or an Obsidian vault, and lists what it couldn't bring.

## Move notes between bases

Move the file into the other base's folder (with a free name), then copy the images it shows from the old `.assets/` to the new one. Its values move with it; they show if the new base has fields with the same ids.
