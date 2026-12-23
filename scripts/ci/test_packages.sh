#!/usr/bin/env bash
# Runs every local package's tests. A failing (or crashing) package does not stop
# the others, so one red result never hides the rest; the exit code is non-zero if
# any package failed. PACKAGE_LIMIT (optional): minutes for each package.
set -uo pipefail

failed=()
run() {
  local name="$1"
  shift
  echo "== $name"
  if ! scripts/ci/limit.sh "${PACKAGE_LIMIT:-15}" "$@"; then failed+=("$name"); fi
}

run Core swift test --package-path Packages/Core
run Persistence swift test --package-path Packages/Persistence
DEST="$(scripts/ci/sim_destination.sh)"
# A simulator that has just started is too busy to launch a test host (SETTLE_MINUTES).
scripts/ci/settle_simulator.sh "$DEST"
run ReaderKit scripts/ci/test_ios_package.sh ReaderKit "$DEST"
run DesignSystem scripts/ci/test_ios_package.sh DesignSystem "$DEST"

if ((${#failed[@]})); then
  echo "error: package tests failed: ${failed[*]}" >&2
  exit 1
fi
