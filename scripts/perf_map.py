#!/usr/bin/env python3
"""Writes docs/perf/MAP.md: Agate's code cut into zones small enough for an
AI to read one at a time, with each file's size, the types it declares and
the signs of work SwiftUI may redo (observed state, onChange chains,
AnyView, GeometryReader, timers).

    python3 scripts/perf_map.py > docs/perf/MAP.md

A file belongs to the first zone whose prefix matches it. Run it again
after moving files: the map is generated, never edited by hand, except for
the roles below.
"""
import os
import re
import subprocess

# (zone, path prefixes, what it does)
ZONES = [
    ("vaultkit-index", ["Packages/VaultKit/Sources/VaultKit/SearchIndex", "Packages/VaultKit/Sources/VaultKit/ViewEngine",
                        "Packages/VaultKit/Sources/VaultKit/ViewOptions", "Packages/VaultKit/Sources/VaultKit/ShownFields"],
     "SQLite index (GRDB), search, filtering and sorting of a view's items."),
    ("vaultkit-store", ["Packages/VaultKit/Sources/VaultKit/VaultStore", "Packages/VaultKit/Sources/VaultKit/VaultSession",
                        "Packages/VaultKit/Sources/VaultKit/FileIO", "Packages/VaultKit/Sources/VaultKit/Note",
                        "Packages/VaultKit/Sources/VaultKit/BaseConfig", "Packages/VaultKit/Sources/VaultKit/BaseContent",
                        "Packages/VaultKit/Sources/VaultKit/PropertyValue", "Packages/VaultKit/Sources/VaultKit/Settings",
                        "Packages/VaultKit/Sources/VaultKit/VaultModels", "Packages/VaultKit/Sources/VaultKit/Templates",
                        "Packages/VaultKit/Sources/VaultKit/Trash", "Packages/VaultKit/Sources/VaultKit/Categories",
                        "Packages/VaultKit/Sources/VaultKit/PropertyLink", "Packages/VaultKit/Sources/VaultKit/MarkdownTableText"],
     "Reading and writing notes, base.json and settings; the session that holds a vault's content in memory."),
    ("vaultkit-sync", ["Packages/VaultKit/Sources/VaultKit/VaultWatcher", "Packages/VaultKit/Sources/VaultKit/SyncMonitor",
                       "Packages/VaultKit/Sources/VaultKit/FolderPresenter"],
     "Watching the folder and iCloud: what wakes the app when files change."),
    ("vaultkit-crypto", ["Packages/VaultKit/Sources/VaultKit/Lock", "Packages/VaultKit/Sources/VaultKit/Crypto",
                         "Packages/VaultKit/Sources/VaultKit/Encryption", "Packages/VaultKit/Sources/VaultKit/Recovery"],
     "Encryption of notes, files and bases."),
    ("vaultkit-other", ["Packages/VaultKit/Sources"],
     "Import, export, web save, history, images: work done on demand, rarely on a hot path."),
    ("mac-state", ["App/Agate/AppModel", "App/Agate/WindowModel", "App/Agate/Tabs", "App/Agate/WindowTabs",
                   "App/Agate/Vaults", "App/Agate/Undo", "App/Agate/KeyboardFocus"],
     "The Mac's observed state: what every view reads. A change here can redraw many views."),
    ("mac-editor", ["App/Agate/Editor", "App/Shared/Markdown", "App/Shared/CodeHighlighter", "App/Shared/MathText",
                    "App/Shared/MermaidDiagrams", "App/Shared/TableEditor", "App/Shared/TableLayout", "App/Shared/SlashItem"],
     "The Markdown editor (TextKit) and its styling, shared in part with the iPhone: the typing path."),
    ("mac-table", ["App/Agate/Views/TableView", "App/Agate/Views/CellDrawing", "App/Shared/FieldValues",
                   "App/Agate/Views/FieldEditors", "App/Shared/ColumnTotal"],
     "The Table view and its cells."),
    ("mac-cards", ["App/Agate/Views/CardsView", "App/Agate/Views/CardFields", "App/Agate/Views/CardMotion",
                   "App/Agate/Views/Covers", "App/Agate/Views/KanbanView", "App/AgateMobile/Views/MasonryLayout", "App/Shared/FlowLayout"],
     "Cards and Kanban views."),
    ("mac-lists", ["App/Agate/Views/NotesView", "App/Agate/Views/ChecklistView", "App/Agate/Views/BaseView"],
     "List and Checklist views, and the page that holds every view."),
    ("mac-chrome", ["App/Agate/Views/RootView", "App/Agate/Views/SidebarView", "App/Agate/Views/WindowToolbar",
                    "App/Agate/Views/TabsControl", "App/Agate/Views/ViewsControl", "App/Agate/Views/ViewsItems", "App/Agate/Views/SegmentBar",
                    "App/Agate/Views/ScrollingHeader", "App/Agate/Views/KeptHost", "App/Agate/Views/NotePageTransition"],
     "The window around the page: sidebar, toolbar, tabs, views, transitions."),
    ("mac-note", ["App/Agate/Views/ItemDetailView", "App/Agate/Views/PropertiesView", "App/Agate/Views/ImageField"],
     "A note's page: header and properties around the editor."),
    ("mac-home", ["App/Agate/Views/Home", "App/Shared/HomePrefs"], "Home."),
    ("mac-other", ["App/Agate/"], "Settings, import, command palette, menus and panels: opened on demand."),
    ("iphone-state", ["App/AgateMobile/MobileModel", "App/AgateMobile/SavedVault", "App/AgateMobile/Undo"],
     "The iPhone's observed state."),
    ("iphone-editor", ["App/AgateMobile/Editor"], "The iPhone's Markdown editor (UIKit)."),
    ("iphone-views", ["App/AgateMobile/Views"], "The iPhone's screens and layouts."),
    ("iphone-other", ["App/AgateMobile"], "The iPhone's app, settings and security."),
    ("share", ["App/AgateShare"], "The Share extension."),
    ("shared-other", ["App/Shared"], "Colors, icons, layouts and helpers both apps use."),
]

SIGNS = {
    "observed": re.compile(r"^    (?:@Published\s+)?(?:private\(set\)\s+|public private\(set\)\s+)?var\s+\w+\s*(?::|=)", re.M),
    "onChange": re.compile(r"\.onChange\(|\.onReceive\(|\.task\b"),
    "AnyView": re.compile(r"\bAnyView\b"),
    "Geometry": re.compile(r"GeometryReader|onGeometryChange"),
    "timer": re.compile(r"Timer\.|scheduledTimer|TimelineView|asyncAfter"),
}
TYPES = re.compile(r"^\s*(?:@\w+\s+)*(?:public\s+|private\s+|fileprivate\s+|final\s+)*(struct|class|enum|actor|extension)\s+([A-Za-z_][\w.]*)", re.M)
OBSERVABLE = re.compile(r"@Observable|ObservableObject")


def zone_of(path):
    for name, prefixes, _ in ZONES:
        if any(path.startswith(p) for p in prefixes):
            return name
    return None


def main():
    files = subprocess.run(["git", "ls-files", "*.swift"], capture_output=True, text=True, check=True).stdout.split()
    files = [f for f in files if "/Tests/" not in f]
    by_zone = {name: [] for name, _, _ in ZONES}
    for path in files:
        zone = zone_of(path)
        if zone:
            by_zone[zone].append(path)
    total = sum(len(open(f).read().splitlines()) for f in files)
    print("# Code map\n")
    print("Generated by `scripts/perf_map.py`. Each zone is small enough to be read on its own; "
          "one AI session or sub-agent reviews one zone with `docs/perf/CHECKLIST.md`.\n")
    print(f"{len(files)} Swift files, {total:,} lines (tests left out).\n")
    print("Columns: lines; observed = stored or computed `var` members in files with an `@Observable` or "
          "`ObservableObject` type (approximate: properties views may read); reactions = `.onChange`, `.onReceive`, `.task`.\n")
    print("| Zone | Files | Lines | Observed | Reactions | AnyView | Geometry | Timers | Role |")
    print("|---|---|---|---|---|---|---|---|---|")
    details = []
    for name, _, role in ZONES:
        paths = sorted(by_zone[name])
        if not paths:
            continue
        sums = {k: 0 for k in SIGNS}
        lines = 0
        rows = []
        for path in paths:
            text = open(path).read()
            n = len(text.splitlines())
            lines += n
            counts = {k: len(r.findall(text)) for k, r in SIGNS.items()}
            if not OBSERVABLE.search(text):
                counts["observed"] = 0
            for k in sums:
                sums[k] += counts[k]
            types = sorted({m.group(2) for m in TYPES.finditer(text) if m.group(1) != "extension"})
            rows.append((path, n, counts, types))
        print(f"| [{name}](#{name}) | {len(paths)} | {lines:,} | {sums['observed']} | {sums['onChange']} | "
              f"{sums['AnyView']} | {sums['Geometry']} | {sums['timer']} | {role} |")
        details.append((name, role, rows))
    for name, role, rows in details:
        print(f"\n## {name}\n\n{role}\n")
        print("| File | Lines | Observed | Reactions | AnyView | Timers | Types declared |")
        print("|---|---|---|---|---|---|---|")
        for path, n, c, types in sorted(rows, key=lambda r: -r[1]):
            shown = ", ".join(types[:6]) + (" …" if len(types) > 6 else "")
            print(f"| `{path}` | {n} | {c['observed'] or ''} | {c['onChange'] or ''} | {c['AnyView'] or ''} | "
                  f"{c['timer'] or ''} | {shown} |")


if __name__ == "__main__":
    main()
