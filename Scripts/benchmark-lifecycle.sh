#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
src="${1:-Sources/TabletPen}"
read -r -a scenarios <<< "${SCENARIOS:-clean small library dense}"
sources=()
for source in "$src"/*.swift; do
    if [[ "$(basename "$source")" != TabletPen.swift ]]; then sources+=("$source"); fi
done
swiftc -O -whole-module-optimization "${sources[@]}" Scripts/Lifecycle/main.swift -o .build/TabletPenLifecycle
for ((trial=0; trial < ${TRIALS:-1}; trial++)); do
    for scenario in "${scenarios[@]}"; do
        .build/TabletPenLifecycle "$scenario"
    done
done
