#!/usr/bin/env bash
# Render iPhone-sized (390x844 pt @2x) screenshots of the iOS SwiftUI views on a Mac
# using ImageRenderer. No iOS SDK or simulator is required.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ Snapshot rendering requires macOS (SwiftUI ImageRenderer)."
  exit 1
fi

mkdir -p build screenshots

UI_SOURCES=()
for f in Sources/ParsDiag/*.swift; do
  [[ "$(basename "$f")" == "ParsDiagIOSApp.swift" ]] && continue
  UI_SOURCES+=("$f")
done

swiftc -Onone Sources/ParsDiagCore/*.swift "${UI_SOURCES[@]}" Tools/Snapshot/main.swift -o build/Snapshot

PARSDIAG_SNAPSHOT=1 \
PARSDIAG_SNAPSHOT_DEVICES=1 \
PARSDIAG_RESOURCES="$ROOT_DIR/Resources" \
PARSDIAG_SNAPSHOT_DIR="$ROOT_DIR/screenshots" \
./build/Snapshot
