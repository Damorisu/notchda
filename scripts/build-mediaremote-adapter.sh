#!/bin/zsh

set -euo pipefail

SCRIPT_DIR="${0:A:h}"
PROJECT_DIR="${SCRIPT_DIR:h}"
SOURCE_DIR="${PROJECT_DIR}/Vendor/MediaRemoteAdapter"
OUTPUT_DIR="${1:-${PROJECT_DIR}/.build/mediaremote-adapter}"
FRAMEWORK_DIR="${OUTPUT_DIR}/MediaRemoteAdapter.framework"
FRAMEWORK_BINARY="${FRAMEWORK_DIR}/MediaRemoteAdapter"
TEST_CLIENT="${OUTPUT_DIR}/MediaRemoteAdapterTestClient"

/bin/rm -rf -- "${OUTPUT_DIR}"
/bin/mkdir -p "${FRAMEWORK_DIR}/Resources"

ADAPTER_SOURCES=(
    "${SOURCE_DIR}/src/adapter/env.m"
    "${SOURCE_DIR}/src/adapter/feedback.m"
    "${SOURCE_DIR}/src/adapter/get.m"
    "${SOURCE_DIR}/src/adapter/globals.m"
    "${SOURCE_DIR}/src/adapter/keys.m"
    "${SOURCE_DIR}/src/adapter/now_playing.m"
    "${SOURCE_DIR}/src/adapter/repeat.m"
    "${SOURCE_DIR}/src/adapter/seek.m"
    "${SOURCE_DIR}/src/adapter/send.m"
    "${SOURCE_DIR}/src/adapter/shuffle.m"
    "${SOURCE_DIR}/src/adapter/speed.m"
    "${SOURCE_DIR}/src/adapter/stream.m"
    "${SOURCE_DIR}/src/adapter/test.m"
    "${SOURCE_DIR}/src/private/MediaRemote.m"
    "${SOURCE_DIR}/src/utility/Debounce.m"
    "${SOURCE_DIR}/src/utility/helpers.m"
)

xcrun --sdk macosx clang \
    -dynamiclib \
    -fobjc-arc \
    -fvisibility=default \
    -arch arm64 \
    -arch x86_64 \
    -mmacosx-version-min=14.0 \
    -I"${SOURCE_DIR}/include" \
    -I"${SOURCE_DIR}/src" \
    -framework Foundation \
    -framework AppKit \
    -framework UniformTypeIdentifiers \
    -install_name "@rpath/MediaRemoteAdapter.framework/MediaRemoteAdapter" \
    -o "${FRAMEWORK_BINARY}" \
    "${ADAPTER_SOURCES[@]}"

/bin/cp "${PROJECT_DIR}/Config/MediaRemoteAdapter-Info.plist" "${FRAMEWORK_DIR}/Resources/Info.plist"

xcrun --sdk macosx clang \
    -fobjc-arc \
    -Wno-gnu-folding-constant \
    -arch arm64 \
    -arch x86_64 \
    -mmacosx-version-min=14.0 \
    -I"${SOURCE_DIR}/src/test" \
    -framework Foundation \
    -framework MediaPlayer \
    -o "${TEST_CLIENT}" \
    "${SOURCE_DIR}/src/test/main.m" \
    "${SOURCE_DIR}/src/test/NowPlayingTest.m"

/usr/bin/codesign --force --sign - "${FRAMEWORK_DIR}"
/usr/bin/codesign --force --sign - "${TEST_CLIENT}"

echo "Built ${FRAMEWORK_DIR}"
