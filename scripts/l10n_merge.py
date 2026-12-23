#!/usr/bin/env python3
"""Merge keys from a JSON spec into String Catalogs (creates catalogs if missing).

Spec format:

    {
      "App/Resources/Localization/Library.xcstrings": {
        "emptyTitle": {
          "comment": "Empty library title. Short.",
          "values": {"en": "No notes yet", "de": "Noch keine Notizen", ...}
        }
      }
    }

English values are marked "translated", all others "needs_review" (AI translations),
unless the spec entry sets "reviewed": true. Existing keys are replaced; pass
--remove KEY@path to delete keys. Output is stable (sorted keys) so diffs stay small.

    python scripts/l10n_merge.py spec.json [--remove placeholderTitle@App/.../Common.xcstrings]
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def load(path: Path) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


def save(path: Path, data: dict) -> None:
    data["strings"] = dict(sorted(data["strings"].items()))
    text = json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : ")) + "\n"
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)


def entry(spec: dict, development: str) -> dict:
    reviewed = spec.get("reviewed", False)
    localizations = {}
    for lang, value in sorted(spec["values"].items()):
        state = "translated" if lang == development or reviewed else "needs_review"
        localizations[lang] = {"stringUnit": {"state": state, "value": value}}
    return {
        "comment": spec["comment"],
        "extractionState": "manual",
        "localizations": localizations,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("spec", nargs="?")
    parser.add_argument("--remove", action="append", default=[], metavar="KEY@PATH")
    args = parser.parse_args()

    development = json.loads((ROOT / "Config" / "languages.json").read_text(encoding="utf-8"))[
        "development"
    ]
    touched: dict[Path, dict] = {}

    if args.spec:
        spec = json.loads(Path(args.spec).read_text(encoding="utf-8"))
        for relative, keys in spec.items():
            path = ROOT / relative
            catalog = touched.setdefault(path, load(path))
            for key, value in keys.items():
                catalog["strings"][key] = entry(value, development)

    for item in args.remove:
        key, _, relative = item.partition("@")
        path = ROOT / relative
        catalog = touched.setdefault(path, load(path))
        catalog["strings"].pop(key, None)

    for path, catalog in touched.items():
        save(path, catalog)
        print(f"updated {path.relative_to(ROOT).as_posix()} ({len(catalog['strings'])} keys)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
