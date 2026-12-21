# Sync, conflicts and history

Agate has no server. A vault syncs between devices when its folder is in iCloud Drive, as any other files there. Agate reads and writes through the system's file coordination, writes every file whole and at once (a temporary file, then a rename), and watches the folder, so a change made by another app or device shows within a moment.

## iCloud Drive

A file iCloud hasn't downloaded yet shows on disk as a hidden placeholder: `Dune.md` is `.Dune.md.icloud` until it arrives. Agate lists it under its real name and asks iCloud for it, settings and notes first. A tool should not take a placeholder for a missing file, and must never write a new `base.json` or `vault.json` because it found only a placeholder: that would replace the real one when it arrives.

## Conflicts

When two devices change the same file before syncing, nothing is thrown away:

| File | What happens |
| --- | --- |
| A note | The current version stays. The other is saved next to it as `Dune (conflict iPhone 2026-10-04).md`. Agate shows both and lets the person merge them. |
| A note edited in Agate while another tool changed it on disk | Agate joins the two when they changed different lines. Otherwise it saves its own, and keeps the version it found on disk next to it as `Dune (Other Version).md` (named in the person's language). |
| `base.json`, `vault.json` | The two versions are joined: what both have stays, what only the other has is added. Something deleted on one device can come back. |

## Deleting

When a person deletes a note, a file or a base in Agate, it first moves to `.agate/deleted/<random>/`, so Undo can put it back. When the vault closes, it goes to the system's Trash. A tool should never look inside `.agate/deleted/`, and should delete by moving to the Trash rather than erasing.

## Earlier versions

Before Agate writes a note, it keeps the version on disk, at most one every 5 minutes, for 7 days. These versions are on the device only, in the app's own folder, not in the vault, and they don't sync. **A change made by another tool keeps no version**: Agate saves one only before its own writes. A tool that changes notes should keep its own copy first, or work in a vault under version control (Git), or rely on iCloud Drive's or Time Machine's versions.

## The search index

Agate keeps an index of the vault for search and for its views, on the device, in its own folder. It is built from the files and rebuilt when they change: nothing in it needs to be written by a tool, and deleting it loses nothing.
