#!/bin/bash
# Compiles the parts of the app that need nothing but Foundation and runs their checks. Works on macOS and Linux.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$(mktemp -d)
swiftc -swift-version 5 ViewerDUO/Models/Book.swift Tests/main.swift -o "$OUT/tests"
"$OUT/tests"
