#!/bin/bash
# Takes screenshots of the simulator build for one kind of device (iphone / ipad / duo).
# Usage: scripts/ci_shots.sh <kind> <path to .app> <list>
# Every line of the list names a picture, followed by launch arguments if it needs any. Without "-screenshot" the name is
# also the screen to show; without "-AppleLanguages" the app runs in Japanese. "@hinge 110" folds iPhone Duo.
# A small preview of every picture is also printed into the log, between "IMG-BEGIN name" and "IMG-END",
# so the screens can be reviewed from the log alone.
set -uo pipefail
KIND=$1; APP=$2; LIST=$3
BUNDLE=com.tokyonasu.ViewerDUO
OUT=shots/$KIND
mkdir -p "$OUT"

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
xcrun simctl bootstatus "$DEVICE" -b > /dev/null
xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$DEVICE" "$APP" || exit 1

HINGE=
if [ "$KIND" = duo ]; then
  # The entitlement SpringBoard asks for goes where Xcode puts those of simulator builds.
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict><key>com.apple.springboard.sbdisplay.service</key><true/></dict></plist>\n' > /tmp/hinge.plist
  xcrun --sdk iphonesimulator clang -fobjc-arc -arch "$(uname -m)" -mios-simulator-version-min=27.1 -framework Foundation \
    -Wl,-sectcreate,__TEXT,__entitlements,/tmp/hinge.plist scripts/duo_hinge.m -o /tmp/duo_hinge \
    && codesign -s - -f /tmp/duo_hinge && HINGE=/tmp/duo_hinge
fi

preview() {
  local file=$1 name=$2
  sips -Z 1100 -s format jpeg -s formatOptions 50 "$file" --out /tmp/preview.jpg >/dev/null 2>&1 || return
  echo "IMG-BEGIN $name"
  base64 -b 1000 -i /tmp/preview.jpg
  echo "IMG-END"
}

# Photographs one display of iPhone Duo and drops the picture if that display is off.
duo_display() {
  local file="$OUT/$1_$3.png"
  xcrun simctl io "$DEVICE" screenshot --display="$2" "$file" >/dev/null 2>&1 || return
  if [ "$(stat -f %z "$file")" -lt 150000 ]; then rm "$file"; else preview "$file" "${KIND}_$1_$3"; fi
}

# Intel machines take longer to bring a screen up.
if [ "$(uname -m)" = arm64 ]; then PAUSE=7; else PAUSE=11; fi
FIRST=1
MISSING=0
while read -r SHOT ARGS <&3; do
  case "$SHOT" in
    ''|\#*) continue ;;
    @hinge)
      if [ -n "$HINGE" ]; then
        xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
        xcrun simctl spawn "$DEVICE" "$HINGE" $ARGS || echo "::warning::the hinge did not move"
        sleep 2
      fi
      continue ;;
  esac
  set -- $ARGS
  case " $ARGS " in *" -screenshot "*) ;; *) set -- -screenshot "$SHOT" "$@" ;; esac
  case " $ARGS " in *" -AppleLanguages "*) ;; *) set -- -AppleLanguages "(ja)" -AppleLocale ja_JP "$@" ;; esac
  xcrun simctl terminate "$DEVICE" $BUNDLE >/dev/null 2>&1 || true
  xcrun simctl launch "$DEVICE" $BUNDLE "$@" || true
  if [ $FIRST = 1 ]; then sleep 20; FIRST=0; else sleep "$PAUSE"; fi
  # A crash on launch leaves the Home screen behind; say so instead of passing with a wrong picture.
  # (Not piped into grep -q: that hangs up early, and pipefail would take the broken pipe for a missing app.)
  RUNNING=$(xcrun simctl spawn "$DEVICE" launchctl list 2>/dev/null)
  if [ "${RUNNING/$BUNDLE/}" = "$RUNNING" ]; then
    echo "::error::$SHOT on $KIND: the app is not running"
    MISSING=1
    # Crash reports land on the host a moment later; the first lines name the reason.
    sleep 5
    for R in $(ls -t ~/Library/Logs/DiagnosticReports/ViewerDUO*.ips 2>/dev/null | head -1); do head -c 6000 "$R"; echo; done
  fi
  if [ "$KIND" = duo ]; then
    duo_display "$SHOT" 3 inner
    duo_display "$SHOT" 1 outer
  else
    xcrun simctl io "$DEVICE" screenshot "$OUT/$SHOT.png" >/dev/null 2>&1 && preview "$OUT/$SHOT.png" "${KIND}_$SHOT"
  fi
done 3< "$LIST"
ls -la "$OUT"
xcrun simctl shutdown "$DEVICE" || true
exit $MISSING
