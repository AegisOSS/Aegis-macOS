#!/bin/bash
# Run from the release checkout with a Developer ID Application SHA-1 and a notarytool Keychain profile.
set -euo pipefail
cd "$(dirname "$0")"
identity=${1:?Provide the Developer ID Application identity SHA-1}
profile=${2:?Provide a notarytool Keychain profile name}
security find-identity -v -p codesigning | grep -F "$identity \"Developer ID Application:" >/dev/null || {
  echo "Developer ID Application signing identity unavailable." >&2
  exit 1
}
xcrun notarytool history --keychain-profile "$profile" >/dev/null
CONFIGURATION=release ./build-local-app.sh
out=$(mktemp -d "$PWD/.build/distribution.XXXXXX")
mkdir "$out/install"
app="$out/install/Aegis.app"
ditto .build/Aegis.app "$app"
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
ln -s /Applications "$out/install/Applications"
cp LICENSE "$out/install/LICENSE.txt"
dmg="$out/Aegis.dmg"
hdiutil create -volname Aegis -srcfolder "$out/install" -format UDZO "$dmg"
codesign --timestamp --sign "$identity" "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format plist > "$out/result.plist"
test "$(plutil -extract status raw "$out/result.plist")" = Accepted || { plutil -p "$out/result.plist"; exit 1; }
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
shasum -a 256 "$dmg"
