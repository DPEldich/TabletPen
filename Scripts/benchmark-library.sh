#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
src="${1:-Sources/TabletPen}"
sources=()
for source in "$src"/*.swift; do
    if [[ "$(basename "$source")" != TabletPen.swift ]]; then sources+=("$source"); fi
done
swiftc -O -whole-module-optimization "${sources[@]}" Scripts/LibraryBenchmark/main.swift -o .build/TabletPenLibraryBenchmark
for ((trial=0; trial < ${TRIALS:-1}; trial++)); do
    .build/TabletPenLibraryBenchmark
done
