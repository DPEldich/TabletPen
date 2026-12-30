#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
sources=()
for source in Sources/TabletPen/*.swift; do
    if [[ "$source" != "Sources/TabletPen/TabletPen.swift" ]]; then sources+=("$source"); fi
done
swiftc "${sources[@]}" Tests/CloseChecks/main.swift -o .build/TabletPenCloseChecks
if [[ $# == 0 ]]; then set -- clean-red red menu-quit quit retry overlap freedraw restore loading opening-close dense-close dense-idle switches latest browser full-exit-red full-red full-quit; fi
for scenario in "$@"; do
    .build/TabletPenCloseChecks "$scenario"
done
