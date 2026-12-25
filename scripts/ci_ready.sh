#!/bin/bash
# Starts a simulator and waits until it has come to rest: scripts/ci_ready.sh <device id>
# One that has only just started is busy with itself for minutes on a slow machine, and the system stops every app that
# takes too long to come up meanwhile.
set -uo pipefail
# Waits until the simulator has started, for a quarter of an hour at most (the slowest machines have needed about
# half of that): one that never gets there would hold the job until its time is up. (A job has spent all its time on
# the pictures once and left no log to say where; this is one of the places where that can happen.)
started() {
  xcrun simctl bootstatus "$1" -b > /dev/null 2>&1 &
  local WAITING=$! GUARD CAME
  ( sleep "${STARTS_WITHIN:-900}"; kill $WAITING 2>/dev/null ) > /dev/null 2>&1 &
  GUARD=$!
  wait $WAITING; CAME=$?
  pkill -P $GUARD 2>/dev/null; kill $GUARD 2>/dev/null; wait $GUARD 2>/dev/null
  return $CAME
}
xcrun simctl boot "$1" 2>/dev/null || true
if ! started "$1"; then
  echo "the simulator had not started after $SECONDS s; shut down and started once more"
  xcrun simctl shutdown "$1" > /dev/null 2>&1 || true
  xcrun simctl boot "$1" 2>/dev/null || true
  started "$1" || echo "::warning::the simulator did not start the second time either"
fi
CALM=0
for _ in $(seq 45); do
  IDLE=$(top -l 2 -n 0 -s 3 | awk '/CPU usage/ { for (i = 2; i <= NF; i++) if ($i ~ /^idle/) v = $(i - 1) } END { print int(v) }')
  if [ "${IDLE:-0}" -ge 45 ]; then CALM=$((CALM + 1)); else CALM=0; fi
  [ $CALM -ge 2 ] && break
done
echo "simulator ready after $SECONDS s, machine ${IDLE:-?}% idle"
