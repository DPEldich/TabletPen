#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc Sources/TabletPen/{Model,Shapes,Editing,Photos,Clipboard,Library,Storage,PageStack,Renderer,TipCursor,InkPreview,Canvas,Controls}.swift Tests/TabletPenTests/main.swift -o .build/TabletPenChecks
.build/TabletPenChecks
