#!/bin/bash
# Builds build.noindex/Badger.app. Usage: scripts/build-app.sh [release|debug]
# With UNIVERSAL=1 it runs on Apple silicon and Intel Macs. OUT is the folder to build into.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Badger"
BUNDLE_ID="com.olytvynenko.badger"
VERSION="1.0.2"
CONFIG="${1:-release}"
# macOS leaves folders named .noindex out of its search, so a build is not listed as a second app.
OUT="${OUT:-build.noindex}"
APP="$OUT/$NAME.app"
BUILD=(swift build -c "$CONFIG" --product TunnelApp)
if [ "${UNIVERSAL:-}" = 1 ]; then
  BUILD+=(--arch arm64 --arch x86_64 --scratch-path .build/universal)
fi

"${BUILD[@]}"
BIN="$("${BUILD[@]}" --show-bin-path)/TunnelApp"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$NAME"
if [ "$CONFIG" = release ]; then
  strip -S -x "$APP/Contents/MacOS/$NAME"   # debug symbols hold folder names of the Mac it was built on
fi

# The app icon itself: Night Express, with its simplified drawing at the smaller sizes.
# There are no pictures under 64 pixels on purpose: macOS puts a grey plate around those,
# but scales the 64 pixel one down cleanly.
SET="$OUT/AppIcon.iconset"
rm -rf "$SET" && mkdir -p "$SET"
picture() { sips -z "$2" "$2" "Icons/$1.png" --out "$SET/icon_$3.png" >/dev/null; }
picture night-express-small 64 32x32@2x
picture night-express-small 128 128x128
picture night-express 256 128x128@2x
picture night-express 256 256x256
picture night-express 512 256x256@2x
picture night-express 512 512x512
picture night-express 1024 512x512@2x
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"

# The choices offered in Settings.
for theme in night-express grand-portal metro-garden halo stained-glass; do
  sips -z 512 512 "Icons/$theme.png" --out "$APP/Contents/Resources/$theme.png" >/dev/null
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>$NAME opens SSH tunnels to computers on your local network.</string>
</dict>
</plist>
PLIST

# macOS ties Open at Login to the app's signing requirement. By default that is the exact build,
# so every update would lose the setting and be refused when changing it. This one fits all versions.
codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
echo "Built $APP"
