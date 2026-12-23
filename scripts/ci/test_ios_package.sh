#!/usr/bin/env bash
# Runs an iOS-only local package's tests on a simulator.
# Usage: scripts/ci/test_ios_package.sh ReaderKit "platform=iOS Simulator,id=..."
set -euo pipefail

PACKAGE="$1"
DEST="$2"
ROOT="$(pwd)"
cd "Packages/$PACKAGE"
# Kept for the uploaded results: -quiet hides the reason a Swift Testing test failed.
RESULT="$ROOT/build/$PACKAGE.xcresult"
rm -rf "$RESULT"

# -quiet prints no counts, so the evidence line comes from the result bundle. A run
# that executed no tests fails: "passed" must mean tests actually ran.
summarize() {
  xcrun xcresulttool get test-results summary --path "$RESULT" --compact |
    python3 -c '
import json, sys
s = json.load(sys.stdin)
total = s.get("totalTestCount", 0)
counts = [s.get(k, 0) for k in ("passedTests", "failedTests", "skippedTests")]
print("%s: %d tests, %d passed, %d failed, %d skipped" % (sys.argv[1], total, *counts))
sys.exit(0 if total > 0 else 1)
' "$PACKAGE"
}

# Xcode names the auto-generated scheme either after the product or "<Package>-Package".
for scheme in "$PACKAGE" "$PACKAGE-Package"; do
  if xcodebuild -list 2>/dev/null | grep -qx "        $scheme"; then
    status=0
    xcodebuild test -scheme "$scheme" -destination "$DEST" -quiet \
      -resultBundlePath "$RESULT" || status=$?
    summarize || { echo "error: $PACKAGE ran no tests" >&2; exit 1; }
    exit "$status"
  fi
done
echo "error: no test scheme found for $PACKAGE" >&2
xcodebuild -list >&2
exit 1
