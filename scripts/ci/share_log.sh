#!/usr/bin/env bash
# Keeps what the system said about the share extension: its screen is a process of its own,
# so nothing of it is in the test log.
# Usage: scripts/ci/share_log.sh DESTINATION OUTPUT_FILE
set -uo pipefail

udid="${1##*id=}"
scripts/ci/limit.sh 3 xcrun simctl spawn "$udid" log show --last 60m --style compact \
  --predicate 'process == "ShareExtension" OR (category == "Share" AND eventMessage CONTAINS " by ")' \
  2>/dev/null | grep -Ei " E | F |error|deni|sandbox|itemprovider|by (data|file|item)" | tail -n 1500 >"$2"
exit 0
