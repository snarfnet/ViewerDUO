#!/bin/bash
# Writes down anew what the iPhone app's code makes of a turning page and of a text (Tests/Golden), for the Android
# app's tests to be held to. Run it after either has been changed on purpose: both apps must turn pages and read
# texts alike.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
APP=ViewerDUO
# The same files of the app as scripts/run_tests.sh takes: the ones that need nothing but Foundation.
swiftc -swift-version 5 -O -o "$OUT/golden" Tests/Golden/*.swift Tests/Support.swift \
  $APP/Models/Book.swift $APP/Models/Series.swift $APP/Models/Spine.swift $APP/Models/Classics.swift $APP/Models/L10n.swift $APP/Models/ReadingLog.swift \
  $APP/Services/PageTextMap.swift $APP/Services/PageFit.swift $APP/Services/Sheets.swift $APP/Services/TextMarkup.swift $APP/Services/RichText.swift \
  $APP/Curl/CurlEngine.swift $APP/Curl/TurningHand.swift $APP/Services/EPUBParser.swift $APP/Services/ExtractionSupport.swift $APP/Services/MiniZip.swift $APP/Services/ClassicFetcher.swift
TO=android/core/src/test/resources
"$OUT/golden" curl > $TO/curl_golden.txt
"$OUT/golden" text > $TO/text_golden.jsonl
wc -l $TO/curl_golden.txt $TO/text_golden.jsonl
