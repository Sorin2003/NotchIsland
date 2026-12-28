#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT="${PROJECT_DIR}/Installer"
APP_BUNDLE="${PROJECT_DIR}/build/NotchIsland.app"

# 1. Build NotchIsland.app, signed with the self-signed "NotchIsland" certificate. Every published
#    version must use that same certificate: the app refuses an update signed with another one, and
#    macOS would ask for the permissions again. It holds no personal details, unlike an Apple
#    Development certificate, which would publish its owner's email address. Neither satisfies
#    Gatekeeper; that takes SIGN_IDENTITY="Developer ID Application: ..." and notarization.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    if security find-identity -p codesigning 2>/dev/null | grep -q '"NotchIsland"'; then
        SIGN_IDENTITY="NotchIsland"
    else
        echo "warning: no \"NotchIsland\" certificate in the keychain; signing ad-hoc." >&2
        echo "warning: do not publish this build, installed copies will not accept it as an update." >&2
        SIGN_IDENTITY="-"
    fi
fi
SIGN_IDENTITY="${SIGN_IDENTITY}" "${SCRIPT_DIR}/bundle_app.sh"
VERSION="$(plutil -extract CFBundleShortVersionString raw "${APP_BUNDLE}/Contents/Info.plist")"
mkdir -p "${OUT}"

# 2. Build drag-to-Applications DMG. Its window shows how to open the app the first time, because
#    macOS blocks downloaded apps that Apple has not checked.
DMG_PATH="${OUT}/NotchIsland-${VERSION}.dmg"
BACKGROUND="${PROJECT_DIR}/Resources/Installer/background.tiff"
STAGE="$(mktemp -d)"
WORK_DIR="$(mktemp -d)"
MOUNT_POINT=""
clean_up_dmg() {
    if [[ -n "${MOUNT_POINT}" ]]; then
        hdiutil detach "${MOUNT_POINT}" -force >/dev/null 2>&1 || true
    fi
    rm -rf "${STAGE}" "${WORK_DIR}"
}
trap clean_up_dmg EXIT

ditto "${APP_BUNDLE}" "${STAGE}/NotchIsland.app"
ln -s /Applications "${STAGE}/Applications"
mkdir "${STAGE}/.background"
cp "${BACKGROUND}" "${STAGE}/.background/background.tiff"

echo "Creating DMG at ${DMG_PATH}..."
hdiutil create -volname "NotchIsland" -srcfolder "${STAGE}" -format UDRW "${WORK_DIR}/layout.dmg" >/dev/null
# Read the mount point back: it is "/Volumes/NotchIsland 1" when another copy is already open.
MOUNT_POINT="$(hdiutil attach "${WORK_DIR}/layout.dmg" -noautoopen -plist \
    | plutil -convert json -o - - \
    | /usr/bin/python3 -c 'import json, sys; print(next(e["mount-point"] for e in json.load(sys.stdin)["system-entities"] if "mount-point" in e))')"

swift "${SCRIPT_DIR}/dmg_layout.swift" "${MOUNT_POINT}"
rm -rf "${MOUNT_POINT}/.fseventsd"
sync
hdiutil detach "${MOUNT_POINT}" >/dev/null
MOUNT_POINT=""

rm -f "${DMG_PATH}"
hdiutil convert "${WORK_DIR}/layout.dmg" -format UDZO -imagekey zlib-level=9 -o "${DMG_PATH}" >/dev/null
clean_up_dmg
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
