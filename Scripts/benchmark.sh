#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
src="${1:-Sources/TabletPen}"
sources=("$src"/{Model,Shapes,Editing,Clipboard,Library,PageStack,Renderer,TipCursor,Canvas,Controls}.swift)
if [[ -f "$src/Storage.swift" ]]; then sources+=("$src/Storage.swift"); fi
if [[ -f "$src/InkPreview.swift" ]]; then sources+=("$src/InkPreview.swift"); fi
if [[ -f "$src/Photos.swift" ]]; then sources+=("-D" "PHOTO_BENCHMARK" "$src/Photos.swift"); fi
swiftc -O -whole-module-optimization "${sources[@]}" Scripts/Benchmark/main.swift -o .build/TabletPenBenchmark
.build/TabletPenBenchmark
