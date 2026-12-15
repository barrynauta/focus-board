#!/bin/bash
# Build FocusBoard.app and install it in ~/Applications. Run from anywhere.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=build/FocusBoard.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/FocusBoard "$APP/Contents/MacOS/FocusBoard"
cp -R ../shared/Pal/Resources/Bear ../shared/Pal/Resources/Sheets "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Focus Board</string>
  <key>CFBundleIdentifier</key><string>io.github.barrynauta.focusboard</string>
  <key>CFBundleExecutable</key><string>FocusBoard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPhotoLibraryUsageDescription</key><string>A Focus Board plugin shows a picture from your own library at the top of the Today tab. It only reads, and nothing leaves your Mac.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Focus Board shows your calendar of today and the coming days next to your todo boards. It only reads.</string>
</dict>
</plist>
PLIST
# Sign with a local certificate if there is one ("Barry Local Code Signing" in the login keychain, or set
# SIGN_IDENTITY): macOS ties privacy permissions (calendar) to the signature, and an ad hoc signature changes
# with every build, so the app would ask again after each rebuild. Without the certificate: ad hoc.
ID="${SIGN_IDENTITY:-Barry Local Code Signing}"
if security find-identity -p codesigning | grep -q "\"$ID\""; then
  codesign --force --sign "$ID" "$APP" >/dev/null
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
mkdir -p ~/Applications
# stop a running copy before replacing it, and start the new one afterwards
was_running=0; pgrep -x FocusBoard >/dev/null && was_running=1
pkill -x FocusBoard 2>/dev/null || true
rm -rf ~/Applications/FocusBoard.app
cp -R "$APP" ~/Applications/
echo "Installed ~/Applications/FocusBoard.app"
if [ $was_running = 1 ]; then open ~/Applications/FocusBoard.app && echo "Restarted FocusBoard"; fi
