#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${1:-release}"

echo "Building SwiftMTP ($CONFIG)..."
cd "$SCRIPT_DIR"

swift build --disable-sandbox -c "$CONFIG" \
  -Xswiftc -module-cache-path -Xswiftc /tmp/swift-module-cache \
  -Xbuild-tools-swiftc -module-cache-path -Xbuild-tools-swiftc /tmp/swift-module-cache

BIN_PATH="$(swift build --disable-sandbox -c "$CONFIG" --show-bin-path -Xswiftc -module-cache-path -Xswiftc /tmp/swift-module-cache -Xbuild-tools-swiftc -module-cache-path -Xbuild-tools-swiftc /tmp/swift-module-cache)/SwiftMTP"

APP_DIR="$SCRIPT_DIR/build/SwiftMTP.app"
CONTENTS="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/SwiftMTP"

# Generate original AppIcon.icns
ICNS_PATH="$RESOURCES_DIR/AppIcon.icns"
swift -module-cache-path /tmp/swift-module-cache "$SCRIPT_DIR/scripts/generate_icon.swift" "$ICNS_PATH"

cat > "$CONTENTS/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>SwiftMTP</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.swiftmtp.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>SwiftMTP</string>
  <key>CFBundleDisplayName</key>
  <string>SwiftMTP</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key>
  <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built: $APP_DIR"
