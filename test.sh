#!/bin/bash
# Checks settings, scenes and the library, then briefly shows test wallpapers on each display. Pass a folder to save pictures of the scenes there.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/test
cp Tests/tests.swift build/test/main.swift
swiftc -swift-version 5 Sources/{Settings,Shaders,Renderer,Views,WallpaperWindow,LockScreen,Library}.swift build/test/main.swift -o build/test/run
# After a build, the screen saver is tested too.
saver="$PWD/build/Burrow.app/Contents/Resources/Burrow.saver"
[[ -d "$saver" ]] && export BURROW_SAVER="$saver"
build/test/run "$@"
