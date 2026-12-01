#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="build/Relay Desk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/ModuleCache
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -target "$arch-apple-macos13.0" -O -module-cache-path build/ModuleCache Sources/*.swift -o "build/RelayDesk-$arch"
done
xcrun lipo -create build/RelayDesk-arm64 build/RelayDesk-x86_64 -output "$app/Contents/MacOS/RelayDesk"
cp Info.plist "$app/Contents/Info.plist"
cp -R Resources/. "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
binary="$app/Contents/MacOS/RelayDesk"
xcrun lipo "$binary" -verify_arch arm64 x86_64
for arch in arm64 x86_64; do
  minimum="$(otool -arch "$arch" -l "$binary" | awk '$1 == "minos" {print $2}')"
  [[ "$minimum" == "13.0" || "$minimum" == "13.0.0" ]]
done
echo "$PWD/$app"
