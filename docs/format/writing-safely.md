# Changing a vault safely

These rules are for any tool that writes to a vault without the app: a script, a command-line AI such as Claude Code or Codex, another notes app. Follow them and Agate shows the change at once, with nothing lost.

## Before writing

1. **Read before you write.** Read the file again right before changing it, and change only what you mean to. Never write a note or a settings file from memory or from an old copy.
2. **Keep a way back.** Agate keeps earlier versions only of its own writes. Work in a vault under Git, or copy what you change first. See [Sync, conflicts and history](sync.md).
3. **Leave alone what is open.** When the person is editing a note in Agate, your change to it is merged with theirs, or set aside as an "Other Version" copy for them to sort out. Prefer notes that aren't open.

## Writing a file

4. **Write the whole file at once**: to a temporary file in the same folder, then rename it over the old one. Never leave a half-written note or `base.json`.
5. **UTF-8, `\n` line endings.**
6. **Valid JSON only** in `base.json` and `vault.json`. Agate won't change a settings file it can't read, so a typo blocks every change to that base until it is fixed.
7. **Only the keys and values these pages list** in `base.json` and `vault.json`. Agate keeps the others but does nothing with them: an unknown sort `dir` or filter `op` is ignored, an unknown field type is read as `text`.
8. **Valid YAML** in a note's frontmatter, starting on the very first line. A block Agate can't read is kept as text, and no value of the note can be changed until it is fixed.

## Notes

9. **Change a note's values in its frontmatter, by the field's `id`**, with the shape its type expects ([Fields](fields.md)): a list for Multi-select, `true`/`false` for a checkbox, `YYYY-MM-DD` for a date, a number for a rating.
10. **Keep the keys you don't know**, and their order. Other apps (and the person) put their own values there.
11. **Give a new note a `created` value**, `2026-10-04T09:12:00+02:00`, as Agate does.
12. **To rename a note, rename its file** and rewrite the `[[links]]` to it in the other notes. A PDF's or image's values follow it in `base.json` under `files`.
13. **To move a note to another base, move its file**, and copy the images it shows from the old base's `.assets/` to the new one's.
14. **To delete, move to the system's Trash.** Never erase.

## Bases

15. **To make a base**, make a folder at the top of the vault and write its `base.json`. A name at the top that is already taken, by a folder or a file, must not be reused.
16. **To rename a base**, rename its folder, then its name in `vault.json` (`categories`, `baseOrder`, `favorites`).
17. **To rename a field, change its `name`, never its `id`**. Changing an id loses every value (the notes keep the old key).
18. **Keep every view's `id` unique**, and every field's.

## Never

19. Never touch what is locked: `.locked` files, `.lockedbase` folders, `agate-locked` blocks, `lock.json`, `base.sealed`, `.sealed/` ([Locked notes and bases](locking.md)).
20. Never write `id` or `keyCheck` in `vault.json`.
21. Never write in `.agate/deleted/`, or create `.agate/vault.json` because you found only its iCloud placeholder.
22. Never put a note in a subfolder of a base, or at the top of the vault: Agate won't see it.
