#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/ModuleCache
export RELAY_DESK_SOURCE_ROOT="$PWD"
exec xcrun swift -frontend -interpret -swift-version 5 -D RELAY_SOURCE \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" -module-cache-path build/ModuleCache \
  -framework AppKit -framework WebKit -lswiftWebKit -lsqlite3 Sources/*.swift
