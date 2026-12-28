#!/usr/bin/env python3
"""Sends Agate a page as the Save to Agate extension would, to try the
agate://save link without the extension.

    1. In Agate: Settings > Web Extension, check a base, Copy Configuration.
    2. python3 scripts/send_web_page.py [--long] [--no-open] [--key wrong]

The configuration is read from the clipboard. The page goes to the first
base it lists, with a value for each of its fields. --long sends it
through the clipboard, as the extension does for long pages. --no-open
asks Agate to stay behind and confirm with a notification.
"""
import base64
import json
import random
import subprocess
import sys

SAMPLES = {
    "text": "Steph Ango",
    "number": 42,
    "rating": 4,
    "date": "2025-03-02",
    "checkbox": True,
    "url": "https://stephango.com/defuddle",
    "image": "https://stephango.com/assets/defuddle.png",
}


def main(argv):
    config = json.loads(subprocess.run(["pbpaste"], capture_output=True, text=True, check=True).stdout)
    base = config["bases"][0]
    fields = {}
    for field in base["fields"]:
        kind = field["type"]
        if kind == "select":
            fields[field["id"]] = (field.get("options") or ["Test"])[-1]
        elif kind == "multiSelect":
            fields[field["id"]] = (field.get("options") or ["Test"])[:2]
        elif kind in SAMPLES:
            fields[field["id"]] = SAMPLES[kind]
    key = argv[argv.index("--key") + 1] if "--key" in argv else config["key"]
    message = {
        "agate": 1,
        "key": key,
        "vault": config["vault"]["id"],
        "base": base["path"],
        "rev": base["rev"],
        "template": base.get("template"),
        "title": "Comment Defuddle nettoie une page",
        "fields": fields,
        "page": {"url": "https://stephango.com/defuddle", "title": "Defuddle — Steph Ango"},
        "open": "--no-open" not in argv,
    }
    if base.get("content", True):
        message["content"] = "Defuddle retire les menus, les publicités et le reste.\n\n## Comment ça marche\n\nUn **essai** avec des accents : é, à, ç."
    if "--long" in argv:
        ticket = random.randint(10000, 99999)
        message["ticket"] = ticket
        subprocess.run(["pbcopy"], input=json.dumps(message, ensure_ascii=False), text=True, check=True)
        link = f"agate://save?clipboard={ticket}"
    else:
        data = base64.urlsafe_b64encode(json.dumps(message, ensure_ascii=False).encode()).decode().rstrip("=")
        link = "agate://save?d=" + data
    print(f"Sending to {config['vault']['name']} / {base['path']} ({len(link)} characters)")
    subprocess.run(["open", link], check=True)


if __name__ == "__main__":
    main(sys.argv[1:])
