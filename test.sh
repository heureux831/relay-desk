#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/ModuleCache
suite() {
  local name="$1"
  shift
  xcrun swiftc -swift-version 5 -module-cache-path build/ModuleCache "$@" "Tests/$name/main.swift" -o "build/$name-tests"
  "build/$name-tests" "$PWD/Resources"
}
database=Sources/Database.swift
suite storage "$database"
suite skills "$database" Sources/Skills.swift
suite adapters "$database" Sources/Harness.swift
core=("$database" Sources/Harness.swift Sources/Skills.swift Sources/Workspace.swift)
suite core "${core[@]}"
suite automation "${core[@]}" Sources/Automation.swift
node --test Tests/desktop/view.test.cjs
if [[ "${1:-}" == "--installed" ]]; then
  xcrun swiftc -swift-version 5 -module-cache-path build/ModuleCache "$database" Sources/Harness.swift Tests/installed/main.swift -o build/installed-tests
  python3 Tests/installed/local_provider.py build/installed-tests
fi
if [[ "${1:-}" == "--desktop" ]]; then
  ./build.sh
  bundle="build/Relay Desk.app"
  codesign --verify --strict "$bundle"
  binary="$bundle/Contents/MacOS/RelayDesk"
  xcrun lipo "$binary" -verify_arch arm64 x86_64
  for arch in arm64 x86_64; do
    minimum="$(otool -arch "$arch" -l "$binary" | awk '$1 == "minos" {print $2}')"
    [[ "$minimum" == "13.0" || "$minimum" == "13.0.0" ]]
  done
  xcrun swiftc -swift-version 5 -module-cache-path build/ModuleCache "${core[@]}" Sources/Automation.swift Sources/Actions.swift Sources/Desktop.swift Tests/desktop/main.swift -o build/desktop-tests
  build/desktop-tests "$PWD"
fi
