#!/bin/bash
# Builds MacPulse.app — a native macOS menu bar system monitor.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/Sources"
APP="$ROOT/MacPulse.app"
BUILD="$ROOT/.build"
NAME="MacPulse"

echo "==> Cleaning previous build"
rm -rf "$APP" "$BUILD"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling sources"
# Exclude the icon generator from the app binary.
swiftc -O \
  "$SRC/SystemMonitor.swift" \
  "$SRC/ProcessTracker.swift" \
  "$SRC/Format.swift" \
  "$SRC/IconFactory.swift" \
  "$SRC/VisualComponents.swift" \
  "$SRC/DetailPanelView.swift" \
  "$SRC/AppDelegate.swift" \
  "$SRC/main.swift" \
  -o "$APP/Contents/MacOS/$NAME"

echo "==> Generating app icon"
swiftc -O "$SRC/makeicon.swift" -o "$BUILD/makeicon"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
for pair in "16 icon_16x16" "32 icon_16x16@2x" "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" "256 icon_256x256" \
            "512 icon_256x256@2x" "512 icon_512x512" "1024 icon_512x512@2x"; do
  set -- $pair
  "$BUILD/makeicon" "$ICONSET/$2.png" "$1"
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Installing Info.plist"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP" 2>/dev/null || echo "    (ad-hoc sign skipped)"

echo ""
echo "Build complete: $APP"
echo "Launch with:  open \"$APP\""