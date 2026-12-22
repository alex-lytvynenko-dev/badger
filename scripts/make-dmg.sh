#!/bin/bash
# Makes build.noindex/release/Badger.dmg, with an app for Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=build.noindex/release
DMG="$OUT/Badger.dmg"
CONTENT="$OUT/dmg"

UNIVERSAL=1 OUT="$OUT" scripts/build-app.sh release
rm -rf "$CONTENT" "$DMG"
mkdir -p "$CONTENT"
ditto "$OUT/Badger.app" "$CONTENT/Badger.app"
ln -s /Applications "$CONTENT/Applications"
hdiutil create -quiet -volname Badger -srcfolder "$CONTENT" -fs HFS+ -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
rm -rf "$CONTENT" "$OUT/Badger.app"   # or macOS would list this copy among the installed apps
echo "Made $DMG"
