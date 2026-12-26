#!/usr/bin/env bash
# UI tests on the newest iPad simulator, with the build `test_iphone.sh` made.
# IPAD_ONLY (optional): test identifiers separated by spaces; default: all UI tests.
# REPEAT (optional): runs every test this many times, to measure one that fails now and then.
set -uo pipefail

selected=()
for name in ${IPAD_ONLY:-HTMLAIViewerUITests}; do selected+=("-only-testing:$name"); done
[ -n "${REPEAT:-}" ] && selected+=(-test-iterations "$REPEAT")

if ! scripts/ci/ipad_ready.sh; then
  echo "| UI tests (iPad): no test products | 0 | 1 |" >>build/timings.md
  exit 1
fi
DEST="$(scripts/ci/sim_destination.sh iPad 2>>build/destinations.txt)"
scripts/ci/timed.sh "Simulator start (iPad)" scripts/ci/settle_simulator.sh "$DEST"
scripts/ci/timed.sh "UI tests (iPad)" scripts/ci/run_tests.sh "${UI_LIMIT:-40}" build/iPadTests.xcresult \
  xcodebuild test-without-building \
  -project "${PROJECT:-HTMLAIViewer.xcodeproj}" -scheme "${SCHEME:-HTMLAIViewer}" \
  -destination "$DEST" -derivedDataPath build/DerivedData \
  "${selected[@]}" CODE_SIGNING_ALLOWED=NO
status=$?
scripts/ci/share_log.sh "$DEST" build/share-ipad.log
exit "$status"
