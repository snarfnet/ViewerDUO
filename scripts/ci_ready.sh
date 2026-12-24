#!/bin/bash
# Starts a simulator and waits until it has come to rest: scripts/ci_ready.sh <device id>
# One that has only just started is busy with itself for minutes on a slow machine, and the system stops every app that
# takes too long to come up meanwhile.
set -uo pipefail
xcrun simctl boot "$1" 2>/dev/null || true
xcrun simctl bootstatus "$1" -b > /dev/null
CALM=0
for _ in $(seq 45); do
  IDLE=$(top -l 2 -n 0 -s 3 | awk '/CPU usage/ { for (i = 2; i <= NF; i++) if ($i ~ /^idle/) v = $(i - 1) } END { print int(v) }')
  if [ "${IDLE:-0}" -ge 45 ]; then CALM=$((CALM + 1)); else CALM=0; fi
  [ $CALM -ge 2 ] && break
done
echo "simulator ready after $SECONDS s, machine ${IDLE:-?}% idle"
