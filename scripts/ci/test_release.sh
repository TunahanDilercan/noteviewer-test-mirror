#!/usr/bin/env bash
# The steps of the App Review notes on the Release build (`ReviewPathTests`): optimised, the
# store switched off, no test switches. Every other test runs on the Debug build.
# DEVICE (optional): iPad; default: iPhone. The tests need ENABLE_TESTABILITY to compile;
# it changes no behaviour of the app.
set -uo pipefail

mkdir -p build
DEST="$(scripts/ci/sim_destination.sh ${DEVICE:+"$DEVICE"} 2>>build/destinations.txt)"
COMMON=(-project "${PROJECT:-HTMLAIViewer.xcodeproj}" -scheme "${SCHEME:-HTMLAIViewer}"
  -configuration Release -destination "$DEST" -derivedDataPath build/ReleaseData
  -enableCodeCoverage NO ENABLE_TESTABILITY=YES
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)

scripts/ci/timed.sh "Build for testing (Release)" \
  xcodebuild build-for-testing "${COMMON[@]}" || exit 1
scripts/ci/timed.sh "Simulator start (Release)" scripts/ci/settle_simulator.sh "$DEST"
scripts/ci/timed.sh "Review path (Release)" scripts/ci/run_tests.sh "${UI_LIMIT:-40}" \
  build/ReleaseTests.xcresult xcodebuild test-without-building "${COMMON[@]}" \
  -only-testing:HTMLAIViewerUITests/ReviewPathTests
