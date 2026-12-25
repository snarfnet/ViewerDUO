#!/bin/bash
# Run inside the emulator by .github/workflows/android.yml: installs the app that was just built and then either takes
# pictures of its screens ("pictures") or uses it as a reader would ("walk", walk.py); with neither word, both. A small
# copy of every picture is printed into the log, between "IMG-BEGIN name" and "IMG-END", as the iPhone app's scripts
# do it. Nothing here leaves the machine.
#
# The walk writes how it went into android-shots/walk.result: "ok", "failed" (something in the app is not as it should
# be) or "gone" (the emulator stopped answering: nothing is known about the app, and the walk has to be done again).
# "walk again" is that second walk; an emulator that stops under it as well is an error.
set -u
WHAT="${1:-all}"
AGAIN="${2:-}"
APP=com.tokyonasu.viewerduo
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=android-shots
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT"
# Nothing asked of the telephone here takes a minute, and nothing may wait for ever for one that has stopped answering.
ADB="$(command -v adb)"
adb() { timeout 60 "$ADB" "$@"; }

adb install -r "$APK" || { echo "::error::The app could not be installed"; exit 1; }
# The first time an app fills the screen the system explains how to leave it: not in our pictures.
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put system screen_off_timeout 1800000
adb shell input keyevent 82
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1
adb logcat -c

# start <extras...>: the app from cold, showing what the extras ask for.
start() {
  adb shell am force-stop $APP
  # Waits until the first screen is drawn, but not for ever: a start that does not come must not stop everything.
  timeout 45 "$ADB" shell am start -W -n $APP/.MainActivity "$@" > /dev/null || echo "::warning::The app did not come within 45 s: $*"
}
# snap <name> <seconds to wait first>
snap() {
  sleep "$2"
  adb exec-out screencap -p > "$OUT/$1.png"
}
# A new reader's telephone, with nothing of the app left on it. The app is put away first and each step is given a
# moment: with its data taken from under it while it is in front, and started again in the same breath, a start has
# twice stayed behind the picture the system shows while an app comes up.
fresh() {
  adb shell input keyevent KEYCODE_HOME
  sleep 1
  adb shell am force-stop $APP
  sleep 1
  adb shell pm clear $APP > /dev/null
  sleep 3
}

pictures() {
  fresh
  start --es lang ja --es shot shelf;                              snap 01_shelf_ja 7
  start --es lang ja --es shot reader --es book story;             snap 02_title_ja 9
  start --es lang ja --es shot reader --es book story --ei page 3; snap 03_columns_ja 8
  start --es lang ja --es shot curl --es book story --ei page 3;   snap 04_curl_ja 8
  start --es lang ja --es shot hand --es book story --ei page 3;   snap 05_hand_ja 8
  start --es lang ja --es shot reader --es book guide --ei page 2; snap 06_guide_ja 8
  start --es lang ja --es shot controls --es book guide --ei page 2; snap 07_controls_ja 8
  start --es lang ja --es shot auto --es book guide --ei page 2;   snap 08_auto_ja 8
  start --es lang ja --es shot look --es book guide --ei page 2;   snap 09_look_ja 8
  start --es lang ja --es shot running --es book guide --ei page 2; snap 10_running_ja 8

  # Held sideways the screen is wide enough for two pages.
  adb shell settings put system accelerometer_rotation 0
  adb shell settings put system user_rotation 1
  sleep 3
  start --es lang ja --es shot reader --es book story --ei page 4; snap 11_spread_ja 9
  start --es lang ja --es shot hand --es book story --ei page 4;   snap 12_spread_hand_ja 8
  start --es lang ja --es shot curl --es book guide --ei page 2;   snap 13_spread_curl_ja 8
  adb shell settings put system user_rotation 0
  sleep 3

  # The same in English, on a new shelf.
  fresh
  start --es lang en --es shot shelf;                              snap 14_shelf_en 7
  start --es lang en --es shot reader --es book story --ei page 2; snap 15_story_en 9
  start --es lang en --es shot hand --es book story --ei page 2;   snap 16_hand_en 8
  start --es lang en --es shot auto --es book guide --ei page 2;   snap 17_auto_en 8
  start --es lang en --es shot look --es book guide --ei page 2;   snap 18_look_en 8

  python3 "$HERE/print_shots.py" "$OUT" 0
  python3 "$HERE/print_shots.py" "$OUT" 1
  # A picture that was not taken is an empty file, and a run without its pictures has shown nothing.
  taken=$(find "$OUT" -maxdepth 1 -name "[01]*.png" -size +10k | wc -l)
  if [ "$taken" -ne 18 ]; then
    echo "::error::$taken of 18 pictures were taken (the telephone: $(timeout 20 "$ADB" get-state 2>&1 | head -n 1))"
    exit 1
  fi
}

# How the emulator and the machine it runs on are doing, written down every ten seconds: an emulator has twice gone
# away in the middle of a walk without a word.
watch_machine() {
  while true; do
    pid=$(pgrep -f qemu-system | head -n 1)
    if [ -n "$pid" ]; then
      emulator="$(awk '/VmRSS/ {printf "%d MB", $2 / 1024}' /proc/$pid/status 2> /dev/null)"
    else
      emulator="gone"
    fi
    echo "$(date -u +%T)  emulator: ${emulator:-?}  machine: $(awk '/MemAvailable/ {printf "%d MB free", $2 / 1024}' /proc/meminfo), load $(cut -d' ' -f1 /proc/loadavg)"
    sleep 10
  done
}

# As a reader: open a book, turn a page, let the pages turn themselves, with the hand and without, hand books over
# from another app and take one down again.
walk() {
  # Pictures of a walk that was broken off are kept, but not among those of the walk that counts.
  if [ -n "$AGAIN" ]; then
    mkdir -p "$OUT/first-walk"
    mv "$OUT"/walk_* "$OUT/first-walk/" 2> /dev/null
  fi
  rm -f "$OUT/walk.result"
  fresh
  # What the telephone says is written down here as it says it: if it stops answering, its last words are still known.
  SAID="$(mktemp)"
  HOW="$(mktemp)"
  adb logcat -c
  "$ADB" logcat -v time > "$SAID" 2>&1 &
  listener=$!
  watch_machine > "$HOW" 2>&1 &
  watcher=$!
  python3 "$HERE/walk.py" "$OUT"
  walked=$?
  kill $listener $watcher 2> /dev/null

  python3 "$HERE/print_shots.py" "$OUT" walk_
  # Nothing below may wait for a telephone that is gone: a walk that ended that way once held the whole run for 18 minutes.
  telephone="$(timeout 20 "$ADB" get-state 2>&1 | head -n 1)"
  echo "---- the telephone: $telephone; the emulator: $(pgrep -f qemu-system > /dev/null && echo running || echo gone) ----"
  echo "---- the emulator's memory and the machine's, once a minute ----"
  awk 'NR % 6 == 1' "$HOW"
  echo "---- what the app wrote to the log, and how long each start took ----"
  grep -E " (V|D|I|W|E)/ViewerDUO|E/AndroidRuntime" "$SAID" | tail -n 120
  grep -E "Displayed $APP|ANR in $APP|Process $APP .*has died" "$SAID" | sed -E 's/^[0-9-]+ //' | tail -n 80

  how=failed
  if [ $walked -eq 0 ]; then how=ok; fi
  if [ $walked -eq 2 ] || { [ $walked -ne 0 ] && [ "$telephone" != "device" ]; }; then how=gone; fi
  echo $how > "$OUT/walk.result"
  if [ $how != ok ]; then
    echo "---- the last the telephone said ----"
    grep -vE "WindowManagerShell: +(Checking filter|try handler|Delegate animation)|SearchTargetUtil" "$SAID" | tail -n 160 | cut -c1-260
  fi
  if [ $how = gone ]; then
    echo "---- the emulator's memory and the machine's in its last minutes ----"
    tail -n 30 "$HOW"
    echo "---- what the machine's own log says about it ----"
    sudo -n dmesg -T 2> /dev/null | grep -iE "out of memory|oom-kill|killed process|segfault|general protection|traps:|kvm|qemu" | tail -n 25
    if [ -n "$AGAIN" ]; then
      echo "::error::The emulator stopped answering during the second walk as well"
    else
      echo "::warning::The emulator stopped answering during the walk. That says nothing about the app; the walk is done again in a new emulator."
    fi
    exit 3
  fi
  if [ $how = failed ]; then
    echo "::error::The walk through the app failed"
    exit 1
  fi
}

case "$WHAT" in
  pictures) pictures ;;
  walk) walk ;;
  *) pictures; walk ;;
esac
