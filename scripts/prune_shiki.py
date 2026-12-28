#!/usr/bin/env python3
"""Lists the Shiki grammars and themes Agate leaves out of its apps: those
of languages not in shiki-languages.txt nor needed by one there, and the
themes other than the two CodeHighlighter uses. ShikiSwift ships 260
grammars and 65 themes, 8.6 MB.

    prune_shiki.py SHIKI_RESOURCES LANGUAGES > scripts/shiki-unused.xcfilelist

SHIKI_RESOURCES is ShikiSwift's Sources/Shiki/Resources, in the package
checkout of the version project.yml pins. The list is the output file list
of the apps' build phase "Leave out unused code languages", which deletes
those files from the copied bundle: declared one by one, the script sandbox
lets it. Run again when ShikiSwift or the languages change.

LEFT_OUT are left out even where a language kept can embed them, for
their license; CodeHighlighter gives Shiki an empty grammar for each.

Shiki's manifest still names the languages left out; Agate shows a block
in one as plain text (CodeHighlighter: the grammar is missing)."""
import json
import os
import sys

THEMES = {"github-light", "github-dark"}
# gnuplot is under the GPL-3.0, whose terms the App Store's conflict with;
# glsl has no license. The same list as CodeHighlighter's `leftOut`.
LEFT_OUT = {"gnuplot", "glsl"}
PREFIX = "$(SHIKI_RESOURCES)/"


def main():
    folder, keep_file = sys.argv[1], sys.argv[2]
    with open(keep_file) as f:
        wanted = [line.strip().lower() for line in f if line.strip() and not line.startswith("#")]
    with open(os.path.join(folder, "language-manifest.json")) as f:
        manifest = json.load(f)
    languages = {language["id"]: language for language in manifest["languages"]}
    aliases = {name.lower(): id for name, id in manifest["aliases"].items()}
    for language in manifest["languages"]:
        for alias in language.get("aliases", []):
            aliases.setdefault(alias.lower(), language["id"])

    def resolve(name):
        return name if name in languages else aliases.get(name)

    kept = set()
    queue = []
    for name in wanted:
        id = resolve(name)
        if id is None:
            sys.exit(f"Shiki has no language {name}")
        queue.append(id)
    # The languages each needs, now or once it finds them in a text. An
    # injection comes with the language that lists it (vue its directives).
    while queue:
        id = queue.pop()
        if id in kept or id in LEFT_OUT or id not in languages:
            continue
        kept.add(id)
        language = languages[id]
        for dependency in language.get("embeddedLangs", []) + language.get("embeddedLangsLazy", []):
            resolved = resolve(dependency.lower())
            if resolved and resolved not in kept:
                queue.append(resolved)

    unused = sorted(language["resource"] for id, language in languages.items() if id not in kept)
    with open(os.path.join(folder, "theme-manifest.json")) as f:
        themes = json.load(f)["themes"]
    unused += sorted(theme["resource"] for theme in themes if theme["id"] not in THEMES)
    print(f"# Made by scripts/prune_shiki.py: {len(kept)} of {len(languages)} languages kept.")
    for resource in unused:
        print(PREFIX + resource)


if __name__ == "__main__":
    main()
