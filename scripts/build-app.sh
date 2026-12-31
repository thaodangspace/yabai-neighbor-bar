#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app=".build/YabaiNeighborBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
iconset=.build/AppIcon.iconset
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -Z "$size" assets/logo.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -Z "$((size * 2))" assets/logo.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp Sources/YabaiNeighborBar/Resources/Info.plist "$app/Contents/Info.plist"
cp .build/release/YabaiNeighborBar "$app/Contents/MacOS/YabaiNeighborBar"
# The linker signature does not cover the copied bundle Info.plist; sign the
# assembled app so LaunchServices can launch it reliably.
codesign --force --sign - "$app"
printf 'Built %s\n' "$app"
