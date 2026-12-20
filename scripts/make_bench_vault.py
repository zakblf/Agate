#!/usr/bin/env python3
"""Creates a large vault to time Agate on: 2,000 notes in 10 bases by default.

    python3 scripts/make_bench_vault.py ~/Desktop/Bench [notes]

Each base has a Status choice, a Due date, a Score number and a Done box,
and a Table, a board (Cards by Status), a List and a List with a checkbox, so every layout can be timed.
"""
import json
import os
import sys

BASES = 10
STATUSES = ["Idea", "Doing", "Done"]


def base_config():
    return {
        "version": 1,
        "fields": [
            {"id": "status", "name": "Status", "type": "select", "options": STATUSES},
            {"id": "due", "name": "Due", "type": "date"},
            {"id": "score", "name": "Score", "type": "number"},
            {"id": "done", "name": "Done", "type": "checkbox"},
        ],
        "views": [
            {"id": "table", "name": "Table", "type": "table"},
            {"id": "board", "name": "By Status", "type": "cards", "groupBy": "status"},
            {"id": "list", "name": "List", "type": "list"},
            {"id": "checklist", "name": "To Do", "type": "list", "checkbox": "done"},
        ],
        "files": {},
        "encrypted": False,
    }


def long_note():
    """About 100 KB of Markdown with headings, lists, tables and code, to
    time typing in: BenchmarkMode types after "Typing goes here."."""
    parts = ["---\nstatus: Doing\n---\n# Long note\n\n"]
    for section in range(110):
        parts.append(f"## Section {section + 1}\n\n")
        if section == 55:
            parts.append("Typing goes here.\n\n")
        for paragraph in range(3):
            parts.append(
                f"Paragraph {paragraph + 1} of section {section + 1}, with **bold**, *italic*, `code`, "
                "a [[Note 1]] link and a #tag, long enough to wrap over a few lines of the page "
                "as notes people write do, and then some more words to fill the line.\n\n"
            )
        parts.append("- a point\n- another point\n  - under it\n- [ ] a task\n- [x] a done task\n\n")
        if section % 4 == 0:
            parts.append("| Name | Status | Score | Notes |\n|---|---|---|---|\n")
            for row in range(8):
                parts.append(f"| Row {row + 1} | Doing | {row * 7} | some **text** here |\n")
            parts.append("\n")
        if section % 8 == 0:
            parts.append("```swift\n")
            for line in range(15):
                parts.append(f"let value{line} = compute({line}) // a line of code\n")
            parts.append("```\n\n")
    return "".join(parts)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    root = sys.argv[1]
    total = int(sys.argv[2]) if len(sys.argv) > 2 else 2000
    per_base = max(1, total // BASES)
    os.makedirs(os.path.join(root, ".agate"), exist_ok=True)
    for b in range(BASES):
        base = os.path.join(root, f"Base {b + 1}")
        os.makedirs(base, exist_ok=True)
        with open(os.path.join(base, "base.json"), "w") as f:
            json.dump(base_config(), f, indent=2)
        for n in range(per_base):
            i = b * per_base + n
            with open(os.path.join(base, f"Note {i + 1}.md"), "w") as f:
                f.write(
                    "---\n"
                    f"created: 2026-{1 + i % 9:02d}-{1 + i % 28:02d}T10:00:00+00:00\n"
                    f"status: {STATUSES[i % 3]}\n"
                    f"due: 2026-{10 + i % 3}-{1 + i % 28:02d}\n"
                    f"score: {i % 97}\n"
                    f"done: {'true' if i % 2 == 0 else 'false'}\n"
                    "---\n"
                    f"# Note {i + 1}\n\n"
                    f"Some text for note {i + 1}, long enough to make an excerpt.\n\n"
                    "- [ ] a task\n"
                )
    with open(os.path.join(root, "Base 1", "Long note.md"), "w") as f:
        f.write(long_note())
    print(f"{per_base * BASES} notes and a long note in {BASES} bases at {root}")


if __name__ == "__main__":
    main()
