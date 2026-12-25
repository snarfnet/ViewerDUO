#!/bin/bash
# Writes down anew what the page and the hand do (see Tests/Golden/main.swift), for the Android app's tests.
# Run it after the way a page turns has been changed on purpose; both apps must turn pages alike.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
swiftc -O -o "$OUT/golden" Tests/Golden/main.swift ViewerDUO/Curl/CurlEngine.swift ViewerDUO/Curl/TurningHand.swift
"$OUT/golden" > android/core/src/test/resources/curl_golden.txt
wc -l android/core/src/test/resources/curl_golden.txt
