#!/usr/bin/env bash
# Runs an xcodebuild test command with a time limit. When xcodebuild itself crashes (not a
# failed test, not the time limit) there are no results at all, so it is run once more.
# Usage: scripts/ci/run_tests.sh MINUTES build/UITests.xcresult xcodebuild ...
set -uo pipefail

minutes="$1"
bundle="$2"
shift 2
scripts/ci/limit.sh "$minutes" "$@" -resultBundlePath "$bundle"
status=$?
if ((status > 128 && status != 142)); then
  echo "warning: xcodebuild crashed ($status), running the tests again" >&2
  rm -rf "$bundle"
  scripts/ci/limit.sh "$minutes" "$@" -resultBundlePath "$bundle"
  status=$?
fi
exit "$status"
