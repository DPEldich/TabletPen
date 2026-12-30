#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
driver="${1:-$HOME/.gemini/antigravity/scratch/ClubluTabletDriver}"
mkdir -p .build
swiftc -D DRIVER_REPLAY -O -whole-module-optimization \
  "$driver"/Sources/{ClubluProtocol,SmoothingEngine,EventInjector,HIDTabletController}.swift \
  Sources/TabletPen/{Model,Shapes,Editing,Photos,Clipboard,Library,Storage,PageStack,Renderer,TipCursor,InkPreview,Canvas,Controls}.swift \
  Tests/ClubluChecks/main.swift -o .build/ClubluChecks
.build/ClubluChecks
