#!/bin/bash
# Builds the app for the simulator and prints every error and warning of our own code. Extra arguments go to xcodebuild.
set -o pipefail
STATUS=0
xcodebuild build -project ViewerDUO.xcodeproj -scheme ViewerDUO -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build ARCHS="$(uname -m)" \
  -continueBuildingAfterErrors=YES CODE_SIGNING_ALLOWED=NO "$@" > build.log 2>&1 || STATUS=$?
grep -E "(error|warning): " build.log | grep -v "/SourcePackages/" | sort -u | head -160 || true
if [ "$STATUS" != 0 ]; then tail -30 build.log; fi
if [ "$STATUS" = 0 ] && ! ls build/Build/Products/*/ViewerDUO.app/PrivacyInfo.xcprivacy; then echo "::error::the privacy manifest is not in the app"; STATUS=1; fi
exit "$STATUS"
