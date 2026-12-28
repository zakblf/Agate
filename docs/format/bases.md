# Bases

A base is a folder at the top of the vault with a `base.json` in it. The folder's name is the base's name. Its items are the files directly inside it:

| File | Item |
| --- | --- |
| `.md`, `.markdown` | a note ([Notes](notes.md)) |
| `.pdf` | a PDF |
| `.png`, `.jpg`, `.jpeg`, `.heic`, `.gif`, `.webp`, `.tiff` | an image |
| `.locked` | a locked note, PDF or image ([Locked notes and bases](locking.md)) |

Other files and every subfolder are ignored, except `.assets/`, where the images the notes show are kept.

## `base.json`

```json base.json
{
  "version": 1,
  "icon": "book",
  "fields": [
    { "id": "author", "name": "Author", "type": "text" },
    { "id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Done"] },
    { "id": "rating", "name": "Rating", "type": "rating", "max": 5 },
    { "id": "finished", "name": "Finished", "type": "date" },
    { "id": "cover", "name": "Cover", "type": "image", "visibility": "never" },
    { "id": "tags", "name": "Tags", "type": "multiSelect", "options": ["sf", "classic", "essay"] }
  ],
  "views": [
    { "id": "list", "name": "All", "type": "list", "sort": [{ "field": "modified", "dir": "desc" }] },
    { "id": "board", "name": "Board", "type": "cards", "groupBy": "status", "cover": "cover", "show": ["author", "rating"] },
    {
      "id": "done", "name": "Read", "type": "table",
      "filter": [{ "field": "status", "op": "is", "value": "Done" }],
      "sort": [{ "field": "finished", "dir": "desc" }],
      "show": ["author", "rating", "finished"]
    }
  ],
  "templates": [
    {
      "id": "book", "name": "Book",
      "text": "---\nstatus: To read\n---\n## Summary\n\n## Quotes\n"
    }
  ],
  "files": {
    "Lease.pdf": { "tags": ["housing"], "properties": { "status": "Done" } }
  },
  "encrypted": false
}
```

Every key may be left out: a missing one takes its default. An empty `base.json` is a base with one List view and no fields.

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `version` | number | `1` | The version of this file's format. |
| `icon` | text | a database symbol | An emoji (`"📚"`), or the name of one of Apple's SF Symbols (`"book"`). |
| `fields` | list | none | The base's fields, in the order notes show them ([Fields](fields.md)). |
| `views` | list | one List | The base's views, in the order of their tabs ([Views](views.md)). |
| `templates` | list | none | What new notes can start from; the first one is the default. See below. |
| `template` | text | none | Older form of one template: its text. Agate reads it when `templates` is absent, and writes it next to `templates` for older builds. |
| `files` | object | none | The values of PDFs and images, by file name. See below. |
| `encrypted` | boolean | `false` | Kept for older builds. Leave it `false`: a base is locked by becoming a `.lockedbase` folder. |
| `modifiedVisibility`, `createdVisibility` | `"always"` or `"never"` | `"always"` | Whether a note shows when it was changed or made among its properties, or a click away. |
| `propertyOrder` | list of ids | dates, then fields | The order a note shows its properties in, field ids with `created` and `modified`. |
| `banner` | field id | the first `image` field | The Image field whose picture a note shows across its top. An empty text shows it among the properties instead. |
| `bannerFills` | boolean | `false` | Whether that picture always fills the width, zoomed when it is taller than wide, rather than shown whole. |
| `notePanelWidth` | number | none | On the Mac, the width of a note opened beside the views, in points. |
| `viewTabs` | `"names"`, `"scroll"`, `"icons"` or `"menu"` | `"names"` | How the base shows its views: named tabs while they fit then a menu (`"names"`), named tabs that always scroll (`"scroll"`), the open one's name alone (`"icons"`), or a menu (`"menu"`). |
| `color` | `"ink"`, `"orange"`, `"red"`, `"pink"`, `"purple"`, `"blue"`, `"green"`, `"yellow"` or `"gray"` | the accent color | The color of the base's folder on Home, when Home's options ask for the bases' own colors. |

Agate writes `base.json` with its keys sorted and indented. Formatting is free when you write it: any valid JSON is read.

**Keys Agate doesn't know are kept** and written back where they were, at the top of the file and in each field, view and template, so a setting written by a later version or another tool survives Agate's own changes. Still, prefer the notes' properties for your own data: Agate shows them.

**A `base.json` that isn't valid JSON** is left alone: the base shows with default settings, and Agate refuses to change them until the file is fixed, so nothing is written over it.

## Templates

A template is a note's text: an optional frontmatter block with default values, then the body. New notes made from it get its values and its text, after their own `created`.

| Key | Meaning |
| --- | --- |
| `id` | Unique in the base. Any text. |
| `name` | The name it is picked by. |
| `text` | The note text, with `\n` for line breaks in JSON. |
| `title` | Optional. What new notes are named, such as `"{{date}} Journal"`. Without it, they are named "Untitled". |

In `text` and `title`, these are replaced when a note is made:

| Token | Becomes |
| --- | --- |
| `{{title}}` | The new note's title (in `text` only) |
| `{{date}}` | The day, `2026-10-04` |
| `{{time}}` | The time, `09:12` (`09.12` in a title, since a file name can't hold `:`) |

## Values of PDFs and images

A PDF or an image can't hold a frontmatter block, so its values are kept in the `files` object of its base's `base.json`, under its file name. `tags` holds its tags; `properties` holds the other values by field id, as plain JSON: text, number, boolean, list of texts or `null`.

```json
"files": {
  "Lease.pdf": { "tags": ["housing"], "properties": { "status": "Done", "rating": 4 } },
  "Scan.png": { "tags": ["receipt"] }
}
```

When Agate renames or moves the file, its entry follows. A tool that renames the file itself must rename the entry too, or the values are lost.

## `.assets/`

The images a base's notes show, written in the notes as `![](.assets/name.png)`. Agate names a pasted image `Pasted 2026-10-04 09.12.00.png` and shrinks a large photo first. When a note moves to another base, Agate takes its images along to the new base's `.assets/`.
