#!/usr/bin/env bash
# Writes build/run-summary.md (and the GitHub job summary when present): commit,
# profile, Xcode, simulators, step durations and test counts. Runs after failures too,
# so a red run still says what ran where.
# With --fail-on-error it exits non-zero when a step recorded by timed.sh failed
# (CI, where test steps continue so that iPad and this summary still run).
set -uo pipefail

mkdir -p build
OUT=build/run-summary.md
{
  echo "## macOS check"
  echo
  echo "- Commit: ${GITHUB_SHA:-${CM_COMMIT:-$(git rev-parse HEAD)}}"
  echo "- Profile: ${PROFILE:-unknown}"
  echo "- Xcode: $(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
  if [ -f build/destinations.txt ]; then
    sed 's/^/- Simulator: /' build/destinations.txt
  fi
  echo
  echo "| Step | Seconds | Exit code |"
  echo "|---|---|---|"
  cat build/timings.md 2>/dev/null || echo "| (no step recorded) | | |"
  echo
  echo "| Result bundle | Result |"
  echo "|---|---|"
  for bundle in build/*.xcresult; do
    [ -d "$bundle" ] || continue
    line=$(xcrun xcresulttool get test-results summary --path "$bundle" --compact 2>/dev/null |
      python3 -c '
import json, sys
s = json.load(sys.stdin)
print("%s: %d tests, %d passed, %d failed, %d skipped" % (s.get("result", "?"),
      s.get("totalTestCount", 0), s.get("passedTests", 0), s.get("failedTests", 0),
      s.get("skippedTests", 0)))' 2>/dev/null) || line="unreadable"
    echo "| $(basename "$bundle") | ${line:-unreadable} |"
  done
  if [ -f build/packages.log ]; then
    echo
    echo "Swift packages (swift test):"
    echo
    grep -E "Test run with [0-9]+ tests|Executed [0-9]+ tests, with" build/packages.log |
      sed 's/^/    /' | sort -u
  fi
} >"$OUT"
cat "$OUT"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$OUT" >>"$GITHUB_STEP_SUMMARY"; fi

if [ "${1:-}" = "--fail-on-error" ] && grep -qE '\| [1-9][0-9]* \|$' build/timings.md 2>/dev/null; then
  echo "error: a step failed (see the table above)" >&2
  exit 1
fi
