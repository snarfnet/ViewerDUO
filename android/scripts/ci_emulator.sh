#!/bin/bash
# Run inside the emulator by .github/workflows/android.yml: installs the app that was just built, takes pictures of
# its screens and then uses it as a reader would (walk.py), part by part. A small copy of every picture is printed
# into the log, between "IMG-BEGIN name" and "IMG-END", as the iPhone app's scripts do it. Nothing here leaves the
# machine.
#
# usage: ci_emulator.sh [pictures] [start] [reading] [files] [update]     (nothing: all five, in this order)
#
# No emulator is trusted to live. On these machines the emulator itself, with the whole telephone in it, fell over in
# the middle of a walk again and again, without a word. What the machine kept of it said why (post_mortem below): the
# emulator's own program for drawing without a graphics chip (SwiftShader, the older one that speaks OpenGL) went
# astray in a picture of this app's shelf. The cloth of a book was painted in one layer of three steps. For more than
# two steps the system's drawing library takes the colours out of lists, by a number it works out for every dot; that
# program read the lists at a number nobody had set, far outside them, and the machine stopped it. The mistake is the
# emulator's: an emulator that draws with ANGLE lived through every walk. The cloth is painted in two layers of one
# step each now (ui/ShelfScreen.kt), which is drawn without lists and looks the same.
#
# All the same, the pictures are taken in the emulator the workflow started, and every part of the walk begins with
# that one sent home and a new one started: the same telephone, with the app still on it. If an emulator stops
# answering, that says nothing about the app: what it was doing and what the machine kept of it are written down, and
# the part is walked once more in a new one; after two that fell over, in one that draws another way (OTHER_GPU
# below). A telephone whose own notices lie over the app is not fit to be walked on either (walk.py ends with 4), and
# the part is walked again as well. A part that no emulator is found for is an error; so is a part in which the app
# does not do what it should.
set -u
APP=com.tokyonasu.viewerduo
APK=android/app/build/outputs/apk/debug/app-debug.apk
OUT=android-shots
HERE="$(cd "$(dirname "$0")" && pwd)"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/usr/local/lib/android/sdk}}"
AVDS="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
export ANDROID_AVD_HOME="$AVDS"
OPTIONS="${EMULATOR_OPTIONS:--no-snapshot-save -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -camera-back none}"
# The other way an emulator can draw without a graphics chip: OpenGL done by ANGLE on SwiftShader's newer program.
OTHER_GPU=swangle_indirect
OTHER_WAY="${OPTIONS/swiftshader_indirect/$OTHER_GPU}"
PARTS="${*:-pictures start reading files update}"
mkdir -p "$OUT"
# Nothing asked of the telephone here takes a minute, and nothing may wait for ever for one that has stopped answering.
ADB="$(command -v adb)"
adb() { timeout 60 "$ADB" "$@"; }

born=1          # emulators so far; the first is the workflow's
EMULATOR_SAID=  # where an emulator started here writes what it has to say (the first one writes into the log itself)
wrong=0         # parts in which the app did not do what it should
lost=0          # parts that could not be done because the emulator stopped answering twice
examined=0      # emulators that fell over, and how many of them drew the usual way and the other way
fell_usual=0
fell_other=0
drawing=usual   # how the emulator that runs now draws: the usual way or the other

telephone() { timeout 20 "$ADB" get-state 2>&1 | head -n 1; }
emulator_runs() { pgrep -f qemu-system > /dev/null; }

# Sends the emulator home and starts a new one with the same telephone in it: new_emulator [options, if not the usual]
new_emulator() {
  local options="${1:-$OPTIONS}"
  if [ "$options" = "$OPTIONS" ]; then drawing=usual; else drawing=other; fi
  timeout 20 "$ADB" shell sync > /dev/null 2>&1
  timeout 20 "$ADB" emu kill > /dev/null 2>&1
  for _ in $(seq 40); do emulator_runs || break; sleep 1; done
  if emulator_runs; then pkill -9 -f qemu-system; sleep 2; fi
  # An emulator that fell over leaves its locks behind, and the next one would take the telephone for one in use.
  rm -rf "$AVDS"/test.avd/*.lock
  born=$((born + 1))
  EMULATOR_SAID="$OUT/emulator-$born.txt"
  # shellcheck disable=SC2086
  nohup "$SDK/emulator/emulator" -port 5554 -avd test $options > "$EMULATOR_SAID" 2>&1 &
  local began waited
  began=$(date +%s)
  until [ "$(timeout 10 "$ADB" shell getprop sys.boot_completed 2> /dev/null | tr -d '\r')" = "1" ]; do
    waited=$(($(date +%s) - began))
    # One that will not start with these options says so and leaves; that need not be waited for.
    if [ $waited -gt 240 ] || { [ $waited -gt 20 ] && ! emulator_runs; }; then
      echo "---- a new emulator (number $born, started with: $options) was not there after $waited s; it is $(emulator_runs && echo "still running" || echo gone); the last it said ----"
      tail -n 40 "$EMULATOR_SAID" | cut -c1-300
      return 1
    fi
    sleep 2
  done
  adb shell input keyevent 82
  echo "---- a new emulator (number $born) was there after $(($(date +%s) - began)) s; it draws with: $(drawn_with) ----"
}
# What an emulator started here said it draws with.
drawn_with() {
  grep -E "emuglConfig_init|Graphics Adapter Android|Graphics API Version" "$EMULATOR_SAID" 2> /dev/null | sed -E 's/^[A-Z]+ +\| +//' | paste -sd ';' | cut -c1-300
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
# middle of. Its memory is some gigabytes: it is looked into for the first two that fall in a run of those that draw
# the usual way, and the first two of those that draw the other way, and kept for none.
post_mortem() {
  local core=/var/tmp/fallen.core exe room fell
  # The machine writes that memory down before it says anything about it; that takes half a minute.
  for _ in $(seq 45); do pgrep -f systemd-coredump > /dev/null || break; sleep 2; done
  echo "---- what the machine kept of what fell over ----"
  sudo -n coredumpctl --no-pager -1 info 2> /dev/null | grep -vE "^ +Module " | head -n 30 | cut -c1-220
  examined=$((examined + 1))
  if [ $drawing = usual ]; then
    fell_usual=$((fell_usual + 1))
    fell=$fell_usual
  else
    fell_other=$((fell_other + 1))
    fell=$fell_other
  fi
  if [ $fell -le 2 ]; then
    exe="$(sudo -n coredumpctl --no-pager -1 info 2> /dev/null | awk '$1 == "Executable:" {print $2; exit}')"
    room=$(df -BG --output=avail /var/tmp 2> /dev/null | tail -n 1 | tr -dc 0-9)
    command -v gdb > /dev/null || { sudo -n apt-get update -qq; sudo -n apt-get install -y -qq gdb; } > /dev/null 2>&1
    if [ -n "$exe" ] && [ "${room:-0}" -ge 12 ] && command -v gdb > /dev/null \
      && sudo -n timeout 300 coredumpctl --no-pager -1 dump --output="$core" > /dev/null 2>&1; then
      sudo -n chmod a+r "$core"
      timeout 300 gdb -q -batch -nx -iex "set debuginfod enabled off" -iex "set pagination off" -iex "set width 0" "$exe" "$core" \
        -ex "echo ==== struck by\n" -ex "p \$_siginfo.si_signo" -ex "p \$_siginfo.si_code" -ex "p/x \$_siginfo._sifields._sigfault.si_addr" \
        -ex "echo ==== where it stood\n" -ex "info registers rip rsp rbp rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r12 r13 r14 r15" -ex "x/28i \$pc" \
        -ex "echo ==== how it had come there, as the debugger sees it\n" -ex "bt 12" \
        -ex "echo ==== the numbers that picture was drawn with, around the place it wanted to read (rows of nothing left out)\n" -ex "x/432fw \$rcx + 0x180f0" \
        -ex "echo ==== what lay on its stack, as numbers\n" -ex "x/448fw \$sp" \
        -ex "echo ==== its stack\n" -ex "x/160gx \$sp" 2>&1 \
        | grep -vE "^\[New LWP|^warning: |^Reading symbols|^\(No debugging symbols|^Missing separate|^Try: |^Download failed|^\[Thread debugging|^Using host libthread" \
        | cut -c1-230 > "$OUT/fallen-$examined.txt"
      # Of the rows of numbers only those are shown that hold a number as pictures are drawn with: not nothing, and
      # not the halves of a place in memory read as a number.
      sed '/^==== its stack/,$d' "$OUT/fallen-$examined.txt" \
        | awk '/^0x[0-9a-f]+[^:]*:/ { keep = 0; for (i = 2; i <= NF; i++) { if ($i ~ /nan|inf/) continue; v = $i + 0; if (v < 0) v = -v; if (v >= 0.0001 && v <= 1000000) keep = 1 }; if (!keep) next } { print }' \
        | head -n 300
      echo "==== where that is, and what lies on its stack that is a place in a program"
      python3 "$HERE/stack_places.py" "$MAPS" < "$OUT/fallen-$examined.txt" 2> /dev/null | head -n 100
      echo "==== the shaders in its memory that take an entry of a list by a number they work out as they run"
      timeout 240 python3 "$HERE/core_shaders.py" "$core" | head -n 240 | cut -c1-230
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
  # The settings at the shelf, where no book lies open: a sample of a page stands at their head.
  start --es lang ja --es shot settings;                           snap 20_settings_ja 8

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
  start --es lang en --es shot settings;                           snap 21_settings_en 8

  # A closer look at a page: the letters are printed anew for it.
  start --es lang ja --es shot zoom --es book story --ei page 3;   snap 19_zoom_ja 9
}

# How many pictures pictures() takes.
PICTURES=21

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
    taken=$(find "$OUT" -maxdepth 1 -name "[012]*.png" -size +10k | wc -l)
    if [ "$taken" -eq $PICTURES ]; then break; fi
    echo "---- $taken of $PICTURES pictures were taken; the telephone: $(telephone); the emulator: $(emulator_runs && echo running || echo gone) ----"
    if [ "$(telephone)" = "device" ]; then break; fi
    last_words
  done
  awk 'NR % 6 == 1' "$HOW"
  echo "---- how the app says its pages were drawn ----"
  awk '!seen[$0]++' "$SAID" | grep -E " I/ViewerDUO" | sed -E 's/^[0-9-]+ [0-9:.]+ //; s/\( *[0-9]+\)//' | sort | uniq -c | head -n 8 | cut -c1-260
  python3 "$HERE/print_shots.py" "$OUT" 0
  python3 "$HERE/print_shots.py" "$OUT" 1
  python3 "$HERE/print_shots.py" "$OUT" 2
  if [ "$taken" -ne $PICTURES ]; then
    echo "::error::$taken of $PICTURES pictures were taken"
    wrong=$((wrong + 1))
  fi
}

# One part of the walk (walk.py), in a new emulator: in up to four, and after two that fell over in one that draws
# another way.
walk() {
  local part=$1 how=gone walked state way fell=0 unfit=0 notes=
  for attempt in 1 2 3 4; do
    way=
    if [ $fell -ge 2 ]; then way="$OTHER_WAY"; fi
    if ! new_emulator "$way"; then
      how=gone
      continue
    fi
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
    if [ $walked -eq 4 ] && [ "$state" = "device" ]; then how=unfit; fi
    if [ $walked -eq 2 ] || { [ $walked -ne 0 ] && [ "$state" != "device" ]; }; then how=gone; fi
    # The telephone's notices are switched off here (see below): whether the app stopped answering, or fell over, is
    # read in what the telephone wrote down.
    if [ $how = ok ] && grep -qE "ANR in $APP|AndroidRuntime.*Process: $APP" "$SAID"; then
      echo "::error::During the part '$part' the app stopped answering or fell over, as the telephone wrote down"
      how=failed
    fi
    if [ $how = ok ] || [ $how = failed ]; then
      if [ $how = failed ]; then
        echo "---- the last the telephone said ----"
        awk '!seen[$0]++' "$SAID" | grep -vE "WindowManagerShell: +(Checking filter|try handler|Delegate animation)|SearchTargetUtil" | tail -n 160 | cut -c1-260
      fi
      break
    fi
    if [ $how = gone ]; then
      fell=$((fell + 1))
      last_words
      if [ $fell -eq 1 ]; then
        echo "::warning::The emulator stopped answering during the part '$part' of the walk. That says nothing about the app; the part is walked again in a new emulator."
      elif [ $fell -eq 2 ]; then
        echo "::warning::The emulator stopped answering twice during the part '$part' of the walk. The part is walked again in an emulator that draws another way ($OTHER_GPU)."
      fi
    else
      unfit=$((unfit + 1))
      echo "::warning::During the part '$part' of the walk a notice of the telephone itself lay over the app, and what was tried then did not work. That says nothing about the app; the part is walked again in a new emulator."
    fi
    # Pictures of a part that was broken off are kept, but not among those of the walk that counts.
    mkdir -p "$OUT/broken-off"
    find "$OUT" -maxdepth 1 -name "walk_*.png" -newer "$MARK" -exec mv {} "$OUT/broken-off/" \;
  done
  if [ -n "$way" ]; then notes="$notes, in an emulator that draws with $OTHER_GPU"; fi
  if [ $fell -gt 0 ]; then notes="$notes; emulators that fell over in this part: $fell"; fi
  if [ $unfit -gt 0 ]; then notes="$notes; telephones that were not fit to be walked on: $unfit"; fi
  case $how in
    ok | failed) echo "$part: $how$notes" >> "$OUT/walk.result" ;;
    *) echo "$part: not walked$notes" >> "$OUT/walk.result" ;;
  esac
  case $how in
    ok) ;;
    failed) echo "::error::The part '$part' of the walk through the app failed"; wrong=$((wrong + 1)) ;;
    *) echo "::error::No emulator was found for the part '$part' of the walk in four tries: $fell fell over, $unfit were not fit to be walked on"; lost=$((lost + 1)) ;;
  esac
}

# The build just made is put on over the app readers have, the one under the public link, and what was theirs must
# still be there (walk.py, the part "update"). Only if there is such an app, and only if both are signed with the same
# key: over an app signed with another key nothing can be put at all, which is known and said on the page of the link.
PUBLISHED="${RUNNER_TEMP:-/tmp}/ViewerDUO-published.apk"
update() {
  local repo="${GITHUB_REPOSITORY:-snarfnet/ViewerDUO}" theirs ours why
  rm -f "$PUBLISHED"
  if ! why=$(curl -sSfL --retry 2 --max-time 240 -o "$PUBLISHED" "https://github.com/$repo/releases/download/android-preview/ViewerDUO-android.apk" 2>&1); then
    # A link that is closed answers 404; anything else is worth a word.
    case "$why" in *404*) ;; *) echo "::warning::The app under the public link could not be fetched (${why:0:200}): putting the new build over it was not tried" ;; esac
    echo "---- update: no app under the public link (${why:0:200}); the part is left out ----"
    echo "update: left out (no app under the public link)" >> "$OUT/walk.result"
    return
  fi
  theirs=$(python3 "$HERE/signer.py" "$PUBLISHED" | sed -n 's/.*SHA-256 //p')
  ours=$(python3 "$HERE/signer.py" "$APK" | sed -n 's/.*SHA-256 //p')
  if [ -z "$theirs" ] || [ "$theirs" != "$ours" ]; then
    echo "::warning::The app under the public link is signed with another key (${theirs:-none that can be read}) than the build just made (${ours:-none that can be read}): nothing goes on over it, and readers have to take it off first."
    echo "update: left out (the app under the public link is signed with another key)" >> "$OUT/walk.result"
    return
  fi
  echo "---- update: the app under the public link ($(wc -c < "$PUBLISHED") bytes) and the build just made are signed with the same key ----"
  export PUBLISHED_APK="$PUBLISHED" NEW_APK="$APK"
  walk update
  # Whatever became of that part: what stays on the telephone is the build just made.
  adb install -r "$APK" > /dev/null 2>&1
}

adb install -r "$APK" || { echo "::error::The app could not be installed"; exit 1; }
# The first time an app fills the screen the system explains how to leave it: not in our pictures.
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put system screen_off_timeout 1800000
# The telephone's own home screen stops answering in one emulator in five here, and the system's notice of that lies
# over whatever is in front and takes the touches meant for it. The system is asked not to show such notices (it
# reads that when it is switched on, and every part of the walk begins with that); the walk looks out for one all the
# same, and whether the app itself stopped answering is read in the log.
adb shell settings put global hide_error_dialogs 1
adb shell input keyevent 82
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1
rm -f "$OUT/walk.result"

for part in $PARTS; do
  case "$part" in
    pictures) take_pictures ;;
    start | reading | files) walk "$part" ;;
    update) update ;;
    *) echo "::error::No such part: $part"; wrong=$((wrong + 1)) ;;
  esac
done

echo "---- emulators used: $born; fell over: $fell_usual that drew the usual way, $fell_other that drew with $OTHER_GPU; parts in which the app failed: $wrong; parts lost to an emulator: $lost ----"
cat "$OUT/walk.result" 2> /dev/null
if [ $wrong -gt 0 ]; then exit 1; fi
if [ $lost -gt 0 ]; then exit 3; fi
