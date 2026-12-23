#!/usr/bin/env bash
# Runs a command and appends "| step | seconds | exit code |" to build/timings.md, so
# durations and outcomes are reported even when the run fails. Returns the command's
# exit code.
# Usage: scripts/ci/timed.sh "App tests (iPhone)" xcodebuild test ...
set -uo pipefail

STEP="$1"
shift
mkdir -p build
start=$(date +%s)
"$@"
status=$?
echo "| $STEP | $(($(date +%s) - start)) | $status |" >>build/timings.md
exit "$status"
