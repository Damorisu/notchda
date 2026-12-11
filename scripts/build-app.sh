#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
CONFIGURATION="${CONFIGURATION:-release}"
APP_DIR="${PROJECT_DIR}/build/Notchda.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MODULE_CACHE="${PROJECT_DIR}/.build/ModuleCache"
SWIFTPM_OPTIONS=(
    --disable-sandbox
    --cache-path "${PROJECT_DIR}/.build/swiftpm-cache"
    --config-path "${PROJECT_DIR}/.build/swiftpm-config"
    --security-path "${PROJECT_DIR}/.build/swiftpm-security"
    --scratch-path "${PROJECT_DIR}/.build"
)

cd "${PROJECT_DIR}"
/bin/mkdir -p "${MODULE_CACHE}"
"${PROJECT_DIR}/scripts/build-mediaremote-adapter.sh" "${PROJECT_DIR}/.build/mediaremote-adapter"
if ! env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build "${SWIFTPM_OPTIONS[@]}" --configuration "${CONFIGURATION}" --product Notchda; then
    echo "Initial build failed. Clearing stale module cache and retrying..."
    /bin/rm -rf "${MODULE_CACHE}"
    /bin/mkdir -p "${MODULE_CACHE}"
    env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
        swift build "${SWIFTPM_OPTIONS[@]}" --configuration "${CONFIGURATION}" --product Notchda
fi
BIN_DIR="$(env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build "${SWIFTPM_OPTIONS[@]}" --configuration "${CONFIGURATION}" --show-bin-path)"

if [[ -d "${APP_DIR}" ]]; then
    /bin/rm -rf -- "${APP_DIR}"
fi

/bin/mkdir -p "${CONTENTS_DIR}/MacOS" "${CONTENTS_DIR}/Resources/MediaRemoteAdapter"
/bin/cp "${BIN_DIR}/Notchda" "${CONTENTS_DIR}/MacOS/Notchda"
/bin/cp "${PROJECT_DIR}/Config/Info.plist" "${CONTENTS_DIR}/Info.plist"
/bin/cp -R "${PROJECT_DIR}/.build/mediaremote-adapter/MediaRemoteAdapter.framework" \
    "${CONTENTS_DIR}/Resources/MediaRemoteAdapter/MediaRemoteAdapter.framework"
/bin/cp "${PROJECT_DIR}/.build/mediaremote-adapter/MediaRemoteAdapterTestClient" \
    "${CONTENTS_DIR}/Resources/MediaRemoteAdapter/MediaRemoteAdapterTestClient"
/bin/cp "${PROJECT_DIR}/Vendor/MediaRemoteAdapter/mediaremote-adapter.pl" \
    "${CONTENTS_DIR}/Resources/MediaRemoteAdapter/mediaremote-adapter.pl"
/bin/cp "${PROJECT_DIR}/Vendor/MediaRemoteAdapter/LICENSE" \
    "${CONTENTS_DIR}/Resources/MediaRemoteAdapter/LICENSE"

if [[ ! -f "${PROJECT_DIR}/.build/AppIcon.icns" || "${PROJECT_DIR}/scripts/render-icon.swift" -nt "${PROJECT_DIR}/.build/AppIcon.icns" ]]; then
    env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" \
        /usr/bin/swift -module-cache-path "${MODULE_CACHE}" \
        "${PROJECT_DIR}/scripts/render-icon.swift" "${PROJECT_DIR}/.build/AppIcon.icns"
fi
/bin/cp "${PROJECT_DIR}/.build/AppIcon.icns" "${CONTENTS_DIR}/Resources/AppIcon.icns"

CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
/usr/bin/codesign --force --deep --sign "${CODESIGN_IDENTITY}" "${APP_DIR}"

echo "Built ${APP_DIR}"
