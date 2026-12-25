#!/usr/bin/env python3
"""Which app code the tests never ran.

  coverage.py shrink RESULT.xcresult OUT.json   on the Mac: what xccov reports, made small
  coverage.py gaps OUT.json...                  anywhere: functions no given report ran

Every job runs other tests, so the reports are put together: a function counts as covered as
far as the best report covered it. That is a lower bound, never too kind. The packages have
tests of their own that are not in here; `gaps` therefore lists the app and the extension
first and the packages only as a total.
"""
import json
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

OWN = ("/App/", "/ShareExtension/", "/Packages/")


def place(path):
    """`/Users/x/repo/App/A.swift` -> `App/A.swift`, or None for files that are not ours."""
    for part in OWN:
        if part in path and "/Tests/" not in path and "/DerivedSources/" not in path:
            return path[path.index(part) + 1:]
    return None


def shrink(bundle, out):
    raw = subprocess.run(
        ["xcrun", "xccov", "view", "--report", "--json", bundle],
        check=True, capture_output=True, text=True).stdout
    files = {}
    for target in json.loads(raw)["targets"]:
        for file in target["files"]:
            name = place(file["path"])
            if not name:
                continue
            files.setdefault(name, []).extend(
                [f["name"], f["lineNumber"], f["coveredLines"], f["executableLines"]]
                for f in file["functions"])
    Path(out).write_text(json.dumps(files), encoding="utf-8")
    print(f"coverage: {len(files)} files -> {out}")


def gaps(reports):
    best = defaultdict(dict)
    for report in reports:
        for name, functions in json.loads(Path(report).read_text(encoding="utf-8")).items():
            for function, line, covered, lines in functions:
                key = (line, function)
                best[name][key] = max(best[name].get(key, (0, lines)), (covered, lines))
    totals = defaultdict(lambda: [0, 0])
    missing = []
    for name, functions in sorted(best.items()):
        area = "/".join(name.split("/")[: 2 if name.startswith("Packages") else 1])
        for (line, function), (covered, lines) in sorted(functions.items()):
            totals[area][0] += covered
            totals[area][1] += lines
            if covered == 0 and lines and not name.startswith("Packages"):
                missing.append((lines, f"{name}:{line}", function))
    for area, (covered, lines) in sorted(totals.items()):
        print(f"{area}: {100 * covered / max(lines, 1):.1f} % of {lines} lines")
    print(f"\nnever run: {len(missing)} functions, {sum(m[0] for m in missing)} lines")
    for lines, where, function in sorted(missing, reverse=True):
        print(f"{lines:4} {where}  {function[:110]}")


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "shrink":
        shrink(*sys.argv[2:])
    elif len(sys.argv) > 2 and sys.argv[1] == "gaps":
        gaps(sys.argv[2:])
    else:
        sys.exit(__doc__)
