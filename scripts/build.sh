#!/bin/bash
# Build a local menu bar app with the same resources as the desktop release.
set -euo pipefail
cd "$(dirname "$0")/.."
plutil -lint Packaging/Info.plist
swift build -c release
bin=$(swift build -c release --show-bin-path)
app="${DIST_DIR:-dist}/Dynamic Pill.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/NotchIsland" "$app/Contents/MacOS/Dynamic Pill"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
install -m 644 "Packaging/Clock Minutes.shortcut" "$app/Contents/Resources/Clock Minutes.shortcut"
if [[ -d "$bin/NotchIsland_NotchIsland.bundle" ]]; then
    rm -rf "$app/Contents/Resources/NotchIsland_NotchIsland.bundle"
    ditto "$bin/NotchIsland_NotchIsland.bundle" "$app/Contents/Resources/NotchIsland_NotchIsland.bundle"
fi
icons=$(mktemp -d)
trap 'rm -rf "$icons"' EXIT
setdir="$icons/AppIcon.iconset"
mkdir "$setdir"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Packaging/AppIcon.png --out "$setdir/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size*2))" "$((size*2))" Packaging/AppIcon.png --out "$setdir/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$setdir" -o "$app/Contents/Resources/AppIcon.icns"
sign_identity="${SIGN_IDENTITY:--}"
codesign_args=(--force --options runtime --entitlements Packaging/Distribution.entitlements --sign "$sign_identity")
if [[ "$sign_identity" != "-" ]]; then
    codesign_args+=(--timestamp)
fi
codesign "${codesign_args[@]}" "$app"
codesign --verify --strict "$app"
codesign_info=$(codesign -dv --verbose=2 "$app" 2>&1)
if ! grep -Eq 'flags=.*[(,]runtime[,)]' <<<"$codesign_info"; then
    echo "error: Hardened Runtime flag is missing from $app signature" >&2
    printf '%s\n' "$codesign_info" >&2
    exit 1
fi
echo "Built $app"
