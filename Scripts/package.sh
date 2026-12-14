#!/usr/bin/env bash
#
# Build a Release OpenConfidant.app and package it as a DMG for personal use.
#
#   Scripts/package.sh            # build Release + make dist/OpenConfidant-<ver>.dmg
#   Scripts/package.sh --install  # also install to /Applications (quits a running copy)
#
# For a stable signing identity (so Accessibility/Input-Monitoring permissions
# survive rebuilds), first run Scripts/create_local_cert.sh, then:
#   SIGN_IDENTITY="OpenConfidant Local Signing" Scripts/package.sh --install
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

BUILD_DIR="$ROOT/build"
DIST_DIR="$ROOT/dist"
IDENTITY="${SIGN_IDENTITY:-}"

echo "▸ Generating project…"
xcodegen generate >/dev/null

echo "▸ Building Release (first run compiles dependencies — this is slow)…"
xcodebuild -project OpenConfidant.xcodeproj -scheme OpenConfidant \
  -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "$BUILD_DIR" build >/dev/null

APP="$BUILD_DIR/Build/Products/Release/OpenConfidant.app"
[ -d "$APP" ] || { echo "✗ build produced no app"; exit 1; }

if [ -n "$IDENTITY" ]; then
  echo "▸ Signing with '$IDENTITY' (click 'Always Allow' if prompted)…"
  codesign --force --deep --sign "$IDENTITY" "$APP"
fi
echo "  signature: $(codesign -dv "$APP" 2>&1 | grep -i '^Authority\|^Signature' | head -1 || echo adhoc)"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"

echo "▸ Creating DMG…"
mkdir -p "$DIST_DIR"
STAGING="$(mktemp -d)"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
DMG="$DIST_DIR/OpenConfidant-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "OpenConfidant" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"
echo "✓ $DMG"

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister

if [ "${1:-}" = "--install" ]; then
  echo "▸ Installing to /Applications…"
  osascript -e 'tell application "OpenConfidant" to quit' 2>/dev/null || true
  sleep 1
  rm -rf /Applications/OpenConfidant.app
  cp -R "$APP" /Applications/OpenConfidant.app
  "$LSREGISTER" -f /Applications/OpenConfidant.app 2>/dev/null || true
  echo "✓ installed to /Applications/OpenConfidant.app"
fi

# The DMG (and /Applications, with --install) now hold the app. Remove the
# build copy so macOS doesn't list a second OpenConfidant in Launchpad,
# Spotlight and "Open With". Compiled objects stay, so rebuilds remain fast.
"$LSREGISTER" -u "$APP" 2>/dev/null || true
rm -rf "$APP"
echo "✓ removed the build copy of the app"
