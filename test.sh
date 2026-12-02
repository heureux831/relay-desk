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
suite adapters "$database" Sources/Harness.swift Sources/Metering.swift
core=("$database" Sources/Harness.swift Sources/Metering.swift Sources/Skills.swift Sources/Workspace.swift Sources/ProjectFolders.swift Sources/Memories.swift Sources/Agents.swift Sources/Models.swift Sources/Usage.swift Sources/Preferences.swift)
suite core "${core[@]}"
suite agents "${core[@]}"
suite usage "${core[@]}"
suite automation "${core[@]}" Sources/Automation.swift
suite context "${core[@]}" Sources/Automation.swift Sources/Actions.swift
node --test Tests/desktop/view.test.cjs
python3 -B -m unittest discover -s Tests/installed -p 'test_*.py'
if [[ "${1:-}" == "--installed" || "${1:-}" == "--desktop" ]]; then
  xcrun swiftc -swift-version 5 -module-cache-path build/ModuleCache "${core[@]}" Sources/Automation.swift Sources/Actions.swift Sources/Desktop.swift Tests/desktop/main.swift -o build/desktop-tests
fi
if [[ "${1:-}" == "--installed" ]]; then
  xcrun swiftc -swift-version 5 -module-cache-path build/ModuleCache "$database" Sources/Harness.swift Sources/Metering.swift Tests/installed/main.swift -o build/installed-tests
  python3 -B Tests/installed/local_provider.py build/installed-tests build/desktop-tests "$PWD" "${@:2}"
fi
if [[ "${1:-}" == "--desktop" ]]; then
  build/desktop-tests "$PWD"
  python3 Tests/desktop/restart.py build/desktop-tests "$PWD"
  python3 Tests/desktop/source_launch.py "$PWD"
fi
