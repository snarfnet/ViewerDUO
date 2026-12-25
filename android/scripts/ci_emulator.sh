#!/bin/bash
# Run inside the emulator by .github/workflows/android.yml: installs the app that was just built, takes pictures of
# its screens and then uses it as a reader would (walk.py), part by part. A small copy of every picture is printed
# into the log, between "IMG-BEGIN name" and "IMG-END", as the iPhone app's scripts do it. Nothing here leaves the
# machine.
#
# usage: ci_emulator.sh [pictures] [start] [reading] [files] [control]     (nothing: the first four, in this order)
#
# No emulator is trusted to live. On these machines the emulator itself, with the whole telephone in it, has fallen
# over in the middle of a walk again and again, without a word (what is known of that stands at Smoothing in
# CurlRenderer.kt; the part 'control' is there to look into it). So the pictures are taken in the emulator the
# workflow started, and every part of the walk begins with that one sent home and a new one started: the same
# telephone, with the app still on it. If an emulator stops answering all the same, that says nothing about the app:
# what it was doing and what the machine kept of it are written down, and the part is done once more in a new one. A
# part during which that happens twice is an error; so is a part in which the app does not do what it should.
set -u
APP=com.tokyonasu.viewerduo
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=android-shots
HERE="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
AVDS="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
export ANDROID_AVD_HOME="$AVDS"
OPTIONS="${EMULATOR_OPTIONS:--no-snapshot-save -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -camera-back none}"
PARTS="${*:-pictures start reading files}"
mkdir -p "$OUT"
# Nothing asked of the telephone here takes a minute, and nothing may wait for ever for one that has stopped answering.
ADB="$(command -v adb)"
adb() { timeout 60 "$ADB" "$@"; }

born=1          # emulators so far; the first is the workflow's
EMULATOR_SAID=  # where an emulator started here writes what it has to say (the first one writes into the log itself)
wrong=0         # parts in which the app did not do what it should
lost=0          # parts that could not be done because the emulator stopped answering twice
examined=0      # emulators that fell over and were looked into

telephone() { timeout 20 "$ADB" get-state 2>&1 | head -n 1; }
emulator_runs() { pgrep -f qemu-system > /dev/null; }

# Sends the emulator home and starts a new one with the same telephone in it.
new_emulator() {
  timeout 20 "$ADB" shell sync > /dev/null 2>&1
  timeout 20 "$ADB" emu kill > /dev/null 2>&1
  for _ in $(seq 40); do emulator_runs || break; sleep 1; done
  if emulator_runs; then pkill -9 -f qemu-system; sleep 2; fi
  # An emulator that fell over leaves its locks behind, and the next one would take the telephone for one in use.
  rm -rf "$AVDS"/test.avd/*.lock
  born=$((born + 1))
  EMULATOR_SAID="$OUT/emulator-$born.txt"
  # shellcheck disable=SC2086
  nohup "$SDK/emulator/emulator" -port 5554 -avd test $OPTIONS > "$EMULATOR_SAID" 2>&1 &
  local began
  began=$(date +%s)
  timeout 120 "$ADB" wait-for-device
  until [ "$(timeout 10 "$ADB" shell getprop sys.boot_completed 2> /dev/null | tr -d '\r')" = "1" ]; do
    if [ $(($(date +%s) - began)) -gt 240 ]; then
      echo "---- a new emulator (number $born) did not come up within four minutes; the last it said ----"
      tail -n 40 "$EMULATOR_SAID" | cut -c1-300
      return 1
    fi
    sleep 2
  done
  adb shell input keyevent 82
  echo "---- a new emulator (number $born) was there after $(($(date +%s) - began)) s ----"
}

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

# How the emulator and the machine it runs on are doing, and the telephone inside it, written down every ten seconds.
watch_machine() {
  while true; do
    pid=$(pgrep -f qemu-system | head -n 1)
    if [ -n "$pid" ] && [ -r "/proc/$pid/status" ]; then
      # Where its programs lie in its memory: needed to read what is left of it, should it fall over.
      cp "/proc/$pid/maps" "$MAPS.new" 2> /dev/null && [ -s "$MAPS.new" ] && mv "$MAPS.new" "$MAPS"
      emulator="$(awk '/^VmRSS|^RssAnon|^RssShmem/ {printf "%s %d MB  ", $1, $2 / 1024} /^Threads/ {printf "threads %d  ", $2}' "/proc/$pid/status" 2> /dev/null)maps $(wc -l < "/proc/$pid/maps" 2> /dev/null)"
    else
      emulator="gone"
    fi
    inside="$(timeout 5 "$ADB" shell "grep -E 'MemFree|MemAvailable' /proc/meminfo; cut -d' ' -f1 /proc/loadavg" 2> /dev/null | awk '/Mem/ {printf "%s %d MB  ", $1, $2 / 1024} !/Mem/ {printf "load %s", $1}')"
    echo "$(date -u +%T)  emulator: ${emulator:-?}  machine: $(awk '/MemAvailable/ {printf "%d MB free", $2 / 1024}' /proc/meminfo), load $(cut -d' ' -f1 /proc/loadavg)  telephone: ${inside:-no answer}"
    sleep 10
  done
}

# What the telephone and its kernel say is written down as they say it: if the emulator stops answering, their last
# words are still known. (A listener loses the telephone when the walk asks it for root, and finds it again.)
listen() {
  SAID="$(mktemp)"
  KERNEL="$(mktemp)"
  HOW="$(mktemp)"
  HUSH="$(mktemp -u)"
  MARK="$(mktemp)"
  MAPS="$(mktemp)"
  adb logcat -c
  (while [ ! -e "$HUSH" ]; do "$ADB" logcat -v time >> "$SAID" 2>&1; sleep 2; done) &
  (while [ ! -e "$HUSH" ]; do "$ADB" logcat -b kernel -v time >> "$KERNEL" 2>&1; sleep 2; done) &
  watch_machine > "$HOW" 2>&1 &
  watcher=$!
}
hush() {
  touch "$HUSH"
  kill "$watcher" 2> /dev/null
  pkill -f "adb logcat" 2> /dev/null
}

# Everything that may say why an emulator went away.
last_words() {
  echo "---- the emulator's memory, the machine's and the telephone's in the last minutes ----"
  tail -n 30 "$HOW"
  if [ -n "$EMULATOR_SAID" ]; then
    echo "---- the last the emulator itself said ----"
    tail -n 30 "$EMULATOR_SAID" | cut -c1-300
  fi
  echo "---- the last the telephone said ----"
  awk '!seen[$0]++' "$SAID" | grep -vE "WindowManagerShell: +(Checking filter|try handler|Delegate animation)|SearchTargetUtil" | tail -n 120 | cut -c1-260
  echo "---- and its kernel ----"
  awk '!seen[$0]++' "$KERNEL" | tail -n 40 | cut -c1-260
  echo "---- the machine's own log ----"
  sudo -n dmesg -T 2> /dev/null | tail -n 12 | cut -c1-260
  sudo -n journalctl --since "-6min" --no-pager -o short 2> /dev/null | grep -viE "sudo|pam_unix|session (opened|closed)|systemd\[[0-9]+\]: (Started|Finished)" | tail -n 25 | cut -c1-260
  echo "cores go to: $(cat /proc/sys/kernel/core_pattern 2> /dev/null)"
  ls -la /var/crash 2> /dev/null | tail -n 4
  echo "---- what the emulator left behind ----"
  find /tmp/android-runner /tmp/android-"$(id -un)" "$HOME/.android" -maxdepth 4 -type f -newer "$MARK" \
    \( -name "*.dmp" -o -path "*crash*" \) 2> /dev/null | head -n 12 | while read -r left; do
    ls -la "$left"
    case "$left" in *.dmp) python3 "$HERE/minidump.py" "$left" ;; esac
  done
  post_mortem
}

# What the machine kept of an emulator that fell over: what struck it, where it stood then and what it was in the
# middle of. Its memory is some gigabytes: it is looked into for the first two that fall in a run, and kept for none.
post_mortem() {
  local core=/var/tmp/fallen.core exe room
  # The machine writes that memory down before it says anything about it; that takes half a minute.
  for _ in $(seq 45); do pgrep -f systemd-coredump > /dev/null || break; sleep 2; done
  echo "---- what the machine kept of what fell over ----"
  sudo -n coredumpctl --no-pager -1 info 2> /dev/null | grep -vE "^ +Module " | head -n 30 | cut -c1-220
  examined=$((examined + 1))
  if [ $examined -le 2 ]; then
    exe="$(sudo -n coredumpctl --no-pager -1 info 2> /dev/null | awk '$1 == "Executable:" {print $2; exit}')"
    room=$(df -BG --output=avail /var/tmp 2> /dev/null | tail -n 1 | tr -dc 0-9)
    command -v gdb > /dev/null || { sudo -n apt-get update -qq; sudo -n apt-get install -y -qq gdb; } > /dev/null 2>&1
    if [ -n "$exe" ] && [ "${room:-0}" -ge 12 ] && command -v gdb > /dev/null \
      && sudo -n timeout 300 coredumpctl --no-pager -1 dump --output="$core" > /dev/null 2>&1; then
      sudo -n chmod a+r "$core"
      timeout 300 gdb -q -batch -nx -iex "set debuginfod enabled off" -iex "set pagination off" -iex "set width 0" "$exe" "$core" \
        -ex "echo ==== struck by\n" -ex "p \$_siginfo.si_signo" -ex "p \$_siginfo.si_code" -ex "p/x \$_siginfo._sifields._sigfault.si_addr" \
        -ex "echo ==== where it stood\n" -ex "info registers rip rsp rbp rax rbx rcx rdx rsi rdi r8 r9 r12 r13 r14 r15" -ex "x/6i \$pc" \
        -ex "echo ==== how it had come there, as the debugger sees it\n" -ex "bt 30" \
        -ex "echo ==== its stack\n" -ex "x/160gx \$sp" 2>&1 \
        | grep -vE "^\[New LWP|^warning: |^Reading symbols|^\(No debugging symbols|^Missing separate|^Try: |^Download failed|^\[Thread debugging|^Using host libthread" \
        | cut -c1-230 > "$OUT/fallen-$examined.txt"
      sed '/^==== its stack/,$d' "$OUT/fallen-$examined.txt" | head -n 90
      echo "==== where that is, and what lies on its stack that is a place in a program"
      python3 "$HERE/stack_places.py" "$MAPS" < "$OUT/fallen-$examined.txt" | head -n 80
    else
      echo "(not looked into: its program '$exe', ${room:-?} GB of room, a debugger: $(command -v gdb || echo none))"
    fi
    sudo -n rm -f "$core"
  fi
  sudo -n find /var/lib/systemd/coredump -type f -delete 2> /dev/null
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

  # A closer look at a page: the letters are printed anew for it.
  start --es lang ja --es shot zoom --es book story --ei page 3;   snap 19_zoom_ja 9
}

# The pictures, taken once more in a new emulator if the first one did not live to take them all.
take_pictures() {
  local taken=0
  for attempt in 1 2; do
    if [ $attempt -eq 2 ]; then
      echo "::warning::The emulator stopped answering while the pictures were taken; they are taken again in a new one."
      new_emulator || break
    fi
    listen
    pictures
    hush
    # A picture that was not taken is an empty file, and a run without its pictures has shown nothing.
    taken=$(find "$OUT" -maxdepth 1 -name "[01]*.png" -size +10k | wc -l)
    if [ "$taken" -eq 19 ]; then break; fi
    echo "---- $taken of 19 pictures were taken; the telephone: $(telephone); the emulator: $(emulator_runs && echo running || echo gone) ----"
    if [ "$(telephone)" = "device" ]; then break; fi
    last_words
  done
  awk 'NR % 6 == 1' "$HOW"
  echo "---- how the app says its pages were drawn ----"
  awk '!seen[$0]++' "$SAID" | grep -E " I/ViewerDUO" | sed -E 's/^[0-9-]+ [0-9:.]+ //; s/\( *[0-9]+\)//' | sort | uniq -c | head -n 8 | cut -c1-260
  python3 "$HERE/print_shots.py" "$OUT" 0
  python3 "$HERE/print_shots.py" "$OUT" 1
  if [ "$taken" -ne 19 ]; then
    echo "::error::$taken of 19 pictures were taken"
    wrong=$((wrong + 1))
  fi
}

# One part of the walk (walk.py), in a new emulator.
walk() {
  local part=$1 how=gone walked state
  for attempt in 1 2; do
    if ! new_emulator; then continue; fi
    listen
    python3 "$HERE/walk.py" "$OUT" "$part"
    walked=$?
    hush
    state="$(telephone)"
    python3 "$HERE/print_shots.py" "$OUT" walk_ "$MARK"
    echo "---- $part: the telephone: $state; the emulator: $(emulator_runs && echo running || echo gone) ----"
    echo "---- the emulator's memory, the machine's and the telephone's, once a minute ----"
    awk 'NR % 6 == 1' "$HOW"
    echo "---- what the app wrote to the log, and how long each start took ----"
    awk '!seen[$0]++' "$SAID" | grep -E " (V|D|I|W|E)/ViewerDUO|E/AndroidRuntime" | tail -n 120
    awk '!seen[$0]++' "$SAID" | grep -E "Displayed $APP|ANR in |Process $APP .*has died" | sed -E 's/^[0-9-]+ //' | tail -n 80

    how=failed
    if [ $walked -eq 0 ]; then how=ok; fi
    if [ $walked -eq 2 ] || { [ $walked -ne 0 ] && [ "$state" != "device" ]; }; then how=gone; fi
    if [ $how != gone ]; then
      if [ $how = failed ]; then
        echo "---- the last the telephone said ----"
        awk '!seen[$0]++' "$SAID" | grep -vE "WindowManagerShell: +(Checking filter|try handler|Delegate animation)|SearchTargetUtil" | tail -n 160 | cut -c1-260
      fi
      break
    fi
    last_words
    if [ $attempt -eq 1 ]; then
      echo "::warning::The emulator stopped answering during the part '$part' of the walk. That says nothing about the app; the part is walked again in a new emulator."
      # Pictures of a part that was broken off are kept, but not among those of the walk that counts.
      mkdir -p "$OUT/broken-off"
      find "$OUT" -maxdepth 1 -name "walk_*.png" -newer "$MARK" -exec mv {} "$OUT/broken-off/" \;
    fi
  done
  echo "$part: $how" >> "$OUT/walk.result"
  case $how in
    failed) echo "::error::The part '$part' of the walk through the app failed"; wrong=$((wrong + 1)) ;;
    gone) echo "::error::The emulator stopped answering twice during the part '$part' of the walk"; lost=$((lost + 1)) ;;
  esac
}

# A look into what the emulator falls over from (see Smoothing in CurlRenderer.kt): the books of the part 'files' once
# more, in a new emulator, with the pages' edges smoothed as they are on a telephone. What happens is written down
# and counts for nothing, neither for the run nor against it.
control() {
  local walked state
  if ! new_emulator; then
    echo "---- control: no emulator came ----"
    return
  fi
  mkdir -p "$OUT/control"
  listen
  WALK_SMOOTH=on python3 "$HERE/walk.py" "$OUT/control" files
  walked=$?
  hush
  state="$(telephone)"
  awk '!seen[$0]++' "$SAID" | grep -E " (V|D|I|W|E)/ViewerDUO|E/AndroidRuntime" | sed -E 's/^[0-9-]+ //' | tail -n 30 | cut -c1-260
  if [ $walked -eq 2 ] || [ "$state" != "device" ]; then
    echo "---- control: with the edges smoothed the emulator fell over (the walk ended with $walked; the telephone: $state) ----"
    last_words
  else
    echo "---- control: with the edges smoothed the emulator lived through the part (the walk ended with $walked) ----"
  fi
}

adb install -r "$APK" || { echo "::error::The app could not be installed"; exit 1; }
# The first time an app fills the screen the system explains how to leave it: not in our pictures.
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put system screen_off_timeout 1800000
adb shell input keyevent 82
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1
rm -f "$OUT/walk.result"

for part in $PARTS; do
  case "$part" in
    pictures) take_pictures ;;
    start | reading | files) walk "$part" ;;
    control) control ;;
    *) echo "::error::No such part: $part"; wrong=$((wrong + 1)) ;;
  esac
done

echo "---- emulators used: $born; parts in which the app failed: $wrong; parts lost to an emulator: $lost ----"
cat "$OUT/walk.result" 2> /dev/null
if [ $wrong -gt 0 ]; then exit 1; fi
if [ $lost -gt 0 ]; then exit 3; fi
