#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
sources=()
for file in Sources/TabletPen/*.swift; do
    if [[ "$file" != */TabletPen.swift ]]; then sources+=("$file"); fi
done
if [[ $# == 0 ]]; then set -- StorageChecks StorageRecovery; fi
for suite in "$@"; do
    swiftc "${sources[@]}" "Tests/$suite/main.swift" -o ".build/$suite"
    ".build/$suite"
done
