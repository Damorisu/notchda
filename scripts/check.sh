#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
MODULE_CACHE="${PROJECT_DIR}/.build/ModuleCache"
SWIFTPM_OPTIONS=(
    --disable-sandbox
    --cache-path "${PROJECT_DIR}/.build/swiftpm-cache"
    --config-path "${PROJECT_DIR}/.build/swiftpm-config"
    --security-path "${PROJECT_DIR}/.build/swiftpm-security"
    --scratch-path "${PROJECT_DIR}/.build"
)

/bin/mkdir -p "${MODULE_CACHE}"
cd "${PROJECT_DIR}"
if ! env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build "${SWIFTPM_OPTIONS[@]}"; then
    echo "Initial build failed. Clearing stale module cache and retrying..."
    /bin/rm -rf "${MODULE_CACHE}"
    /bin/mkdir -p "${MODULE_CACHE}"
    env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
        swift build "${SWIFTPM_OPTIONS[@]}"
fi
BIN_DIR="$(env CLANG_MODULE_CACHE_PATH="${MODULE_CACHE}" SWIFTPM_MODULECACHE_OVERRIDE="${MODULE_CACHE}" \
    swift build "${SWIFTPM_OPTIONS[@]}" --show-bin-path)"
"${BIN_DIR}/Notchda" --self-check
