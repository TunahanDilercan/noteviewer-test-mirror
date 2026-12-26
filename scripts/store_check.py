#!/usr/bin/env python3
"""Checks the App Store texts in docs/magaza: limits, missing parts, other brands (docs/22 M1, M2).

Each file is one localization: `## name`, `## subtitle`, `## promo`, `## keywords`,
`## description`, `## captions` (five lines). The name says what people search
for and ends with the brand.
Apple names two limits for the keywords: 100 characters (developer.apple.com/app-store/search)
and 100 bytes (App Store Connect help). The files use characters, the most important words
first; the output says how many words fit if App Store Connect counts bytes.
Usage: python scripts/store_check.py [locale ...]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "docs" / "magaza"
BRAND = "Noteviewer"
LIMITS = {"name": 30, "subtitle": 30, "promo": 170, "keywords": 100, "description": 4000}
CAPTIONS = 5
CAPTION_LIMIT = 40
BRANDS = [
    "chatgpt", "openai", "ielts", "claude", "anthropic", "gemini", "google", "whatsapp", "goodnotes",
    "notability", "onenote", "microsoft", "notion", "android", "copilot", "telegram",
]
# Entrance exams and the bodies that hold them: names that belong to others, and the app does
# not prepare for them (App Review 2.3.7).
EXAMS = {
    "neet", "jee", "upsc", "gpsc", "kpsc", "mpsc", "opsc", "tnpsc", "tspsc", "psc", "keam", "eamcet",
    "chse", "mdcat", "css", "utbk", "spm", "stpm", "enem", "atar", "hsc", "нмт", "sat", "yks",
}


def parse(path):
    parts = re.split(r"^## (\w+)\s*$", path.read_text(encoding="utf-8"), flags=re.M)
    return {parts[i]: parts[i + 1].strip() for i in range(1, len(parts), 2)}


def words(text):
    return {w for w in re.split(r"[^\w]+", text.lower()) if w}


def within_bytes(keywords, limit=100):
    """How many of the first words fit: "9 of 14"."""
    listed = keywords.split(",")
    count = len(listed)
    while count and len(",".join(listed[:count]).encode()) > limit:
        count -= 1
    return f"{count} of {len(listed)}"


def check(path):
    page = parse(path)
    errors = [f"missing {key}" for key in [*LIMITS, "captions"] if not page.get(key)]
    if errors:
        return errors, page
    for key, limit in LIMITS.items():
        length = len(page[key])
        if length > limit:
            errors.append(f"{key}: {length} of {limit}")
    if not page["name"].endswith(BRAND):
        errors.append(f"name: does not end with {BRAND}")
    if BRAND.lower() in (page["subtitle"] + page["keywords"]).lower():
        errors.append(f"{BRAND} belongs in the name, it is searched anyway")
    everything = "\n".join(page.values()).lower()
    errors += [f"other brand: {brand}" for brand in BRANDS if brand in everything]
    keywords = page["keywords"].split(",")
    errors += [f"keyword with a space at its edge: '{k}'" for k in keywords if k != k.strip()]
    errors += [f"keyword too short: '{k}'" for k in keywords if len(k) < 3 and k.isascii()]
    errors += [f"exam name: {k}" for k in keywords if k.lower() in EXAMS]
    errors += [f"keyword twice: {k}" for k in set(keywords) if keywords.count(k) > 1]
    used = words(page["name"].replace(BRAND, "") + " " + page["subtitle"])
    errors += [f"keyword already in the name or subtitle: {k}" for k in keywords if k.lower() in used]
    if "HTML" not in page["name"]:
        errors.append("name: HTML is what people search")
    captions = page["captions"].splitlines()
    if len(captions) != CAPTIONS:
        errors.append(f"captions: {len(captions)} of {CAPTIONS}")
    # Picture 3 is the library, picture 4 the share sheet (gorseller.mjs).
    elif "HTML" not in captions[2] or "PDF" not in captions[3].upper():
        errors.append("captions: the third names the HTML file, the fourth the PDF")
    errors += [f"caption too long ({len(c)}): {c}" for c in captions if len(c) > CAPTION_LIMIT]
    if "Apple Pencil" not in page["description"]:
        errors.append("description: Apple Pencil is the main feature")
    return errors, page


def main():
    chosen = sys.argv[1:]
    paths = [p for p in sorted(ROOT.glob("*.md")) if p.stem != "README"]
    paths = [p for p in paths if not chosen or p.stem in chosen]
    failed = 0
    for path in paths:
        errors, page = check(path)
        failed += bool(errors)
        room = 100 - len(page.get("keywords", ""))
        fit = within_bytes(page.get("keywords", ""))
        print(f"{path.stem}: {'; '.join(errors) or 'ok'} (keywords: {room} left, {fit} in 100 bytes)")
    print(f"store_check: {len(paths)} localizations, {failed} with errors")
    return 1 if failed or not paths else 0


if __name__ == "__main__":
    sys.exit(main())
