#!/usr/bin/env bash
# Compile and run the shared ParsDiagCore test suite (15 checks).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p build
swiftc -O Sources/ParsDiagCore/*.swift Tests/main.swift -o build/ParsDiagCoreTests
./build/ParsDiagCoreTests
