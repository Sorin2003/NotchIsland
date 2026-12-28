#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_DIR="${PROJECT_DIR}/build/NotchIsland.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

cd "${PROJECT_DIR}"

echo "Building NotchIsland (release)..."
swift build -c release

echo "Assembling app bundle at ${APP_DIR}..."
rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${PROJECT_DIR}/.build/release/NotchIsland" "${MACOS_DIR}/NotchIsland"
# Drop the debug map: it holds full paths into the home folder of whoever built the app.
strip -S "${MACOS_DIR}/NotchIsland"
chmod +x "${MACOS_DIR}/NotchIsland"

if [[ -f "${PROJECT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${PROJECT_DIR}/Resources/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>NotchIsland</string>
    <key>CFBundleIdentifier</key>
    <string>com.sorin.NotchIsland</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchIsland</string>
    <key>CFBundleDisplayName</key>
    <string>NotchIsland</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.4</string>
    <key>CFBundleVersion</key>
    <string>10</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>NotchIsland reads what's playing in Music, Spotify and your browser to show it in your notch.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>NotchIsland shows your events in the notch. It only reads them, and they stay on this Mac.</string>
</dict>
</plist>
PLIST

# Set SIGN_IDENTITY to choose a certificate, or to "-" for an ad-hoc signature.
# By default the self-signed "NotchIsland" certificate is used, or a local Apple Development one.
# With the same certificate every time, macOS keeps the permissions you granted from one build to the next.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk -F'"' '$2 == "NotchIsland" {print $2; exit}')"
fi
if [[ -z "${SIGN_IDENTITY}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/{print $2; exit}')"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
echo "Signing bundle (${SIGN_IDENTITY/#-/ad-hoc})..."
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_DIR}"

echo "Done: ${APP_DIR}"
