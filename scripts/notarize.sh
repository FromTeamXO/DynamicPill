#!/bin/bash
# Run after build.sh. Only the staged copy is signed.
set -euo pipefail
cd "$(dirname "$0")/.."
profile=${NOTARY_PROFILE:-DynamicPill}
identities=$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ {print $2}')
identity=${DEVELOPER_ID_SHA1:-$identities}
if [[ -z "$identity" || "$identity" == *$'\n'* ]] || ! grep -Fxq "$identity" <<< "$identities"; then
    echo "Install a Developer ID Application certificate with its private key. For multiple identities set DEVELOPER_ID_SHA1." >&2
    exit 1
fi
name="Dynamic Pill.app"
version=$(plutil -extract CFBundleShortVersionString raw "dist/$name/Contents/Info.plist")
arch=$(lipo -archs "dist/$name/Contents/MacOS/Dynamic Pill" | tr ' ' '-')
xcrun notarytool history --keychain-profile "$profile" >/dev/null
work=$(mktemp -d dist/distribution.XXXXXX)
echo "Distribution directory: $work"
mkdir "$work/stage"
app="$work/stage/$name"
ditto "dist/$name" "$app"
codesign --force --sign "$identity" --timestamp --options runtime --entitlements Packaging/Distribution.entitlements "$app"
codesign --verify --strict --deep "$app"
ditto -c -k --keepParent "$app" "$work/submission.zip"
notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format plist > "$1.plist"
    plutil -p "$1.plist"
    test "$(plutil -extract status raw "$1.plist")" = Accepted
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}
notarize "$work/submission.zip" "$app"
spctl --assess --type execute --verbose "$app"
ln -s /Applications "$work/stage/Applications"
file="Dynamic-Pill-$version-$arch.dmg"
dmg="$work/$file"
hdiutil create -volname "Dynamic Pill $version" -srcfolder "$work/stage" -format UDZO "$dmg"
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg" "$dmg"
hdiutil verify "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"
(cd "$work" && shasum -a 256 "$file" > "$file.sha256")
echo "Verified $dmg"
