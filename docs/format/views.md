# Views

A view shows a base's notes in one layout, sorted and filtered its own way. A base's views are the tabs above its notes, listed in `base.json` under `views`, in order. A base always has at least one: with none, it shows a List.

```json
{
  "id": "board",
  "name": "Board",
  "type": "cards",
  "groupBy": "status",
  "cover": "cover",
  "show": ["author", "rating"],
  "sort": [{ "field": "rating", "dir": "desc" }],
  "filter": [{ "field": "status", "op": "isNot", "value": "Abandoned" }]
}
```

## Layouts

`type` is one of three layouts. Two of them become another layout with one more key:

| Layout | Written as |
| --- | --- |
| List | `"type": "list"` |
| Checklist | `"type": "list"` with `"checkbox": "<id of a Checkbox field>"` |
| Table | `"type": "table"` |
| Cards | `"type": "cards"` |
| Board | `"type": "cards"` with `"groupBy": "<id of a Select field>"`: a column per option |

Older builds wrote `"kanban"` and `"checklist"` as types; Agate reads them as a board and a checklist. On Cards, a `groupBy` that isn't a Select field is dropped. On a List, a Checklist or a Table, `groupBy` splits the notes into sections by any field's value.

## Keys

| Key | Layouts | Meaning |
| --- | --- | --- |
| `id` | all | Unique in the base. Agate makes `list`, `list2`, `cards`… |
| `name` | all | The tab's name. |
| `type` | all | `list`, `table` or `cards`. |
| `icon` | all | An emoji or an SF Symbol's name; none shows the layout's symbol. |
| `sort` | all | Sort rules, applied in order. See below. |
| `filter` | all | Filter rules: a note shows when it matches every one. See below. |
| `show` | all | The fields shown, by id, in order: the columns of a table, the lines of a card. Absent: the layout's choice. `[]`: none. On Cards, `@content` is the start of the note's text. |
| `groupBy` | all | A field's id: a board's columns, or sections. |
| `checkbox` | List | The Checkbox field that makes it a checklist. |
| `hideChecked` | Checklist | `true` hides checked notes instead of listing them last. |
| `cover` | all | The Image field shown at the top of each card, or beside the title in a List and a Table, where its absence means the first Image field (in a Table, unless it is in `show`). |
| `coverFormat` | Cards | `landscape`, `square`, `portrait`, or `original` (each picture's own shape). |
| `coverRatio` | Cards | A cover's height for each point of width, 0.3 to 1, when there is no `coverFormat`. |
| `cardsPerRow` | Cards | Columns of cards, 1 to 10. Default 4. |
| `cardWidth` | Board | A card's width in points, 160 to 600. |
| `showsContent` | Cards | `false` hides the start of the note's text. Otherwise it shows where `@content` is in `show`, or first. Hidden by default on a board made by older builds. |
| `fieldStyle` | List, Cards | `detailed` (each name over its value), `inline` (a value per line after its symbol) or `compact` (values one after another). Default: `compact` on a List, `detailed` on Cards. |
| `rowSize` | List | `large` (a picture, then the values over several lines; default) or `compact` (the values on one line that scrolls). |
| `showsImage` | List, Table | `false` for lines without a picture. |
| `widths` | Table | Column widths in points, by field id. |
| `showsTotals` | Table | `true` adds a last row with the sum of Number fields. |
| `open` | all | `"side"` opens a note beside the view (default), `"full"` over it. |
| `coverSize` | Cards | From older builds: `small`, `medium` or `large`. Read when `coverRatio` is absent; not written. |

Values out of range are brought back into it. An unknown `type` is read as `list`, and unknown values of `coverFormat`, `fieldStyle`, `rowSize` and `open` take the default. A sort or filter rule with an unknown `dir` or `op` is left out of the view and kept in the file.

## Sort

```json
"sort": [{ "field": "status", "dir": "asc" }, { "field": "rating", "dir": "desc" }]
```

`field` is a field id or `title`, `created` or `modified`; `dir` is `asc` or `desc`. Each rule breaks the ties of the one before; notes still tied show the newest first. Empty values always come last. Numbers and ratings sort as numbers, dates as dates, checkboxes unchecked first, the rest as text the way Finder sorts names (`Note 2` before `Note 10`). Without rules, a view sorts by `modified`, newest first.

## Filters

```json
"filter": [
  { "field": "status", "op": "is", "value": "Reading" },
  { "field": "finished", "op": "after", "value": "2026-01-01" },
  { "field": "cover", "op": "isNotEmpty" }
]
```

A note shows when it matches **every** rule.

| `op` | Matches when the note's value… |
| --- | --- |
| `is` | equals `value`. Text ignores case and accents; a list matches when one of its values does; numbers compare as numbers (`4` is `4.0`); dates by day. |
| `isNot` | doesn't match `is`. |
| `contains` | holds `value`, ignoring case and accents; a list when one of its values does. |
| `before`, `after` | comes before or after `value` in the field's order: dates by date, numbers by number. A note with no value never matches. |
| `isEmpty` | has no value. An unchecked checkbox counts as empty. |
| `isNotEmpty` | has a value. A checkbox, when it is checked. |

For a Checkbox field, `is` takes `"true"` (also `"yes"`, `"1"`, `"x"`) or `"false"`. `value` is left out for `isEmpty` and `isNotEmpty`.

A note made from a view gets the values its `is` filters ask for, so it shows in the view it was made in.
