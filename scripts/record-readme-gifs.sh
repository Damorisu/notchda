#!/bin/zsh
set -euo pipefail

SCRIPT_NAME="${0:t}"
PROJECT_DIR="${0:A:h:h}"
APP="${PROJECT_DIR}/build/Notchda.app/Contents/MacOS/Notchda"
OUTPUT="${PROJECT_DIR}/docs/images"
CONVERTER="${PROJECT_DIR}/scripts/make-gif.swift"
RECORDINGS=""
DRY_RUN=0
SCREEN_WIDTH=1512
# One canvas for every scene: 238 pt home body + notch header + shadow room.
CAPTURE_WIDTH=800
CAPTURE_HEIGHT=360
GIF_WIDTH=720
GIF_HEIGHT=324
SCENES=()
usage() {
    echo "usage: $SCRIPT_NAME [--app EXECUTABLE] [--output DIR] [--recordings DIR] [--dry-run] [--screen-width POINTS] [media volume tabs controls shelf calendar devices viz]"
}
while (( $# )); do
    case "$1" in
        --app|--output|--screen-width|--recordings)
            (( $# >= 2 )) || { usage >&2; exit 2; }
            case "$1" in
                --recordings) RECORDINGS="$2" ;;
                --app) APP="$2" ;;
                --output) OUTPUT="$2" ;;
                --screen-width) SCREEN_WIDTH="$2" ;;
            esac
            shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --help|-h) usage; exit 0 ;;
        media|volume|tabs|controls|shelf|calendar|devices|viz) SCENES+=("$1"); shift ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ "$SCREEN_WIDTH" == <-> ]] && (( SCREEN_WIDTH >= 800 )) || { echo 'screen width must be at least 800 points' >&2; exit 2; }
(( ${#SCENES} )) || SCENES=(media volume tabs controls shelf calendar devices viz)
ORIGIN_X=0
ORIGIN_Y=0
if (( ! DRY_RUN )); then
    [[ -f "$CONVERTER" ]] || { echo "GIF converter missing: $CONVERTER" >&2; exit 1; }
    /bin/mkdir -p "$OUTPUT"
fi
if (( ! DRY_RUN )) && [[ -z "$RECORDINGS" ]]; then
    [[ -x "$APP" ]] || { echo "App executable missing: $APP" >&2; exit 1; }
    # Match the built-in-notch screen policy, falling back to the first display.
    INFO="$("$APP" --screen-info)"
    LINE="$(echo "$INFO" | /usr/bin/awk '/notch=[1-9]/ { print; found=1; exit } END { if (!found) exit 1 }')" || LINE="${${(f)INFO}[1]}"
    SCREEN_WIDTH="$(echo "$LINE" | /usr/bin/sed -nE 's/.*screenWidth=([0-9]+).*/\1/p')"
    ORIGIN_X="$(echo "$LINE" | /usr/bin/sed -nE 's/.*captureX=(-?[0-9]+).*/\1/p')"
    ORIGIN_Y="$(echo "$LINE" | /usr/bin/sed -nE 's/.*captureY=(-?[0-9]+).*/\1/p')"
    [[ "$SCREEN_WIDTH" == <-> && -n "$ORIGIN_X" && -n "$ORIGIN_Y" ]] || { echo 'Could not parse --screen-info' >&2; exit 1; }
fi
X=$(( ORIGIN_X + (SCREEN_WIDTH - CAPTURE_WIDTH) / 2 ))
RECT="${X},${ORIGIN_Y},${CAPTURE_WIDTH},${CAPTURE_HEIGHT}"
APP_PID=''
WORK=''
CURSOR_POSITION=()
cleanup() {
    if (( ${#CURSOR_POSITION} == 2 )); then "${WORK}/recording-cursor" "${CURSOR_POSITION[@]}" || true; fi
    if [[ -n "$APP_PID" ]]; then kill "$APP_PID" 2>/dev/null || true; fi
    if [[ -n "$WORK" ]]; then /bin/rm -rf "$WORK"; fi
}
trap cleanup EXIT INT TERM
if (( ! DRY_RUN )); then WORK="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/notchda-record.XXXXXX")"; fi
if (( ! DRY_RUN )); then /usr/bin/swiftc -module-cache-path "${WORK}/module-cache" "$CONVERTER" -o "${WORK}/make-gif"; fi
if (( ! DRY_RUN )) && [[ -z "$RECORDINGS" ]]; then
    /usr/bin/swiftc -module-cache-path "${WORK}/module-cache" "${PROJECT_DIR}/scripts/recording-cursor.swift" -o "${WORK}/recording-cursor"
    CURSOR_POSITION=(${=$("${WORK}/recording-cursor")})
fi
for SCENE in "${SCENES[@]}"; do
    case "$SCENE" in
        media) SECONDS_LONG=10 ;;
        volume) SECONDS_LONG=8 ;;
        tabs|shelf|calendar|devices) SECONDS_LONG=7 ;;
        viz) SECONDS_LONG=16 ;;
        controls) SECONDS_LONG=9 ;;
    esac
    echo "${SCENE}: ${SECONDS_LONG}s, crop=${RECT}, output=${OUTPUT}/${SCENE}.gif"
    if (( DRY_RUN )); then continue; fi
    if [[ -n "$RECORDINGS" ]]; then
        INPUT="${RECORDINGS}/${SCENE}.mov"
    else
        "$APP" --readme-demo "$SCENE" >"${WORK}/${SCENE}.log" 2>&1 &
        APP_PID=$!
        # Wait for the backdrop and panel before capturing any screen pixels.
        READY_SEEN=0
        for ATTEMPT in {1..200}; do
            if /usr/bin/grep -qx READY "${WORK}/${SCENE}.log"; then
                READY_SEEN=1
                break
            fi
            kill -0 "$APP_PID" 2>/dev/null || break
            /bin/sleep 0.05
        done
        if (( ! READY_SEEN )); then
            cat "${WORK}/${SCENE}.log" >&2
            echo "Demo did not become ready: $SCENE" >&2
            exit 1
        fi
        /usr/sbin/screencapture -x -R"$RECT" -V"$SECONDS_LONG" "${WORK}/${SCENE}.mov"
        wait "$APP_PID"
        APP_PID=''
        INPUT="${WORK}/${SCENE}.mov"
    fi
    "${WORK}/make-gif" "$INPUT" "${OUTPUT}/${SCENE}.gif" "$GIF_WIDTH" 15
    DIMENSIONS="$(/usr/bin/sips -g pixelWidth -g pixelHeight "${OUTPUT}/${SCENE}.gif")"
    ACTUAL_WIDTH="$(echo "$DIMENSIONS" | /usr/bin/awk '/pixelWidth:/ {print $2}')"
    ACTUAL_HEIGHT="$(echo "$DIMENSIONS" | /usr/bin/awk '/pixelHeight:/ {print $2}')"
    if [[ "$ACTUAL_WIDTH" != "$GIF_WIDTH" || "$ACTUAL_HEIGHT" != "$GIF_HEIGHT" ]]; then
        echo "${SCENE}: expected ${GIF_WIDTH}x${GIF_HEIGHT}px, got ${ACTUAL_WIDTH}x${ACTUAL_HEIGHT}px; use the shared capture canvas" >&2
        exit 1
    fi
    BYTES="$(/usr/bin/stat -f %z "${OUTPUT}/${SCENE}.gif")"
    if (( BYTES > 5 * 1024 * 1024 )); then
        echo "${SCENE}.gif exceeds the 5 MB target (${BYTES} bytes)" >&2
    fi
done
