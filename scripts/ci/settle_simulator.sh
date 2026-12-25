#!/usr/bin/env bash
# Starts a simulator and waits until the machine has recovered from it. After its first
# start iOS indexes and updates for minutes; on a small runner the load average passed
# 700, launching the app timed out and xcodebuild itself crashed.
# Usage: scripts/ci/settle_simulator.sh "$DEST"
# SETTLE_MINUTES (optional): longest wait after the start. Default 0: does nothing, for
# machines whose minutes are paid.
set -uo pipefail

minutes="${SETTLE_MINUTES:-0}"
((minutes > 0)) || exit 0
udid="${1##*id=}"

xcrun simctl boot "$udid" 2>/dev/null
scripts/ci/limit.sh 12 xcrun simctl bootstatus "$udid" >/dev/null || exit 0
# CLEAN_STATUS_BAR=1: the same time, full battery and signal on every picture.
if [[ "${CLEAN_STATUS_BAR:-0}" == 1 ]]; then
  xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
fi
limit="${SETTLE_LOAD:-40}"
end=$((SECONDS + 60 * minutes))
calm=0
# The load rises only after the start is reported, so one low reading is not enough.
while ((SECONDS < end && calm < 4)); do
  load="$(sysctl -n vm.loadavg | awk '{print int($2)}')"
  if ((load < limit)); then calm=$((calm + 1)); else calm=0; fi
  sleep 15
done
echo "simulator settled: load ${load:-?} after $SECONDS s"
exit 0
