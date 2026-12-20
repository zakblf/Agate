#!/usr/bin/env python3
"""Creates a demo vault that looks like the Agate V2 mockup.

Used to take screenshots of the app, and handy to try the app locally:
    python3 scripts/make_demo_vault.py ~/Desktop/Personal

With --old-layout, the bases sit in group folders, as Agate kept them
before categories, to try bringing them to the top of the vault.
"""
import json
import os
import sys
import time

MALLEABILITY = """While following the table above to construct satisfactions is sufficient for meeting the completeness and soundness properties, it does not guarantee non-malleability.

Malleability is the ability for a third party (not a participant in the script) to modify an existing satisfaction into another valid satisfaction. Since **Segwit**, malleating a transaction no longer breaks the validity of unconfirmed descendant transactions. However, unintentional malleability may still have a number of much weaker undesirable effects.

## Assumptions

Because of these reasons, *Miniscript* is actually designed to permit non-malleable signing. As this guarantee is restricted in non-obvious ways, let's first state the assumptions:

- The attacker does not have access to any of the private keys of public keys that participate in the Script.
- The attacker only has access to hash preimages that honest users have access to as well.
- The attacker gets to see exactly one satisfying witness of any transaction.
- We restrict this analysis to scripts where no public key is repeated.

See also [[Bitcoin's Next Major Upgrade]] and `OP_CHECKSIG`.

- [x] Read the BIP
- [ ] Write a summary
"""

UPGRADE = """Malleable satisfactions or dissatisfactions appear whenever a third party can change the witness without invalidating it.

## What changes

The next soft fork would make covenants possible, which opens the door to vaults and better layer two protocols.
"""

SOLANA = """Solana transactions are made of instructions, each targeting a program.

> Fees are paid by the first signer.
"""

MIN_PDF = b"""%PDF-1.4
1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >> endobj
trailer << /Root 1 0 R >>
%%EOF
"""

OLD_LAYOUT = False

STRUCTURE = {
    "Knowledges": {
        "Articles": ("blue", 12),
        "Learn": ("green", 5),
        "People": ("teal", 4),
        "Docker": ("purple", 5),
        "Health": ("green", 7),
        "Reminders": ("yellow", 2),
    },
    "Finance": {
        "Cryptocurrency": ("yellow", 0),
        "Investment": ("yellow", 6),
    },
    "Entertainments": {
        "Reads": ("green", 9),
        "Shows": ("red", 6),
        "Games": ("purple", 4),
        "Watchlist": ("orange", 8),
    },
    "Projects": {
        "Apps": ("pink", 3),
        "Portfolio": ("purple", 2),
        "Bot Trading": ("blue", 1),
    },
}


def write_note(path, tags, body, created, modified):
    front = ["---", f"created: {time.strftime('%Y-%m-%dT%H:%M:%S+00:00', time.gmtime(created))}"]
    if tags:
        front.append("tags: [" + ", ".join(tags) + "]")
    front.append("---")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(front) + "\n" + body)
    os.utime(path, (modified, modified))


def base_json(color, fields=None):
    return {
        "version": 1,
        "color": color,
        "fields": fields or [],
        "views": [
            {"id": "list", "name": "Files", "type": "list", "sort": [{"field": "modified", "dir": "desc"}]},
            {"id": "table", "name": "Tables", "type": "table"},
            {"id": "cards", "name": "Cards", "type": "cards"},
        ],
        "files": {},
        "encrypted": False,
    }


BOOKS = [
    # title, author, status, rating, tags, ISBN of a cover on Open Library (None: no cover)
    ("Dune", "Frank Herbert", "Done", 5, ["SF"], "9780441172719"),
    ("Foundation", "Isaac Asimov", "Done", 4, ["SF", "Classic"], "9780553293357"),
    ("The Three-Body Problem", "Liu Cixin", "Reading", 4, ["SF"], None),
    ("Project Hail Mary", "Andy Weir", "Reading", 5, ["SF"], "9780593135204"),
    ("Les Misérables", "Victor Hugo", "To read", None, ["Classic"], None),
    ("The Stranger", "Albert Camus", "Done", 4, ["Classic"], None),
    ("Sapiens", "Yuval Noah Harari", "To read", None, ["Essay"], None),
    ("1984", "George Orwell", "Done", 5, ["Classic", "SF"], "9780451524935"),
    ("The Little Prince", "Antoine de Saint-Exupéry", "To read", None, ["Classic"], "9780156012195"),
]

REMINDERS = [
    ("Renew the passport", False, "2026-10-12"),
    ("Pay the electricity bill", True, "2026-10-02"),
    ("Call the dentist", False, "2026-10-08"),
    ("Book the train to Lyon", False, None),
    ("Buy coffee", True, None),
    ("Back up the Mac", False, "2026-10-20"),
]


def write_props(path, props, body, modified):
    lines = ["---"]
    for key, value in props:
        if isinstance(value, bool):
            lines.append(f"{key}: {'true' if value else 'false'}")
        elif isinstance(value, list):
            lines.append(f"{key}: [" + ", ".join(value) + "]")
        elif isinstance(value, (int, float)):
            lines.append(f"{key}: {value}")
        else:
            lines.append(f'{key}: "{value}"')
    lines.append("---")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n" + body)
    os.utime(path, (modified, modified))


def base_folder(root, base):
    """Where a base goes: at the top of the vault, or in its group folder."""
    if OLD_LAYOUT:
        group = next(group for group, bases in STRUCTURE.items() if base in bases)
        return os.path.join(root, group, base)
    return os.path.join(root, base)


def make_reads(root, now):
    folder = base_folder(root, "Reads")
    for name in os.listdir(folder):
        if name.endswith(".md"):
            os.remove(os.path.join(folder, name))
    # Covers are web links now; drop the generated images of older runs.
    assets = os.path.join(folder, ".assets")
    if os.path.isdir(assets):
        for name in os.listdir(assets):
            if name.endswith(".png"):
                os.remove(os.path.join(assets, name))
        if not os.listdir(assets):
            os.rmdir(assets)
    config = {
        "version": 1,
        "icon": "📚",
        "color": "green",
        "fields": [
            {"id": "author", "name": "Author", "type": "text"},
            {"id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Done"]},
            {"id": "rating", "name": "Rating", "type": "rating", "max": 5},
            {"id": "cover", "name": "Cover", "type": "image"},
        ],
        "views": [
            {"id": "list", "name": "Files", "type": "list"},
            {"id": "table", "name": "Table", "type": "table", "show": ["author", "status", "rating"]},
            {"id": "cards", "name": "Cards", "type": "cards", "cover": "cover", "show": ["author", "rating"]},
            {"id": "kanban", "name": "By Status", "type": "cards", "groupBy": "status", "show": ["author", "rating"],
             "showsContent": False},
        ],
        "files": {},
        "encrypted": False,
    }
    with open(os.path.join(folder, "base.json"), "w") as f:
        json.dump(config, f, indent=2, ensure_ascii=False)
    for i, (title, author, status, rating, tags, isbn) in enumerate(BOOKS):
        props = [("created", time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime(now - (40 + i) * 86400))),
                 ("author", author), ("status", status)]
        if rating:
            props.append(("rating", rating))
        if isbn:
            props.append(("cover", f"https://covers.openlibrary.org/b/isbn/{isbn}-L.jpg?default=false"))
        props.append(("tags", tags))
        write_props(os.path.join(folder, f"{title}.md"), props, f"Reading notes on {title}.\n", now - (i + 1) * 3600 * 7)


def make_reminders(root, now):
    folder = base_folder(root, "Reminders")
    for name in os.listdir(folder):
        if name.endswith(".md"):
            os.remove(os.path.join(folder, name))
    config = {
        "version": 1,
        "icon": "⏰",
        "color": "yellow",
        "fields": [
            {"id": "done", "name": "Done", "type": "checkbox"},
            {"id": "due", "name": "Due", "type": "date"},
        ],
        "views": [
            {"id": "checklist", "name": "To do", "type": "list", "checkbox": "done", "show": ["due"], "showsContent": False,
             "sort": [{"field": "due", "dir": "asc"}]},
            {"id": "list", "name": "Files", "type": "list"},
        ],
        "files": {},
        "encrypted": False,
    }
    with open(os.path.join(folder, "base.json"), "w") as f:
        json.dump(config, f, indent=2, ensure_ascii=False)
    for i, (title, done, due) in enumerate(REMINDERS):
        props = [("done", done)]
        if due:
            props.append(("due", due))
        write_props(os.path.join(folder, f"{title}.md"), props, "", now - (i + 1) * 3600)


def main(root):
    if os.path.exists(root) and os.listdir(root):
        sys.exit(f"{root} is not empty")
    now = time.time()
    day = 86400
    os.makedirs(os.path.join(root, ".agate"), exist_ok=True)

    for group, bases in STRUCTURE.items():
        for base, (color, count) in bases.items():
            folder = base_folder(root, base)
            os.makedirs(folder, exist_ok=True)
            with open(os.path.join(folder, "base.json"), "w") as f:
                json.dump(base_json(color), f, indent=2)
            for i in range(count):
                write_note(os.path.join(folder, f"{base} note {i + 1}.md"), [],
                           "A short note used to fill the demo vault.\n", now - (i + 3) * day, now - (i + 3) * day)

    crypto = base_folder(root, "Cryptocurrency")
    # Tags are a field the user adds, like any other.
    config = base_json("yellow", [
        {"id": "tags", "name": "Tags", "type": "multiSelect"},
        {"id": "status", "name": "Status", "type": "select", "options": ["To read", "Reading", "Done"]},
        {"id": "rating", "name": "Rating", "type": "rating", "max": 5},
    ])
    config["views"][0]["show"] = ["tags", "modified"]
    config["views"][1]["show"] = ["status", "rating"]
    config["files"] = {"Bitcoin Whitepaper.pdf": {"tags": ["Bitcoin"]}, "Ethereum Whitepaper.pdf": {"tags": ["Ethereum"]}}
    with open(os.path.join(crypto, "base.json"), "w") as f:
        json.dump(config, f, indent=2)
    write_note(os.path.join(crypto, "Bitcoin's Next Major Upgrade.md"), ["Bitcoin"], UPGRADE, now - 2 * day, now - 600)
    for name, offset in [("Bitcoin Whitepaper.pdf", 2 * day), ("Ethereum Whitepaper.pdf", 3 * day)]:
        path = os.path.join(crypto, name)
        with open(path, "wb") as f:
            f.write(MIN_PDF)
        os.utime(path, (now - offset, now - offset))
    write_note(os.path.join(crypto, "Malleability is the ability for a third party.md"), ["Bitcoin", "Ethereum"],
               MALLEABILITY, now - 30 * day, now - 4 * day)
    write_note(os.path.join(crypto, "Solana Transactions.md"), ["Solana"], SOLANA, now - 40 * day, now - 9 * day)

    make_reads(root, now)
    make_reminders(root, now)

    favorites = ["Articles", "Cryptocurrency", "Learn", "Investment"]
    config = {
        "version": 2,
        "tagColors": {"Bitcoin": "orange", "Ethereum": "gray", "Solana": "purple",
                      "SF": "blue", "Classic": "teal", "Essay": "pink",
                      "To read": "gray", "Reading": "orange", "Done": "green"},
        "favorites": favorites,
        # By name, as the sidebar showed the group folders.
        "categories": [{"name": group, "bases": sorted(STRUCTURE[group], key=str.lower)}
                       for group in sorted(STRUCTURE, key=str.lower)],
        "baseOrder": [],
    }
    if OLD_LAYOUT:
        config = {
            "version": 1,
            "tagColors": config["tagColors"],
            "favorites": [os.path.relpath(base_folder(root, base), root) for base in favorites],
        }
    with open(os.path.join(root, ".agate", "vault.json"), "w") as f:
        json.dump(config, f, indent=2, ensure_ascii=False)


if __name__ == "__main__":
    args = [arg for arg in sys.argv[1:] if arg != "--old-layout"]
    OLD_LAYOUT = "--old-layout" in sys.argv[1:]
    main(args[0] if args else "Personal")
