# Fields

A field gives a property of a base's notes a name and a type. The views show and edit only the base's fields. Fields live in `base.json`, under `fields`:

```json
{ "id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Done"] }
```

| Key | Meaning |
| --- | --- |
| `id` | The property's key in each note's frontmatter. Unique in the base. |
| `name` | What the app shows. Free to change: notes don't hold it. |
| `type` | One of the types below. An unknown type is read as `text`. |
| `options` | Select and Multi-select only: the choices, in order. |
| `max` | Rating only: the number of stars, 1 to 10. Default 5. |
| `visibility` | `"never"` puts the field a click away in a note's properties; `"always"` or none shows it. |

## The id is the link to the notes

The `id` is what notes store, so **changing a field's id loses every value**: the notes still hold the old key. To rename a field, change its `name` only. When Agate makes a field, it derives the id from the name: lower case, accents removed, anything but letters and digits replaced by `_`, made unique with `_2`, `_3`… ("Date de fin" gives `date_de_fin`).

`title`, `created` and `modified` are reserved: every item has them, and no field can take these ids.

## Types and their values

| `type` | Shown as | Value in the frontmatter | Example |
| --- | --- | --- | --- |
| `text` | Text | text | `author: Frank Herbert` |
| `number` | Number | a number | `pages: 412` |
| `rating` | Rating | a number from 0 to `max` | `rating: 4` |
| `date` | Date | a day, `YYYY-MM-DD`, or an ISO 8601 date-time | `due: 2026-10-04` |
| `select` | Select | one text, usually one of `options` | `status: Reading` |
| `multiSelect` | Multi-select | a list of texts | `genres: [sf, classic]` |
| `checkbox` | Checkbox | `true` or `false` | `done: true` |
| `url` | URL | a web or mail address | `source: https://example.com/dune` |
| `image` | Image | where the image is (below) | `cover: .assets/dune.jpg` |
| `link` | Note link | a link to a note | `sequel: "[[Dune Messiah]]"` |

Details by type:

- **Number**: a plain decimal, with a `.`. A value written as text that reads as a number (`"12"`) still sorts and adds up as one.
- **Rating**: no value shows no star.
- **Date**: Agate writes a day, `2026-10-04`, in the person's time zone. It also reads `2026-10-04T09:12:00+02:00` and `2026-10-04T07:12:00Z`. Write dates unquoted or quoted; both are read.
- **Select**: a value that isn't one of the `options` is kept and shown; a board gives it a column of its own. Values that differ only by case or accents go in the same column.
- **Multi-select**: always a list, even with one value: `genres: [sf]`. Its `options` are the choices offered; other values are kept.
- **Checkbox**: no value counts as unchecked.
- **URL**: `https://`, `http://` and `mailto:` addresses open on a click; a bare `apple.com` opens on `https`. Anything else stays plain text.
- **Image**: a web address, a path in the base (`.assets/dune.jpg`), a file name anywhere in the vault (`"[[dune.jpg]]"`), or `![](…)`. A Cards view can show it as the cover.
- **Note link**: `"[[Title]]"`, quoted, since YAML would read `[[` as a list. The app doesn't offer this type for new fields; it comes from imports.

## Tags as a field

Tags are not a built-in field. A base that shows tags has a Multi-select field whose id is `tags`; its values are the note's `tags` list:

```json
{ "id": "tags", "name": "Tags", "type": "multiSelect", "options": ["sf", "classic"] }
```

## The built-in fields

Views can sort, filter and show these without a field in `base.json`:

| id | Type | Value |
| --- | --- | --- |
| `title` | text | The file name without its extension |
| `created` | date | The note's `created` property, or the file's creation date |
| `modified` | date | The file's modification date |

## Changing a field

| Change | What happens to the notes |
| --- | --- |
| Rename (`name`) | Nothing: they keep their values. |
| Add an option | Nothing. |
| Remove an option | Notes keep the value; it shows as a value outside the options. |
| Change the type | Nothing is rewritten: values are read with the new type. A text that isn't a date shows empty in a Date field. |
| Remove the field | Notes keep the property. The views stop showing, sorting, filtering or grouping by it. |
| Change the `id` | Values are lost from the views (the notes keep the old key). Don't. |
