#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT_DIR/scripts/build-app.sh" release

DEST="/Applications/SecondDock.app"

pkill -x SecondDockApp 2>/dev/null || true
rm -rf "$DEST"
cp -R "$ROOT_DIR/build/SecondDock.app" "$DEST"

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f "$DEST"
fi
mdimport "$DEST" 2>/dev/null || true

echo "Installed to: $DEST"
