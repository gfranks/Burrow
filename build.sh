#!/bin/bash
# Builds Burrow.app and installs it to ~/Applications. Pass --build-only to skip installing.
set -euo pipefail
cd "$(dirname "$0")"
app=build/Burrow.app
rm -rf "$app" && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Icon/AppIcon.icns "$app/Contents/Resources/"
# The screen saver host is an arm64e process, so the saver needs that slice as well.
saver="$app/Contents/Resources/Burrow.saver"
mkdir -p "$saver/Contents/MacOS"
cp Saver/Info.plist "$saver/Contents/"
rm -f build/BurrowSaver-*
for arch in arm64 arm64e; do
    swiftc -O -swift-version 5 -target $arch-apple-macos14.0 -module-name BurrowSaver -emit-library -Xlinker -bundle \
        Sources/{Settings,Shaders,Renderer,Views}.swift Saver/BurrowSaver.swift -o build/BurrowSaver-$arch &
done
wait
lipo -create build/BurrowSaver-arm64 build/BurrowSaver-arm64e -output "$saver/Contents/MacOS/Burrow"
codesign --force --sign - "$saver"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift -o "$app/Contents/MacOS/Burrow"
codesign --force --sign - "$app"
[[ "${1:-}" == --build-only ]] && exit 0
dest="$HOME/Applications/Burrow.app"
mkdir -p "$HOME/Applications"
pkill -x Burrow || true
rm -rf "$dest" && cp -R "$app" "$dest"
echo "Installed $dest"
