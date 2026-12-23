#!/usr/bin/env python3
"""Set the generated project's knownRegions to Config/languages.json (+ Base).

Xcode only compiles a String Catalog language into the bundle when the project knows
that region. XcodeGen may not infer regions from .xcstrings files, so CI runs this
right after `xcodegen generate`. Usage:

    python3 scripts/patch_known_regions.py HTMLAIViewer.xcodeproj/project.pbxproj
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BLOCK = re.compile(r"knownRegions = \((.*?)\);", re.DOTALL)


def quoted(region: str) -> str:
    return region if re.fullmatch(r"[A-Za-z0-9_]+", region) else f'"{region}"'


def patch(text: str, regions: list[str]) -> str:
    if not BLOCK.search(text):
        raise SystemExit("error: knownRegions block not found in project.pbxproj")
    body = "".join(f"\n\t\t\t\t{quoted(r)}," for r in regions)
    return BLOCK.sub(lambda _: f"knownRegions = ({body}\n\t\t\t);", text, count=1)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    pbxproj = Path(sys.argv[1])
    data = json.loads((ROOT / "Config" / "languages.json").read_text(encoding="utf-8"))
    regions = list(dict.fromkeys([*data["languages"], "Base"]))
    pbxproj.write_text(patch(pbxproj.read_text(encoding="utf-8"), regions), encoding="utf-8")
    print(f"knownRegions set to: {', '.join(regions)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
