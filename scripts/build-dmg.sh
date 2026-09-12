#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
BUILD_DIR="${PROJECT_DIR}/build"
APP_DIR="${BUILD_DIR}/Notchda.app"
STAGING_DIR="${BUILD_DIR}/dmg-staging"
DMG_PATH="${BUILD_DIR}/Notchda.dmg"

echo "==> Building latest Notchda.app..."
"${PROJECT_DIR}/scripts/build-app.sh"

if [[ ! -d "${APP_DIR}" ]]; then
    echo "Error: ${APP_DIR} not found." >&2
    exit 1
fi

echo "==> Preparing DMG staging directory..."
/bin/rm -rf "${STAGING_DIR}"
/bin/mkdir -p "${STAGING_DIR}"

/bin/cp -R "${APP_DIR}" "${STAGING_DIR}/Notchda.app"
/bin/ln -s /Applications "${STAGING_DIR}/Applications"

echo "==> Creating compressed disk image ${DMG_PATH}..."
/bin/rm -f "${DMG_PATH}"
/usr/bin/hdiutil create \
    -volname "Notchda" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

echo "==> Cleaning up staging files..."
/bin/rm -rf "${STAGING_DIR}"

echo "==> Verifying DMG integrity..."
/usr/bin/hdiutil verify "${DMG_PATH}"

echo ""
echo "=========================================="
echo "  Notchda.dmg successfully created!"
echo "=========================================="
/bin/ls -lh "${DMG_PATH}"
echo "SHA-256:"
/usr/bin/shasum -a 256 "${DMG_PATH}"
echo "=========================================="
