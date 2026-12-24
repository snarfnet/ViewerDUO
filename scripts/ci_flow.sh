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
xcrun simctl boot "$DEVICE" || true
STATUS=0
xcodebuild test -project ViewerDUO.xcodeproj -scheme Flow -destination "id=$DEVICE" -derivedDataPath build -resultBundlePath build/flow.xcresult \
  "${TESTS[@]}" -test-timeouts-enabled YES -maximum-test-execution-time-allowance 420 \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= "$@" > flow.log 2>&1 || STATUS=$?
grep -E "error:|Test Case|^AUDIT|^STUCK|Executed [0-9]" flow.log | grep -v "/SourcePackages/" | sort -u -s -k1,1000 | cut -c1-400 || true
if [ "$STATUS" != 0 ]; then tail -40 flow.log | cut -c1-400; fi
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
