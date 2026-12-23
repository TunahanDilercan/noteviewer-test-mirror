#!/usr/bin/env python3
"""Add a language to the app, or replace its texts, from one plain text file.

    python3 scripts/l10n_add_language.py nl nl.txt     add or replace
    python3 scripts/l10n_add_language.py --template    print the English file to translate

Each line is `Table.key | text`. The sample note uses `sample.<key>` and, for its quiz,
`sample.question1 | question ~ answer ~ answer ~ answer ~ why`. Nothing is written unless
every text is there and keeps its placeholders. Everything is marked `needs_review`
(docs/25). Then it registers the language in Config/languages.json, both Info.plist files
and the sample note. Run `build_samples.py` and `l10n_check.py` afterwards.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

from l10n_check import catalogs, placeholders

ROOT = Path(__file__).resolve().parent.parent
SAMPLE = ROOT / "samples/sample-note/strings.json"
LANGUAGES = ROOT / "Config/languages.json"
PLISTS = [ROOT / "App/Info.plist", ROOT / "ShareExtension/Info.plist"]
# The same in every language.
BRAND = {"Common.appName", "ShareExtension.title", "Store.proTitle"}


def read(path: Path) -> str:
    return path.read_bytes().decode("utf-8")


def write(path: Path, text: str, like: str) -> None:
    """Keep the line endings the file already has."""
    text = text.replace("\r\n", "\n")
    path.write_bytes((text.replace("\n", "\r\n") if "\r\n" in like else text).encode("utf-8"))


def table(path: Path) -> str:
    # The app and the extension both have an InfoPlist table.
    return "Extension.InfoPlist" if path.match("ShareExtension/*/InfoPlist.xcstrings") else path.stem


def english() -> dict[str, str]:
    texts = {}
    for path in catalogs():
        for key, entry in json.loads(read(path))["strings"].items():
            texts[f"{table(path)}.{key}"] = entry["localizations"]["en"]["stringUnit"]["value"]
    for key, value in json.loads(read(SAMPLE))["en"].items():
        if key == "questions":
            for number, item in enumerate(value, 1):
                texts[f"sample.question{number}"] = " ~ ".join(
                    [item["q"], *item["options"], item["why"]]
                )
        else:
            texts[f"sample.{key}"] = value
    return texts


def sample_text(data: dict) -> str:
    """One line per text and per question: readable, and small diffs."""

    def compact(value: object) -> str:
        return json.dumps(value, ensure_ascii=False)

    notes = []
    for language, note in data.items():
        lines = [
            f"    {compact(key)}: [\n" + ",\n".join(f"      {compact(q)}" for q in value) + "\n    ]"
            if key == "questions"
            else f"    {compact(key)}: {compact(value)}"
            for key, value in note.items()
        ]
        notes.append(f"  {compact(language)}: {{\n" + ",\n".join(lines) + "\n  }")
    return "{\n" + ",\n".join(notes) + "\n}\n"


def is_brand(name: str) -> bool:
    return name in BRAND or "InfoPlist." in name


def parse(path: Path, source: dict[str, str]) -> dict[str, str]:
    texts, problems = {}, []
    for number, line in enumerate(read(path).splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        name, bar, text = line.partition(" | ")
        name, text = name.strip(), text.strip()
        if not bar or not text:
            problems.append(f"line {number}: not `Table.key | text`")
        elif name not in source:
            problems.append(f"line {number}: unknown key {name}")
        elif name in texts:
            problems.append(f"line {number}: {name} is there twice")
        texts[name] = text
    for name, text in source.items():
        if name not in texts:
            if is_brand(name):
                texts[name] = text
            else:
                problems.append(f"missing {name}")
        elif placeholders(texts[name]) != placeholders(text):
            problems.append(f"{name}: placeholders differ from the English")
        elif texts[name].count(" ~ ") != text.count(" ~ "):
            problems.append(f"{name}: a different number of parts")
    if problems:
        raise SystemExit("nothing was written:\n  " + "\n  ".join(problems))
    return texts


def register(language: str) -> None:
    raw = read(LANGUAGES)
    if language in json.loads(raw)["languages"]:
        return
    write(LANGUAGES, re.sub(r'(\s*)\]', rf', "{language}"\1]', raw, count=1), raw)
    for plist in PLISTS:
        raw = read(plist)
        block = re.compile(r"(<key>CFBundleLocalizations</key>\s*<array>.*?)(\s*</array>)", re.S)
        new, count = block.subn(rf"\1\n\t\t<string>{language}</string>\2", raw, count=1)
        if count != 1:
            raise SystemExit(f"error: no CFBundleLocalizations in {plist}")
        write(plist, new, raw)


def add(language: str, path: Path) -> None:
    texts = parse(path, english())
    for catalog in catalogs():
        raw = read(catalog)
        data = json.loads(raw)
        for key, entry in data["strings"].items():
            name = f"{table(catalog)}.{key}"
            # A product name needs no translation, so there is nothing to review.
            state = "translated" if is_brand(name) else "needs_review"
            entry["localizations"][language] = {
                "stringUnit": {"state": state, "value": texts[name]}
            }
            entry["localizations"] = dict(sorted(entry["localizations"].items()))
        out = json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : "))
        write(catalog, out + ("\n" if raw.endswith("\n") else ""), raw)

    raw = read(SAMPLE)
    data = json.loads(raw)
    note: dict = {}
    for key, value in data["en"].items():
        if key != "questions":
            note[key] = texts[f"sample.{key}"]
            continue
        note[key] = []
        for number, item in enumerate(value, 1):
            question, *options, why = texts[f"sample.question{number}"].split(" ~ ")
            note[key].append({"q": question, "options": options, "answer": item["answer"], "why": why})
    data[language] = note
    write(SAMPLE, sample_text(data), raw)
    register(language)
    print(f"{language}: {len(texts)} texts")


def main() -> int:
    if sys.argv[1:] == ["--template"]:
        for name, text in english().items():
            if not is_brand(name):
                print(f"{name} | {text}")
        return 0
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    add(sys.argv[1], Path(sys.argv[2]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
