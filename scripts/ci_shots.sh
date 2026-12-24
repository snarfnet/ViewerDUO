#!/bin/bash
# Takes screenshots of the simulator build for one kind of device (iphone / ipad / duo).
# Usage: scripts/ci_shots.sh <kind> <path to .app> <target> [<target> ...]
# A small preview of every picture is also printed into the log, between "IMG-BEGIN name" and "IMG-END",
# so the screens can be reviewed from the log alone.
set -uo pipefail
KIND=$1; APP=$2; shift 2
BUNDLE=com.tokyonasu.ViewerDUO
mkdir -p shots

DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
kind = sys.argv[1]
devices = [d for ds in json.load(sys.stdin)["devices"].values() for d in ds if d.get("isAvailable")]
def match(name):
    if kind == "duo": return "Duo" in name
    if kind == "ipad": return name.startswith("iPad Pro 13")
    return name.startswith("iPhone") and name.endswith("Pro") and "Duo" not in name
found = [d for d in devices if match(d["name"])]
print(found[-1]["udid"] if found else "")
sys.stderr.write((found[-1]["name"] if found else "none") + "\n")' "$KIND")
[ -z "$DEVICE" ] && { echo "no simulator for $KIND"; exit 1; }

xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$DEVICE" "$APP" || exit 1

preview() {
  local file=$1 name=$2
  sips -Z 900 -s format jpeg -s formatOptions 50 "$file" --out /tmp/preview.jpg >/dev/null 2>&1 || return
  echo "IMG-BEGIN $name"
  base64 -b 1000 -i /tmp/preview.jpg
  echo "IMG-END"
}

FIRST=1
MISSING=0
for SHOT in "$@"; do
  xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
  xcrun simctl launch "$DEVICE" $BUNDLE -AppleLanguages "(${SHOT_LANG:-ja})" -AppleLocale "${SHOT_LOCALE:-ja_JP}" -screenshot "$SHOT" || true
  if [ $FIRST = 1 ]; then sleep 14; FIRST=0; else sleep "${SHOT_WAIT:-7}"; fi
  # A crash on launch leaves the Home screen behind; say so instead of passing with a wrong picture.
  if ! xcrun simctl spawn "$DEVICE" launchctl list 2>/dev/null | grep -q "$BUNDLE"; then
    echo "::error::$SHOT on $KIND: the app is not running"
    MISSING=1
    # Crash reports land on the host a moment later; the first lines name the reason.
    sleep 3
    for R in $(ls -t ~/Library/Logs/DiagnosticReports/ViewerDUO*.ips 2>/dev/null | head -1); do head -c 6000 "$R"; echo; done
  fi
  if [ "$KIND" = duo ]; then
    xcrun simctl io "$DEVICE" screenshot --display=3 "shots/${SHOT}_inner.png" && preview "shots/${SHOT}_inner.png" "${KIND}_${SHOT}_inner"
    if [ "$SHOT" = library ]; then
      xcrun simctl io "$DEVICE" screenshot --display=1 "shots/${SHOT}_outer.png" && preview "shots/${SHOT}_outer.png" "${KIND}_${SHOT}_outer"
    fi
  else
    xcrun simctl io "$DEVICE" screenshot "shots/$SHOT.png" && preview "shots/$SHOT.png" "${KIND}_$SHOT"
  fi
done
ls -la shots
exit $MISSING
