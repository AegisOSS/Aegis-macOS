#!/bin/bash
# Build a local development app using the existing Python environment and model paths.
set -euo pipefail
cd "$(dirname "$0")"
configuration=${CONFIGURATION:-debug}
swift build -c "$configuration"
bin=$(swift build -c "$configuration" --show-bin-path)
app="$PWD/.build/Aegis.app"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS"
cp LICENSE "$resources/LICENSE"
cp "$bin/Aegis" "$app/Contents/MacOS/"
ditto "$bin/Aegis_Aegis.bundle" "$resources/Aegis_Aegis.bundle"
plist="$app/Contents/Info.plist"
xcrun actool Artwork/Aegis.icon --compile "$resources" --platform macosx \
  --minimum-deployment-target 15.0 --app-icon Aegis --target-device mac \
  --output-partial-info-plist "$plist"
for pair in CFBundleIdentifier=org.aegisoss.Aegis CFBundleExecutable=Aegis \
  CFBundleName=Aegis CFBundlePackageType=APPL CFBundleVersion=1 CFBundleShortVersionString=1.0.0 LSMinimumSystemVersion=15.0; do
  plutil -replace "${pair%%=*}" -string "${pair#*=}" "$plist"
done
plutil -lint "$plist"
codesign --force --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
