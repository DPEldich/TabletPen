#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
src="${1:-Sources/TabletPen}"
sources=()
for file in "$src"/*.swift; do
    if [[ "$file" != */TabletPen.swift ]]; then sources+=("$file"); fi
done
swiftc -O -whole-module-optimization "${sources[@]}" Scripts/InkCadence/main.swift -o .build/TabletPenInkCadence
for ((trial=0; trial < ${TRIALS:-1}; trial++)); do
    .build/TabletPenInkCadence
done
