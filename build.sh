#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Relay Desk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/ModuleCache
arch="$(uname -m)"
xcrun swiftc -swift-version 5 -target "$arch-apple-macos13.0" -O -module-cache-path build/ModuleCache Sources/*.swift -o "$app/Contents/MacOS/RelayDesk"
cp Info.plist "$app/Contents/Info.plist"
cp -R Resources/. "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "$PWD/$app"
