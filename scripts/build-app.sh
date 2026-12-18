#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="$PWD/.build/Tuckbar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/Tuckbar" "$app/Contents/MacOS/Tuckbar"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
swift scripts/icon.swift "$app/Contents/Resources"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$PWD/.build/Tuckbar.zip"
echo "Built .build/Tuckbar.app and .build/Tuckbar.zip"
