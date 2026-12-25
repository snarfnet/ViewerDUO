#!/bin/bash
# Compiles the parts of the app that need nothing but Foundation and runs their checks. Works on macOS and Linux.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
APP=ViewerDUO

(swiftc -swift-version 5 -Onone -o "$OUT/tests" Tests/*.swift \
  $APP/Models/Book.swift $APP/Models/Series.swift $APP/Models/Spine.swift $APP/Models/Classics.swift $APP/Models/L10n.swift $APP/Models/ReadingLog.swift $APP/Models/AutoPace.swift \
  $APP/Services/PageTextMap.swift $APP/Services/PageFit.swift $APP/Services/Sheets.swift $APP/Services/TextMarkup.swift $APP/Services/RichText.swift \
  $APP/Curl/CurlEngine.swift $APP/Curl/TurningHand.swift $APP/Services/EPUBParser.swift $APP/Services/ExtractionSupport.swift $APP/Services/MiniZip.swift $APP/Services/ClassicFetcher.swift \
  && "$OUT/tests") > "$OUT/text.log" 2>&1 &
TEXT=$!
(swiftc -swift-version 5 -O -o "$OUT/sound" Tests/Sound/main.swift Tests/Support.swift $APP/Services/AmbientSynth.swift $APP/Models/L10n.swift \
  && "$OUT/sound") > "$OUT/sound.log" 2>&1 &
SOUND=$!

STATUS=0
wait $TEXT || STATUS=1
cat "$OUT/text.log"
wait $SOUND || STATUS=1
cat "$OUT/sound.log"
exit $STATUS
