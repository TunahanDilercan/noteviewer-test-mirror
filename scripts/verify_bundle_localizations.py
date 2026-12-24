#!/usr/bin/env python3
"""Check that a built .app (and its share extension) contains every language.

For each language in Config/languages.json, the app must contain
`<lang>.lproj/Common.strings` (or .stringsdict) and the extension
`PlugIns/ShareExtension.appex/<lang>.lproj/ShareExtension.strings`. Usage:

    python3 scripts/verify_bundle_localizations.py path/to/HTMLAIViewer.app
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECKS = [
    (".", "Common"),
    (".", "Errors"),
    (".", "Library"),
    (".", "Import"),
    (".", "Reader"),
    (".", "Store"),
    (".", "Support"),
    (".", "Welcome"),
    (".", "InfoPlist"),
    ("PlugIns/ShareExtension.appex", "ShareExtension"),
    ("PlugIns/ShareExtension.appex", "InfoPlist"),
]


def has_table(lproj: Path, table: str) -> bool:
    return (lproj / f"{table}.strings").exists() or (lproj / f"{table}.stringsdict").exists()


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    app = Path(sys.argv[1])
    if not app.is_dir():
        print(f"error: {app} is not a bundle directory")
        return 1

    languages = json.loads((ROOT / "Config" / "languages.json").read_text(encoding="utf-8"))[
        "languages"
    ]
    missing: list[str] = []
    for bundle, table in CHECKS:
        for lang in languages:
            lproj = app / bundle / f"{lang}.lproj"
            if not has_table(lproj, table):
                missing.append(f"{bundle}/{lang}.lproj/{table}")

    if missing:
        print("error: missing compiled localizations:")
        for item in missing:
            print(f"  - {item}")
        return 1
    print(f"verify_bundle_localizations: {len(CHECKS)} tables x {len(languages)} languages OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
