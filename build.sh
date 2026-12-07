#!/bin/bash
# Builds BetterTerm.app in this folder. Usage: ./build.sh [--install] [--zip]
set -euo pipefail
cd "$(dirname "$0")"
APP=BetterTerm.app

swift build -c release
BIN="$(swift build -c release --show-bin-path)/BetterTerm"

# Version: builds are ordered by build time, so installed copies can tell when a newer one exists.
BUILD_NUM="$(date +%Y%m%d%H%M%S)"
SHORT_VERSION="0.2.$(git rev-list --count HEAD 2>/dev/null || echo 0)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BetterTerm"

ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>BetterTerm</string>
    <key>CFBundleDisplayName</key><string>BetterTerm</string>
    <key>CFBundleIdentifier</key><string>local.betterterm.app</string>
    <key>CFBundleExecutable</key><string>BetterTerm</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$SHORT_VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUM</string>
    <key>UpdateSourcePath</key><string>$(pwd)/$APP</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDocumentsFolderUsageDescription</key><string>BetterTerm saves session logs to your Documents folder.</string>
    <key>NSLocalNetworkUsageDescription</key><string>BetterTerm connects to switches, routers and other devices on your network.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null
echo "Built $(pwd)/$APP"

for arg in "$@"; do
    case "$arg" in
        --install)
            rm -rf "/Applications/$APP"
            cp -R "$APP" /Applications/
            echo "Installed to /Applications/$APP" ;;
        --zip)
            rm -f BetterTerm.zip
            ditto -c -k --keepParent "$APP" BetterTerm.zip
            echo "Zipped to $(pwd)/BetterTerm.zip" ;;
    esac
done
