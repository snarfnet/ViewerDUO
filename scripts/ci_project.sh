#!/bin/bash
# Makes the Xcode project. XcodeGen comes from its release page in one fixed version, because Homebrew takes minutes
# on machines it has no ready-made package for. Arguments go to "xcodegen generate". Also sees that the shaders can be built.
set -euo pipefail
VERSION=2.49.1
SUM=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
PLACE=/tmp/xcodegen-$VERSION
if [ ! -x "$PLACE/xcodegen/bin/xcodegen" ]; then
  # A machine that has only just started does not always know the way to github.com yet.
  curl -fsSL --retry 8 --retry-all-errors --retry-delay 10 --connect-timeout 20 -o /tmp/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
  echo "$SUM  /tmp/xcodegen.zip" | shasum -a 256 -c -
  mkdir -p "$PLACE"
  unzip -q -o /tmp/xcodegen.zip -d "$PLACE"
fi
"$PLACE/xcodegen/bin/xcodegen" generate "$@"
# The compiler for the page's shaders is a download of its own since Xcode 26, and now and then a machine comes without it.
if ! xcrun metal --version > /dev/null 2>&1; then
  echo "no Metal toolchain on this machine, fetching it"
  xcodebuild -downloadComponent MetalToolchain
  xcrun metal --version
fi
