#!/bin/bash
# Builds BetterTerm.app in this folder. Usage: ./build.sh [--install] [--zip] [--publish]
#   --install  copy into /Applications
#   --zip      make BetterTerm.zip (Apple silicon + Intel)
#   --publish  release it on GitHub; everyone's installed copy offers the update
set -euo pipefail
cd "$(dirname "$0")"
APP=BetterTerm.app
# GitHub repo whose releases installed copies check for updates ("" = this Mac only).
RELEASE_REPO="andymerritt07/betterterm"

UNIVERSAL=0
for arg in "$@"; do [[ "$arg" == --zip || "$arg" == --publish ]] && UNIVERSAL=1; done

swift build -c release
BIN="$(swift build -c release --show-bin-path)/BetterTerm"
if [[ $UNIVERSAL == 1 ]]; then
    # Shared copies must run on Intel Macs too.
    swift build -c release --triple x86_64-apple-macosx14.0
    X86="$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)/BetterTerm"
    UNI="$(mktemp -d)/BetterTerm"
    lipo -create "$BIN" "$X86" -output "$UNI"
    BIN="$UNI"
fi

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
    <key>UpdateGitHubRepo</key><string>$RELEASE_REPO</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDocumentsFolderUsageDescription</key><string>BetterTerm saves session logs to your Documents folder.</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key><string>BetterTerm hand-off</string>
            <key>CFBundleURLSchemes</key><array><string>betterterm</string></array>
        </dict>
    </array>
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
        --publish)
            [[ -n "$RELEASE_REPO" ]] || { echo "Set RELEASE_REPO in build.sh first."; exit 1; }
            scripts/publish-release.sh "$APP" "$SHORT_VERSION" "$BUILD_NUM" "$RELEASE_REPO" ;;
    esac
done
