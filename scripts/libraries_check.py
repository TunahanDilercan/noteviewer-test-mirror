#!/usr/bin/env python3
"""Checks the libraries the app carries for notes (docs/27 section 5).

    python scripts/libraries_check.py            files are the ones on record (no network)
    python scripts/libraries_check.py --online   also newest versions and known weaknesses (OSV)
    python scripts/libraries_check.py --record   write the checksums after an update

Run --online before every release and once a month. Exit code 1: a file differs, a file is
not on record, or OSV lists a weakness nobody has judged yet (`accepted` in the record).
"""

import hashlib
import json
import pathlib
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
FOLDER = ROOT / "Packages/ReaderKit/Sources/ReaderKit/OfflineLibraries"
RECORD = ROOT / "scripts/offline_libraries.json"


def checksums() -> dict[str, str]:
    """Every carried file except our own README."""
    return {
        path.relative_to(FOLDER).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sorted(FOLDER.rglob("*"))
        if path.is_file() and path.name != "README.md"
    }


def file_problems(recorded: dict[str, str], found: dict[str, str]) -> list[str]:
    problems = [f"{name}: on record, but missing" for name in recorded.keys() - found.keys()]
    problems += [f"{name}: not on record" for name in found.keys() - recorded.keys()]
    problems += [
        f"{name}: differs from the published file"
        for name in recorded.keys() & found.keys()
        if recorded[name] != found[name]
    ]
    return sorted(problems)


def fetch(url: str, body: dict | None = None) -> dict:
    data = json.dumps(body).encode() if body else None
    request = urllib.request.Request(url, data, {"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=30) as reply:
        return json.load(reply)


def newest(versions: list[str], line: str) -> str:
    """The highest finished version that starts with `line` (`0.16`, `4`)."""
    kept = [v for v in versions if v.startswith(line + ".") and "-" not in v]
    return max(kept, key=lambda v: [int(part) for part in v.split(".")])


def online_problems(package: dict) -> list[str]:
    name, version = package["npm"], package["version"]
    info = fetch("https://registry.npmjs.org/" + name.replace("/", "%2F"))
    in_line = newest(list(info["versions"]), package["line"])
    note = "current" if in_line == version else f"UPDATE: {in_line}"
    print(f"{name} {version} (line {package['line']}): {note}; latest {info['dist-tags']['latest']}")

    query = {"version": version, "package": {"name": name, "ecosystem": "npm"}}
    known = [entry["id"] for entry in fetch("https://api.osv.dev/v1/query", query).get("vulns", [])]
    for entry in known:
        print(f"  {entry}: {package['accepted'].get(entry, 'NOT JUDGED')}")
    return [f"{name} {version}: {entry}" for entry in known if entry not in package["accepted"]]


def main(arguments: list[str]) -> int:
    record = json.loads(RECORD.read_text(encoding="utf-8"))
    if "--record" in arguments:
        record["files"] = checksums()
        RECORD.write_text(json.dumps(record, indent=2) + "\n", encoding="utf-8", newline="\n")
    problems = file_problems(record["files"], checksums())
    if "--online" in arguments:
        for package in record["packages"]:
            problems += online_problems(package)
    for problem in problems:
        print("PROBLEM", problem)
    print(f"libraries_check: {len(record['files'])} files, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
