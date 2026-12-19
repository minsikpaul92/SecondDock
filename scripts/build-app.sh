#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"

if [[ "$CONFIG" != "debug" && "$CONFIG" != "release" ]]; then
    echo "Usage: $0 [debug|release]" >&2
    exit 1
fi

cd "$ROOT_DIR"
swift build -c "$CONFIG"

BIN_PATH="$ROOT_DIR/.build/$CONFIG/SecondDockApp"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Built executable not found at $BIN_PATH" >&2
    exit 1
fi

if [[ ! -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    swift "$ROOT_DIR/scripts/generate-icon.swift"
fi

APP_DIR="$ROOT_DIR/build/SecondDock.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/SecondDockApp"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"

# Ad-hoc signatures pin TCC grants to the CDHash, which changes every build and silently voids the
# Accessibility permission. A real identity gives a stable designated requirement instead.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2; exit}')}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    echo "warning: no Apple Development identity found; ad-hoc signing will invalidate the Accessibility grant on every rebuild" >&2
    SIGN_IDENTITY="-"
fi
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/Resources/SecondDock.entitlements" "$APP_DIR"
codesign -d -r- "$APP_DIR" 2>&1 | grep designated

echo "Built app bundle at: $APP_DIR"
