#!/usr/bin/env bash
# Takes the store pictures: one run of StorePictureTests for each language, on a simulator
# that speaks it, because the share sheet is written in the language of the device.
# Usage: scripts/ci/store_pictures.sh iPhone|iPad LANGUAGE...
# TEST_RUNNER_HEART_NOTES names the folder build_all.py filled.
set -uo pipefail

family="$1"
shift
mkdir -p build
DEST="$(scripts/ci/sim_destination.sh "$family" 2>>build/destinations.txt)"
udid="${DEST##*id=}"
COMMON=(-project "${PROJECT:-HTMLAIViewer.xcodeproj}" -scheme "${SCHEME:-HTMLAIViewer}"
  -destination "$DEST" -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO)

scripts/ci/timed.sh "Build for testing" xcodebuild build-for-testing "${COMMON[@]}" || exit 1
scripts/ci/timed.sh "Simulator start" scripts/ci/settle_simulator.sh "$DEST"

status=0
for language in "$@"; do
  xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array "$language"
  xcrun simctl spawn "$udid" defaults write -g AppleLocale -string "${language//-/_}"
  xcrun simctl shutdown "$udid"
  SETTLE_MINUTES=3 scripts/ci/timed.sh "Restart in $language" scripts/ci/settle_simulator.sh "$DEST"
  TEST_RUNNER_STORE_LANGUAGES="$language" scripts/ci/timed.sh "Pictures in $language" \
    scripts/ci/run_tests.sh 12 "build/$language.xcresult" \
    xcodebuild test-without-building "${COMMON[@]}" \
    -only-testing:HTMLAIViewerUITests/StorePictureTests || status=1
  mkdir -p "build/attachments/$language"
  xcrun xcresulttool export attachments --path "build/$language.xcresult" \
    --output-path "build/attachments/$language" || true
  rm -rf "build/$language.xcresult"
done
exit "$status"
