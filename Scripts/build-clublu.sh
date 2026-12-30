#!/bin/bash
# Build against a private copy. Never run the driver's --install step.
set -euo pipefail
cd "$(dirname "$0")/.."
driver="${1:-$HOME/.gemini/antigravity/scratch/ClubluTabletDriver}"
mkdir -p .build dist/Clublu-2.1.2
work="$(mktemp -d "$PWD/.build/clublu.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
cp -R "$driver/Sources" "$driver/Tests" "$driver/build.sh" "$work/"
patch -s -F 0 -d "$work" -p1 < Scripts/ClubluDriver-2.1.2.patch
bash "$work/build.sh"
./Scripts/test-clublu.sh "$work" --compat
ditto "$work/build/ClubluDriver.app" dist/Clublu-2.1.2/ClubluDriver.app
codesign --verify --deep --strict dist/Clublu-2.1.2/ClubluDriver.app
