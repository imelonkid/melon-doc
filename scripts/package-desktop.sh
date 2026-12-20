#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="MelonDoc"
BUNDLE_ID="${BUNDLE_ID:-cn.melonkid.melondoc}"
APP_VERSION="${APP_VERSION:-0.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building release binaries (MelonDocApp & melon-doc)"
swift build -c release --product MelonDocApp
swift build -c release --product melon-doc

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_BIN="$BIN_DIR/MelonDocApp"
CLI_BIN="$BIN_DIR/melon-doc"

if [[ ! -x "$APP_BIN" ]]; then
  echo "error: MelonDocApp binary not found at $APP_BIN" >&2
  exit 1
fi
if [[ ! -x "$CLI_BIN" ]]; then
  echo "error: melon-doc binary not found at $CLI_BIN" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$APP_BIN" "$MACOS_DIR/MelonDocApp"
cp "$CLI_BIN" "$MACOS_DIR/melon-doc"
cp "$CLI_BIN" "$DIST_DIR/melon-doc"
chmod +x "$MACOS_DIR/MelonDocApp" "$MACOS_DIR/melon-doc" "$DIST_DIR/melon-doc"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleExecutable</key>
  <string>MelonDocApp</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing with identity: $SIGN_IDENTITY"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$MACOS_DIR/melon-doc"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
  echo "==> Applying ad-hoc signature (set SIGN_IDENTITY for Developer ID signing)"
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "==> Done:"
echo "  App Bundle: $APP_BUNDLE"
echo "  CLI Binary: $DIST_DIR/melon-doc"
