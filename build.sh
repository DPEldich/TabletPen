#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:-release}"
swift build -c "$mode"
binary="$(swift build -c "$mode" --show-bin-path)/TabletPen"
app="$PWD/dist/TabletPen.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/TabletPen.iconset
if [[ ! -f .build/TabletPen.icns || Scripts/Icon.swift -nt .build/TabletPen.icns ]]; then
    swift Scripts/Icon.swift .build/TabletPen.iconset
    iconutil -c icns .build/TabletPen.iconset -o .build/TabletPen.icns
fi
cp .build/TabletPen.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
cp "$binary" "$app/Contents/MacOS/TabletPen.next"
mv "$app/Contents/MacOS/TabletPen.next" "$app/Contents/MacOS/TabletPen"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
