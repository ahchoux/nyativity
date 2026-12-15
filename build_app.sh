#!/bin/bash
# Builds Nyativity.app (menu-bar/floating app, no Dock icon) into ./build
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/Nyativity.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Nyativity "$APP/Contents/MacOS/Nyativity"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.nyativity.mac</string>
  <key>CFBundleName</key><string>Nyativity</string>
  <key>CFBundleDisplayName</key><string>Nyativity</string>
  <key>CFBundleExecutable</key><string>Nyativity</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Nyativity reads your calendar to compare what you planned with what you actually did. Nothing leaves your Mac.</string>
  <key>NSCalendarsUsageDescription</key>
  <string>Nyativity reads your calendar to compare what you planned with what you actually did. Nothing leaves your Mac.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Nyativity reads the address of your active browser tab to check whether you are on task. Nothing leaves your Mac.</string>
</dict></plist>
PLIST
# Sign with a stable identity so macOS keeps the Calendar / Automation / Accessibility permissions across rebuilds.
# Override with SIGN_IDENTITY="..."; falls back to ad-hoc (permissions will be re-requested after each rebuild).
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)}"
if [ -n "$IDENTITY" ]; then
  codesign --force --sign "$IDENTITY" --identifier app.nyativity.mac "$APP"
  echo "Signed with a stable identity"
else
  codesign --force --sign - --identifier app.nyativity.mac "$APP"
  echo "WARNING: no signing identity found; ad-hoc signed"
fi
echo "Built $APP"
