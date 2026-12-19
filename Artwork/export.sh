#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
for style in Default Dark ClearLight ClearDark TintedLight TintedDark; do
    "$tool" Artwork/Aegis.icon --export-image --output-file "Sources/AegisEdgeApp/Resources/Icons/$style.png" --platform macOS --rendition "$style" --width 1024 --height 1024 --scale 1
done
cp Sources/AegisEdgeApp/Resources/Icons/Default.png Aegis.png
