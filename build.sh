#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="SkyDriverTestDemo.app"
mkdir -p "$APP/Contents/MacOS"
cp resources/Info.plist "$APP/Contents/Info.plist"

echo "[1/3] Compiling SkyDriverTestDemo (modular Swift)..."
swiftc -O \
  -warnings-as-errors \
  -framework Cocoa \
  -framework CoreGraphics \
  src/ProcessResolver.swift \
  src/EventModels.swift \
  src/EventLogWriter.swift \
  src/ClickTargetView.swift \
  src/MainWindowController.swift \
  src/main.swift \
  -o SkyDriverTestDemo

cp SkyDriverTestDemo "$APP/Contents/MacOS/SkyDriverTestDemo"
chmod +x "$APP/Contents/MacOS/SkyDriverTestDemo"

echo "[2/3] Signing..."
CODESIGN_ID="${CODESIGN_ID:-}"
if [[ -n "$CODESIGN_ID" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -q "$CODESIGN_ID"; then
  codesign -f -s "$CODESIGN_ID" --options runtime "$APP"
else
  echo "No CODESIGN_ID identity available on this host; falling back to ad-hoc codesign (-)"
  codesign -f -s - "$APP"
fi
codesign --verify --deep --strict --verbose=2 "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "[3/3] Installing to /Applications..."
  rm -rf "/Applications/$APP"
  cp -R "$APP" "/Applications/$APP"
  echo "Installed /Applications/$APP"
else
  echo "[3/3] Skip install (pass --install to copy to /Applications)"
fi
echo "Built: $(pwd)/$APP"
