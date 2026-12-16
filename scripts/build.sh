#!/bin/bash
# Build a local menu bar app with the same resources as the desktop release.
set -euo pipefail
cd "$(dirname "$0")/.."
plutil -lint Packaging/Info.plist
swift build -c release
bin=$(swift build -c release --show-bin-path)
app="dist/NotchIsland.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/NotchIsland" "$app/Contents/MacOS/NotchIsland"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
install -m 644 "Packaging/Clock Minutes.shortcut" "$app/Contents/Resources/Clock Minutes.shortcut"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
