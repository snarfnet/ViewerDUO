#!/bin/bash
# Run inside the emulator by .github/workflows/android.yml: installs the app that was just built, takes pictures of its
# screens, then uses it as a reader would (walk.py). A small copy of every picture is printed into the log, between
# "IMG-BEGIN name" and "IMG-END", as the iPhone app's scripts do it. Nothing here leaves the machine.
set -u
APP=com.tokyonasu.viewerduo
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=android-shots
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT"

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
  timeout 45 adb shell am start -W -n $APP/.MainActivity "$@" > /dev/null || echo "::warning::The app did not come within 45 s: $*"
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

# Now as a reader: open a book, turn a page, let the pages turn themselves, with the hand and without.
fresh
# What the telephone says is written down here as it says it: if it stops answering, its last words are still known.
SAID="$(mktemp)"
adb logcat -c
adb logcat -v time > "$SAID" 2>&1 &
listener=$!
python3 "$HERE/walk.py" "$OUT"
walked=$?
kill $listener 2> /dev/null

python3 "$HERE/print_shots.py" "$OUT"
# Nothing below may wait for a telephone that is gone: a walk that ended that way once held the whole run for 18 minutes.
echo "---- the telephone: $(timeout 20 adb get-state 2>&1 | head -n 1); the emulator: $(pgrep -f qemu-system > /dev/null && echo running || echo gone) ----"
echo "---- what the app wrote to the log, and how long each start took ----"
grep -E " (V|D|I|W|E)/ViewerDUO|E/AndroidRuntime" "$SAID" | tail -n 120
grep -E "Displayed $APP|ANR in $APP|Process $APP .*has died" "$SAID" | sed -E 's/^[0-9-]+ //' | tail -n 80
if [ $walked -ne 0 ]; then
  echo "---- the last the telephone said ----"
  grep -vE "WindowManagerShell: +(Checking filter|try handler|Delegate animation)" "$SAID" | tail -n 220 | cut -c1-260
  echo "::error::The walk through the app failed"
fi
exit $walked
