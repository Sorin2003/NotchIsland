#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT="${PROJECT_DIR}/Installer"
APP_BUNDLE="${PROJECT_DIR}/build/NotchIsland.app"

# 1. Build NotchIsland.app. Installers are shared, so they are signed ad-hoc by default: an Apple
#    Development certificate would publish its owner's email address and still not satisfy Gatekeeper.
#    To sign properly, run with SIGN_IDENTITY="Developer ID Application: ...".
SIGN_IDENTITY="${SIGN_IDENTITY:--}" "${SCRIPT_DIR}/bundle_app.sh"
VERSION="$(plutil -extract CFBundleShortVersionString raw "${APP_BUNDLE}/Contents/Info.plist")"
mkdir -p "${OUT}"

# 2. Build drag-to-Applications DMG
DMG_PATH="${OUT}/NotchIsland-${VERSION}.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

ditto "${APP_BUNDLE}" "${STAGE}/NotchIsland.app"
ln -s /Applications "${STAGE}/Applications"

rm -f "${DMG_PATH}"
echo "Creating DMG at ${DMG_PATH}..."
hdiutil create \
    -volname "NotchIsland" \
    -srcfolder "${STAGE}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"
rm -rf "${STAGE}"
trap - EXIT

# 3. Build non-relocatable PKG installer targeting /Applications
PKG_PATH="${OUT}/NotchIsland-${VERSION}.pkg"
COMPONENT_PLIST="${OUT}/component.plist"
PKGROOT="$(mktemp -d)"
trap 'rm -rf "${PKGROOT}" "${COMPONENT_PLIST}"' EXIT

mkdir -p "${PKGROOT}/Applications"
ditto "${APP_BUNDLE}" "${PKGROOT}/Applications/NotchIsland.app"

echo "Analyzing PKG component..."
pkgbuild --analyze --root "${PKGROOT}" "${COMPONENT_PLIST}"
plutil -replace 0.BundleIsRelocatable -bool NO "${COMPONENT_PLIST}"

rm -f "${PKG_PATH}"
echo "Creating PKG at ${PKG_PATH}..."
pkgbuild \
    --root "${PKGROOT}" \
    --component-plist "${COMPONENT_PLIST}" \
    --identifier com.sorin.NotchIsland \
    --version "${VERSION}" \
    --install-location / \
    "${PKG_PATH}"

rm -rf "${PKGROOT}" "${COMPONENT_PLIST}"
trap - EXIT

echo ""
echo "Created installers:"
echo "  DMG: ${DMG_PATH}"
echo "  PKG: ${PKG_PATH}"
