#!/bin/bash
# Taps and swipes through the app in the simulator (UITests), prints how it went and a small picture of every stop.
# Usage: scripts/ci_flow.sh "testTurning testShelf" [arguments for xcodebuild]
set -uo pipefail
TESTS=(); for T in $1; do TESTS+=("-only-testing:ViewerDUOFlow/FlowTests/$T"); done
shift
DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
names = [d for ds in json.load(sys.stdin)["devices"].values() for d in ds if d["name"].startswith("iPhone") and d["name"].endswith("Pro")]
print(names[-1]["udid"] if names else "")
sys.stderr.write((names[-1]["name"] if names else "none") + "\n")')
[ -z "$DEVICE" ] && { echo "no simulator"; exit 1; }
XCODE=(-project ViewerDUO.xcodeproj -scheme Flow -destination "id=$DEVICE" -derivedDataPath build)
if ! xcodebuild build-for-testing "${XCODE[@]}" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= "$@" > build.log 2>&1; then
  grep "error: " build.log | grep -v "/SourcePackages/" | sort -u | cut -c1-400
  tail -30 build.log | cut -c1-400
  exit 1
fi
grep "warning: " build.log | grep "$PWD/" | sort -u | cut -c1-300 || true
echo "built after $SECONDS s"
"$(dirname "$0")/ci_ready.sh" "$DEVICE"
for TRY in 1 2; do
  STATUS=0
  rm -rf build/flow.xcresult
  # A test that failed is run once more. The machines these run on cannot always keep up (a tap has taken ten
  # seconds to arrive, a simulator a quarter of an hour to come to rest), and what fails then is not the app. What a
  # test failed with at first is printed all the same, and the test is named below.
  xcodebuild test-without-building "${XCODE[@]}" -resultBundlePath build/flow.xcresult \
    "${TESTS[@]}" -test-timeouts-enabled YES -maximum-test-execution-time-allowance 600 \
    -retry-tests-on-failure -test-iterations 2 > flow.log 2>&1 || STATUS=$?
  # Once more only if the machine was too slow to bring the tests up at all: the run failed and not one test began.
  # A test that began has left its traces in the app (a book fetched, a star given), and a second run over those is
  # not the same run; nor is a launch that failed once in the middle, and was made good, a reason to begin again.
  [ "$STATUS" != 0 ] || break
  grep -q "Test Case '.*' started" flow.log && break
  grep -qE "never finished bootstrapping|Failed to (launch|install)" flow.log || break
  echo "the tests did not come up, try $TRY; the end of what was said:"
  tail -15 flow.log | cut -c1-400
  # Whatever came as far as the simulator goes, so that the next try finds what the first one should have found.
  xcrun simctl uninstall "$DEVICE" com.tokyonasu.ViewerDUO > /dev/null 2>&1 || true
done
echo "tested after $SECONDS s"
grep -E "error:|Test Case|^AUDIT|^STUCK|^SLOW|^ISSUE|^NOT FETCHED|^NO MENU|^LEFT BEHIND|^TYPED|^KEYBOARD|^MENU|^KEYS|Executed [0-9]" flow.log | grep -v "/SourcePackages/" | sort -u -s -k1,1000 | cut -c1-900 || true
if [ "$STATUS" != 0 ]; then tail -40 flow.log | cut -c1-400; fi
AGAIN=$(grep -E "Test Case '.*' started.*Iteration 2 of" flow.log | sed -E "s/.*Test Case '-\[[^ ]+ ([A-Za-z0-9_]+)\]'.*/\1/" | sort -u | paste -sd ' ' -)
if [ -n "$AGAIN" ]; then echo "::warning::Failed at first and run once more: $AGAIN (what they failed with is in the log, under ISSUE and STEPS)"; fi
# What the app itself wrote down about the keyboard, where a test asked it to (KeyboardProbe.swift): who was asked to
# hold the keys, and from where the keyboard of the screen was called up.
PROBE="$(xcrun simctl get_app_container "$DEVICE" com.tokyonasu.ViewerDUO data 2>/dev/null)/tmp/keyboard_probe.txt"
if [ -f "$PROBE" ]; then sed 's/^/PROBE /' "$PROBE" | cut -c1-1600 | head -900; fi
# A keyboard where nothing had asked for one is worth a word even when every test passed in the end.
if grep -q "^KEYBOARD" flow.log; then echo "::warning::A keyboard stood on the screen where nothing had asked for one (in the log under KEYBOARD; the picture is named keyboard or not_in_the_list)"; fi
# What a test that failed did, step by step, up to where it failed: a picture of the end does not say how it got there.
python3 - <<'PY'
import re
lines = open("flow.log", errors="replace").read().splitlines()
began = None
for i, line in enumerate(lines):
    if re.search(r"Test Case '.*' started", line): began = i
    if re.search(r"Test Case '.*' failed", line) and began is not None:
        steps = [x.rstrip() for x in lines[began:i] if re.match(r"\s+t =\s", x)]
        # Without what the machine does around every step (finding the app, waiting for it to rest, looking at the
        # screen): of 110 lines those left three steps to be read.
        steps = [x for x in steps if not re.search(r"Find the |Find: |Wait for \S+ to idle|Requesting snapshot|Check for interrupting|Synthesize event|"
                                                   r"Checking existence of|existsNoRetry|Capturing element debug|Collecting debug information|Get number of matches", x)]
        print("STEPS of " + line.strip()[:160])
        for x in steps[-170:]: print("STEPS " + x[:220])
        began = None
PY
for R in $(ls -t ~/Library/Logs/DiagnosticReports/ViewerDUO*.ips 2>/dev/null | head -2); do head -c 6000 "$R"; echo; done

rm -rf build/pictures
xcrun xcresulttool export attachments --path build/flow.xcresult --output-path build/pictures >/dev/null 2>&1 || true
[ -f build/pictures/manifest.json ] && python3 - <<'PY'
import base64, json, os, re, shutil, subprocess
folder = "build/pictures"
os.makedirs("shots/flow", exist_ok=True)
for test in json.load(open(f"{folder}/manifest.json")):
    name = re.sub(r"\W+", "", test.get("testIdentifier", "").split("/")[-1])
    for a in test.get("attachments", []):
        file = f"{folder}/{a['exportedFileName']}"
        label = re.sub(r"_\d+_[0-9A-F-]{30,}", "", a.get("suggestedHumanReadableName", "picture")).rsplit(".", 1)[0]
        if not file.endswith((".png", ".jpg", ".jpeg", ".heic")): continue
        shutil.copy(file, f"shots/flow/{name}_{label}{os.path.splitext(file)[1]}")
        done = subprocess.run(["sips", "-Z", "900", "-s", "format", "jpeg", "-s", "formatOptions", "45", file, "--out", "/tmp/p.jpg"], capture_output=True)
        if done.returncode: continue
        text = base64.b64encode(open("/tmp/p.jpg", "rb").read()).decode()
        print(f"IMG-BEGIN flow_{name}_{label}")
        for i in range(0, len(text), 1000): print(text[i:i + 1000])
        print("IMG-END")
PY
exit "$STATUS"
