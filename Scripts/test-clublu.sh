#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
driver="${1:-$HOME/.gemini/antigravity/scratch/ClubluTabletDriver}"
mkdir -p .build
flags=(-D DRIVER_REPLAY)
if [[ "${2:-}" == --compat ]]; then flags+=(-D TABLETPEN_COMPAT); fi
swiftc "${flags[@]}" -O -whole-module-optimization \
  "$driver"/Sources/{ClubluProtocol,SmoothingEngine,EventInjector,HIDTabletController}.swift \
  Sources/TabletPen/{Model,Shapes,Editing,Photos,Clipboard,Library,Storage,PageStack,Renderer,TipCursor,InkPreview,Canvas,Controls}.swift \
  Tests/ClubluChecks/main.swift -o .build/ClubluChecks
.build/ClubluChecks
