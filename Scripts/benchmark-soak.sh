#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -O -whole-module-optimization Sources/TabletPen/{Model,Shapes,Editing,Photos,Clipboard,Library,Storage,PageStack,Renderer,TipCursor,InkPreview,Canvas,Controls,MemorySample}.swift Scripts/InkSoak/main.swift -o .build/InkSoak
.build/InkSoak "${1:-6}"
