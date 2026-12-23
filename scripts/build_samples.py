#!/usr/bin/env python3
"""Build the bundled sample note in every language.

Reads samples/sample-note/template.html and strings.json and writes
App/Resources/SampleNotes/sample-note-<lang>.html (one flat folder, unique names, so the
files do not collide in the app bundle). Re-run after editing the template or strings;
CI checks the output is up to date.

    python scripts/build_samples.py          # write files
    python scripts/build_samples.py --check  # fail if files are stale
"""

from __future__ import annotations

import argparse
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "samples" / "sample-note"
OUTPUT = ROOT / "App" / "Resources" / "SampleNotes"
RTL = {"ar", "he", "fa", "ur"}


def script_json(value: object) -> str:
    """JSON safe to embed inside <script> (no closing tags)."""
    return json.dumps(value, ensure_ascii=False).replace("</", "<\\/")


def render(template: str, lang: str, strings: dict) -> str:
    values = {key: html.escape(str(value)) for key, value in strings.items() if key != "questions"}
    values["lang"] = lang
    values["dir"] = "rtl" if lang.split("-")[0] in RTL else "ltr"
    values["questionsJSON"] = script_json(strings["questions"])
    for key in ("correct", "wrong", "score"):
        values[f"{key}JSON"] = script_json(strings[key])

    def substitute(match: re.Match) -> str:
        key = match.group(1)
        if key not in values:
            raise SystemExit(f"error: {lang}: missing value for {{{{{key}}}}}")
        return values[key]

    return re.sub(r"\{\{(\w+)\}\}", substitute, template)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    template = (SOURCE / "template.html").read_text(encoding="utf-8")
    strings = json.loads((SOURCE / "strings.json").read_text(encoding="utf-8"))
    languages = json.loads((ROOT / "Config" / "languages.json").read_text(encoding="utf-8"))[
        "languages"
    ]

    stale = []
    for lang in languages:
        if lang not in strings:
            print(f"error: samples/sample-note/strings.json has no '{lang}'")
            return 1
        output = OUTPUT / f"sample-note-{lang}.html"
        content = render(template, lang, strings[lang])
        if args.check:
            if not output.exists() or output.read_text(encoding="utf-8") != content:
                stale.append(output.relative_to(ROOT).as_posix())
            continue
        OUTPUT.mkdir(parents=True, exist_ok=True)
        with output.open("w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)

    if stale:
        print("error: sample notes are stale, run scripts/build_samples.py:")
        for path in stale:
            print(f"  - {path}")
        return 1
    print(f"build_samples: {len(languages)} languages {'checked' if args.check else 'written'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
