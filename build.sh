#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/QuickLookSeek.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/build/ModuleCache" -O main.swift Capture.swift -o "$app/Contents/MacOS/QuickLookSeek"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/QuickLookSeek" --self-test
