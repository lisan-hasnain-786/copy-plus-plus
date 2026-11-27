#!/bin/bash
# Builds copy++, signs it, and installs it to /Applications.
[ -f "$(dirname "$0")/.local-build-env" ] && . "$(dirname "$0")/.local-build-env"
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/CopyPlusPlus"

# Stage outside the iCloud-synced Desktop: iCloud adds metadata that breaks code signing.
STAGE="$(mktemp -d /tmp/copyplusplus-build.XXXXXX)"
APP="$STAGE/copy++.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CopyPlusPlus"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>copy++</string>
  <key>CFBundleDisplayName</key><string>copy++</string>
  <key>CFBundleIdentifier</key><string>__BUNDLE_ID__</string>
  <key>CFBundleExecutable</key><string>CopyPlusPlus</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
sed -i "" "s|__BUNDLE_ID__|${BUNDLE_ID:-com.example.copyplusplus}|" "$APP/Contents/Info.plist"

xattr -cr "$APP"
IDENTITY="$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | sed -E 's/.*"(.*)".*/\1/' || true)"
codesign --force --deep -s "${IDENTITY:--}" "$APP"

pkill -x CopyPlusPlus 2>/dev/null || true
rm -rf "/Applications/copy++.app"
ditto --noextattr --norsrc "$APP" "/Applications/copy++.app"
rm -rf "$STAGE"
echo "Installed: /Applications/copy++.app"
open "/Applications/copy++.app"
