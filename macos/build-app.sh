#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/GitHub Widget.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
BINARY="$MACOS/GitHubWidget"
CACHE_DIR="$ROOT/build/module-cache"
TMP_DIR="$ROOT/build/tmp"

export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.0}"
export CLANG_MODULE_CACHE_PATH="$CACHE_DIR"
export TMPDIR="$TMP_DIR/"

if [[ -z "${SDKROOT:-}" ]]; then
  for candidate in \
    /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk \
    /Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk \
    /Library/Developer/CommandLineTools/SDKs/MacOSX13.3.sdk
  do
    if [[ -d "$candidate" ]]; then
      export SDKROOT="$candidate"
      break
    fi
  done
fi

if [[ -z "${SDKROOT:-}" ]]; then
  export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
fi

rm -rf "$APP" "$CACHE_DIR"
mkdir -p "$MACOS" "$RESOURCES" "$CACHE_DIR" "$TMP_DIR"

swiftc \
  -swift-version 5 \
  -O \
  -sdk "$SDKROOT" \
  -framework AppKit \
  "$ROOT/macos/GitHubWidget.swift" \
  -o "$BINARY"

cp -R "$ROOT/fixtures" "$RESOURCES/fixtures"

if [[ "${GITHUB_WIDGET_GENERATE_ICON:-0}" == "1" ]]; then
  if swift -sdk "$SDKROOT" "$ROOT/macos/GenerateAppIcon.swift" "$RESOURCES/AppIcon.icns"; then
    ICON_FILE="AppIcon"
  else
    ICON_FILE=""
    echo "warning: app icon generation failed; continuing without an icon" >&2
  fi
else
  ICON_FILE=""
fi

if [[ -n "$ICON_FILE" ]]; then
  ICON_PLIST="
  <key>CFBundleIconFile</key>
  <string>$ICON_FILE</string>"
else
  ICON_PLIST=""
fi

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>GitHubWidget</string>
  <key>CFBundleIdentifier</key>
  <string>local.github-widget</string>
  <key>CFBundleName</key>
  <string>GitHub Widget</string>
  <key>CFBundleDisplayName</key>
  <string>GitHub Widget</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
$ICON_PLIST
</dict>
</plist>
PLIST

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi

echo "Built $APP"
