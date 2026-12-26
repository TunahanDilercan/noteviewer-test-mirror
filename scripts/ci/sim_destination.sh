#!/usr/bin/env bash
# Prints an xcodebuild destination for the newest iPhone (or iPad) simulator the selected
# Xcode can use. A machine may also hold newer systems, for another Xcode. The folding
# iPhone is left out: its screens are not those of the other iPhones.
# Usage: DEST="$(scripts/ci/sim_destination.sh)"            # iPhone
#        DEST="$(scripts/ci/sim_destination.sh iPad)"       # iPad
set -euo pipefail

FAMILY="${1:-iPhone}"

SDK="$(xcrun --sdk iphonesimulator --show-sdk-version)"

xcrun simctl list devices available --json | python3 -c '
import json, re, sys
family = sys.argv[1]
newest = tuple(int(part) for part in sys.argv[2].split(".")[:2])
data = json.load(sys.stdin)["devices"]
best = None
for runtime, devices in data.items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2)))
    if version > newest:
        continue
    for device in devices:
        if device["name"] == "iPhone Duo":
            continue
        if device["name"].startswith(family) and (best is None or version > best[0]):
            best = (version, device["udid"], device["name"])
if best is None:
    sys.exit("error: no available %s simulator" % family)
print("platform=iOS Simulator,id=%s" % best[1])
print("using %s (iOS %d.%d)" % (best[2], best[0][0], best[0][1]), file=sys.stderr)
' "$FAMILY" "$SDK"
