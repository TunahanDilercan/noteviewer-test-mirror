#!/usr/bin/env bash
# Builds the app and its tests once, then tests on the newest iPhone simulator: first the
# tests inside the app, then the UI tests, each with its own time limit.
# `xcodebuild test` leaves no .xctestrun, which the iPad step needs (`ipad_ready.sh`), so
# building and testing are separate commands.
# ONLY_TESTING (optional): test identifiers separated by spaces, or none; default: all
# tests. APP_LIMIT and UI_LIMIT (optional): minutes for slower machines.
set -uo pipefail

mkdir -p build
DEST="$(scripts/ci/sim_destination.sh 2>>build/destinations.txt)"
# Signed for the simulator only (no account needed): without a signature the app has no App
# Group folder, and what the share extension writes cannot reach it.
COMMON=(-project "${PROJECT:-HTMLAIViewer.xcodeproj}" -scheme "${SCHEME:-HTMLAIViewer}"
  -destination "$DEST" -derivedDataPath build/DerivedData
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)

APP=()
UI=()
for name in ${ONLY_TESTING:-HTMLAIViewerTests HTMLAIViewerUITests}; do
  case "$name" in
    none) ;; # Build only: the iPad step runs the tests.
    HTMLAIViewerUITests*) UI+=("-only-testing:$name") ;;
    *) APP+=("-only-testing:$name") ;;
  esac
done

scripts/ci/timed.sh "Build for testing" xcodebuild build-for-testing "${COMMON[@]}" || exit 1

if ((${#APP[@]} + ${#UI[@]})); then
  scripts/ci/timed.sh "Simulator start (iPhone)" scripts/ci/settle_simulator.sh "$DEST"
fi

status=0
if ((${#APP[@]})); then
  # The simulator's first start alone can take 9 minutes.
  scripts/ci/timed.sh "App tests (iPhone)" scripts/ci/run_tests.sh "${APP_LIMIT:-20}" \
    build/AppTests.xcresult xcodebuild test-without-building "${COMMON[@]}" "${APP[@]}" || status=1
fi
if ((${#UI[@]})); then
  scripts/ci/timed.sh "UI tests (iPhone)" scripts/ci/run_tests.sh "${UI_LIMIT:-40}" \
    build/UITests.xcresult xcodebuild test-without-building "${COMMON[@]}" "${UI[@]}" || status=1
fi
scripts/ci/share_log.sh "$DEST" build/share-iphone.log
exit "$status"
