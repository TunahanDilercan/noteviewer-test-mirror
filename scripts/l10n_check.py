#!/usr/bin/env python3
"""Validate every String Catalog (.xcstrings) in the repo (docs/13 §5.3).

Checks, per key:
  * a translator comment exists
  * every language in Config/languages.json has a non-empty value
  * format placeholders (%@, %lld, %1$@, ${applicationName} ...) match the development
    language
  * no "stale" entries
  * a right-to-left text that starts with a Latin word or a filled-in value starts with
    U+200F, else the whole sentence is laid out from the left
  * a text that names a button uses that button's own translation (QUOTES)
  * product names and code words are kept as they are (KEEP)
And once: both Info.plist files list exactly the languages of Config/languages.json.
"needs_review" values are reported as warnings; pass --require-reviewed to fail on them
(use that in the release workflow).

Runs on Windows, Linux and macOS with plain Python 3. Exit code 1 on any error.
"""

from __future__ import annotations

import argparse
import json
import plistlib
import re
import sys
import unicodedata
from pathlib import Path

from alphabets import mixed_words

ROOT = Path(__file__).resolve().parent.parent
SEARCH_DIRS = ["App", "ShareExtension", "Packages"]
SKIP_PARTS = {".build", "DerivedData", "build"}
PLACEHOLDER = re.compile(
    r"\$\{\w+\}|%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[@dDiuUxXoOfFeEgGcCsSpaA]"
)

# Text -> the buttons it names. A wrong name sends the reader looking for a missing button.
QUOTES = {
    "Import.aiPromptStep3": ["Import.aiPromptPasteReply"],
    "Import.pasteTitle": ["Library.pasteHTML"],
    "Library.linkHelpMessage": ["Library.openFile", "Library.pasteHTML"],
    "Library.storageUnavailableMessage": ["Library.storageTryAgain"],
    "Reader.inkPrepareFailedMessage": ["Reader.modeWrite"],
    "Reader.writeTipMessage": ["Reader.modeWrite"],
}
KEEP = re.compile(
    r"Noteviewer|ChatGPT|Claude|Gemini|WhatsApp|Apple Pencil|App Store|Markdown|React"
    r"|JavaScript|\.html|HTML|CSS|SVG|prefers-color-scheme|break-inside: avoid|\bPDF\b|\bPro\b|\b360\b"
)
RIGHT_TO_LEFT = {"ar", "fa", "he", "ur"}
MARK = "\u200f"
# Becomes a file name, where an invisible sign would be in the way.
UNMARKED = {"inkMarkedFilename"}
PLISTS = ["App/Info.plist", "ShareExtension/Info.plist"]


def load_languages() -> tuple[str, list[str]]:
    data = json.loads((ROOT / "Config" / "languages.json").read_text(encoding="utf-8"))
    return data["development"], data["languages"]


def catalogs() -> list[Path]:
    found: list[Path] = []
    for directory in SEARCH_DIRS:
        for path in (ROOT / directory).rglob("*.xcstrings"):
            if not SKIP_PARTS.intersection(path.parts):
                found.append(path)
    return sorted(found)


def string_units(localization: dict, path: str = "") -> list[tuple[str, dict]]:
    """Flatten a localization into (variation path, stringUnit) pairs."""
    units: list[tuple[str, dict]] = []
    if "stringUnit" in localization:
        units.append((path or "value", localization["stringUnit"]))
    for kind, cases in localization.get("variations", {}).items():
        for case, nested in cases.items():
            units.extend(string_units(nested, f"{path}{kind}.{case}/"))
    return units


def placeholders(value: str) -> list[str]:
    return sorted(PLACEHOLDER.findall(value.replace("%%", "")))


def needs_direction_mark(value: str) -> bool:
    """The first letter decides the direction, and a value put in may be a Latin title."""
    letters = [unicodedata.bidirectional(c) for c in PLACEHOLDER.sub("A", value)]
    strong = [letter for letter in letters if letter in ("L", "R", "AL")]
    return strong[:1] == ["L"] and len(set(strong)) > 1


def check_catalog(path: Path, dev: str, languages: list[str], strict: bool) -> tuple[int, int]:
    errors = warnings = 0
    rel = path.relative_to(ROOT).as_posix()

    def error(message: str) -> None:
        nonlocal errors
        errors += 1
        print(f"error: {rel}: {message}")

    def warn(message: str) -> None:
        nonlocal warnings
        warnings += 1
        print(f"warning: {rel}: {message}")

    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        error(f"invalid JSON ({exc})")
        return errors, warnings

    if data.get("sourceLanguage") != dev:
        error(f"sourceLanguage must be '{dev}'")

    for key, entry in sorted(data.get("strings", {}).items()):
        if entry.get("shouldTranslate") is False:
            continue
        if not entry.get("comment", "").strip():
            error(f"'{key}' has no translator comment")
        locs = entry.get("localizations", {})

        dev_units = dict(string_units(locs.get(dev, {})))
        if not dev_units:
            error(f"'{key}' has no '{dev}' value")
            continue
        dev_reference = dev_units.get("value") or next(iter(dev_units.values()))
        expected = placeholders(dev_reference.get("value", ""))

        for extra in sorted(set(locs) - set(languages)):
            warn(f"'{key}' has unsupported language '{extra}'")

        for lang in languages:
            units = string_units(locs.get(lang, {}))
            if not units:
                error(f"'{key}' missing language '{lang}'")
                continue
            for variation, unit in units:
                value = unit.get("value", "")
                state = unit.get("state", "")
                where = f"'{key}' [{lang} {variation}]"
                if not value.strip():
                    error(f"{where} is empty")
                if state == "stale":
                    error(f"{where} is stale")
                elif state == "needs_review":
                    if strict:
                        error(f"{where} needs review")
                    else:
                        warnings += 1
                if lang in RIGHT_TO_LEFT and key not in UNMARKED and needs_direction_mark(value):
                    error(f"{where} starts from the left, put U+200F in front")
                if strange := mixed_words(value):
                    error(f"{where} has two alphabets in {strange}")
                if placeholders(value) != expected:
                    error(f"{where} placeholders {placeholders(value)} != {expected}")
    return errors, warnings


def check_words(files: list[Path], dev: str, languages: list[str]) -> list[str]:
    """Button names quoted in other texts, and the words no translation may change."""
    texts: dict[str, dict[str, str]] = {}
    for path in files:
        strings = json.loads(path.read_text(encoding="utf-8")).get("strings", {})
        for key, entry in strings.items():
            texts[f"{path.stem}.{key}"] = {
                lang: " ".join(unit.get("value", "") for _, unit in string_units(value))
                for lang, value in entry.get("localizations", {}).items()
            }
    problems = []
    for name, values in sorted(texts.items()):
        kept = set(KEEP.findall(values.get(dev, "")))
        for lang in languages:
            value = values.get(lang, "")
            for word in sorted(word for word in kept if word not in value):
                problems.append(f"{name} [{lang}] lost '{word}'")
            for button in QUOTES.get(name, []):
                if texts[button].get(lang, "").lstrip(MARK) not in value:
                    problems.append(f"{name} [{lang}] does not name '{texts[button].get(lang)}'")
    for plist in PLISTS:
        listed = plistlib.loads((ROOT / plist).read_bytes()).get("CFBundleLocalizations", [])
        if sorted(listed) != sorted(languages):
            problems.append(f"{plist}: CFBundleLocalizations differs from Config/languages.json")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--require-reviewed", action="store_true")
    args = parser.parse_args()

    dev, languages = load_languages()
    files = catalogs()
    if not files:
        print("error: no .xcstrings files found")
        return 1

    total_errors = total_warnings = 0
    for path in files:
        errs, warns = check_catalog(path, dev, languages, args.require_reviewed)
        total_errors += errs
        total_warnings += warns
    for problem in check_words(files, dev, languages):
        print(f"error: {problem}")
        total_errors += 1

    print(
        f"l10n_check: {len(files)} catalogs, {len(languages)} languages, "
        f"{total_errors} errors, {total_warnings} warnings (needs_review counted as warnings)"
    )
    return 1 if total_errors else 0


if __name__ == "__main__":
    sys.exit(main())
