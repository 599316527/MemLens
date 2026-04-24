#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/.build/MemLens.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
BIN_DIR="$RESOURCES_DIR/bin"
RELEASE_SIGN_IDENTITY="Apple Development:"
BUILD_CONFIG="debug"
SIGN_IDENTITY="-"

if [[ "${1:-}" == "--release" ]]; then
  BUILD_CONFIG="release"
  SIGN_IDENTITY="$RELEASE_SIGN_IDENTITY"
elif [[ $# -gt 0 ]]; then
  echo "Usage: $0 [--release]" >&2
  exit 1
fi

BUILD_ARGS=()
if [[ "$BUILD_CONFIG" == "release" ]]; then
  BUILD_ARGS=(-c release)
fi

cd "$ROOT_DIR"
swift build "${BUILD_ARGS[@]}" --product memlens-gui
swift build "${BUILD_ARGS[@]}" --product memlens

GUI_BIN_PATH="$(find "$ROOT_DIR/.build" -path "*/$BUILD_CONFIG/memlens-gui" -type f | head -n 1)"
CLI_BIN_PATH="$(find "$ROOT_DIR/.build" -path "*/$BUILD_CONFIG/memlens" -type f | head -n 1)"
RESOURCE_BUNDLE="$(find "$ROOT_DIR/.build" -path "*/$BUILD_CONFIG/memviewer_MemviewerGUI.bundle" -type d | head -n 1)"

if [[ -z "$GUI_BIN_PATH" || -z "$CLI_BIN_PATH" || -z "$RESOURCE_BUNDLE" ]]; then
  echo "Unable to locate built MemLens artifacts for configuration: $BUILD_CONFIG" >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$BIN_DIR"
cp "$GUI_BIN_PATH" "$MACOS_DIR/MemLens"
cp "$CLI_BIN_PATH" "$BIN_DIR/memlens"
cp -R "$RESOURCE_BUNDLE/"*.lproj "$RESOURCES_DIR/"
cp "$ROOT_DIR/Sources/MemviewerGUI/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>MemLens</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>cn.hk1229.memlens</string>
    <key>CFBundleName</key>
    <string>MemLens</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

xattr -cr "$APP_DIR" 2>/dev/null || true
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR" >/dev/null

echo "$APP_DIR"
