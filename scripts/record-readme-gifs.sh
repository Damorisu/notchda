#!/bin/zsh
set -euo pipefail

SCRIPT_NAME="${0:t}"
PROJECT_DIR="${0:A:h:h}"
APP="${PROJECT_DIR}/build/Notchda.app/Contents/MacOS/Notchda"
OUTPUT="${PROJECT_DIR}/docs/images"
FFMPEG=/opt/homebrew/bin/ffmpeg
DRY_RUN=0
SCREEN_WIDTH=1512
SCENES=()
usage() {
    echo "usage: $SCRIPT_NAME [--app EXECUTABLE] [--output DIR] [--dry-run] [--screen-width POINTS] [media volume tabs controls shelf]"
}
while (( $# )); do
    case "$1" in
        --app|--output|--screen-width)
            (( $# >= 2 )) || { usage >&2; exit 2; }
            case "$1" in
                --app) APP="$2" ;;
                --output) OUTPUT="$2" ;;
                --screen-width) SCREEN_WIDTH="$2" ;;
            esac
            shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --help|-h) usage; exit 0 ;;
        media|volume|tabs|controls|shelf) SCENES+=("$1"); shift ;;
        *) usage >&2; exit 2 ;;
    esac
done
[[ "$SCREEN_WIDTH" == <-> ]] && (( SCREEN_WIDTH >= 800 )) || { echo 'screen width must be at least 800 points' >&2; exit 2; }
(( ${#SCENES} )) || SCENES=(media volume tabs controls shelf)
ORIGIN_X=0
ORIGIN_Y=0
if (( ! DRY_RUN )); then
    [[ -x "$APP" ]] || { echo "App executable missing: $APP" >&2; exit 1; }
    [[ -x "$FFMPEG" ]] || { echo "ffmpeg missing: $FFMPEG" >&2; exit 1; }
    # Match the built-in-notch screen policy, falling back to the first display.
    INFO="$("$APP" --screen-info)"
    LINE="$(echo "$INFO" | /usr/bin/awk '/notch=[1-9]/ { print; found=1; exit } END { if (!found) exit 1 }')" || LINE="${${(f)INFO}[1]}"
    SCREEN_WIDTH="$(echo "$LINE" | /usr/bin/sed -nE 's/.*screenWidth=([0-9]+).*/\1/p')"
    ORIGIN_X="$(echo "$LINE" | /usr/bin/sed -nE 's/.*captureX=(-?[0-9]+).*/\1/p')"
    ORIGIN_Y="$(echo "$LINE" | /usr/bin/sed -nE 's/.*captureY=(-?[0-9]+).*/\1/p')"
    [[ "$SCREEN_WIDTH" == <-> && -n "$ORIGIN_X" && -n "$ORIGIN_Y" ]] || { echo 'Could not parse --screen-info' >&2; exit 1; }
    /bin/mkdir -p "$OUTPUT"
fi
X=$(( ORIGIN_X + (SCREEN_WIDTH - 800) / 2 ))
RECT="${X},${ORIGIN_Y},800,360"
APP_PID=''
WORK=''
cleanup() {
    if [[ -n "$APP_PID" ]]; then kill "$APP_PID" 2>/dev/null || true; fi
    if [[ -n "$WORK" ]]; then /bin/rm -rf "$WORK"; fi
}
trap cleanup EXIT INT TERM
if (( ! DRY_RUN )); then WORK="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/notchda-record.XXXXXX")"; fi
for SCENE in "${SCENES[@]}"; do
    case "$SCENE" in
        media) SECONDS_LONG=10 ;;
        volume) SECONDS_LONG=8 ;;
        tabs|shelf) SECONDS_LONG=7 ;;
        controls) SECONDS_LONG=9 ;;
    esac
    echo "${SCENE}: ${SECONDS_LONG}s, crop=${RECT}, output=${OUTPUT}/${SCENE}.gif"
    if (( DRY_RUN )); then continue; fi
    "$APP" --readme-demo "$SCENE" >"${WORK}/${SCENE}.log" 2>&1 &
    APP_PID=$!
    # The scene's first second is static; capture starts immediately after launch.
    /usr/sbin/screencapture -x -R"$RECT" -V"$SECONDS_LONG" "${WORK}/${SCENE}.mov"
    wait "$APP_PID"
    APP_PID=''
    "$FFMPEG" -hide_banner -loglevel error -y -i "${WORK}/${SCENE}.mov" \
        -filter_complex '[0:v]fps=20,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle' \
        -loop 0 "${OUTPUT}/${SCENE}.gif"
    BYTES="$(/usr/bin/stat -f %z "${OUTPUT}/${SCENE}.gif")"
    if (( BYTES > 5 * 1024 * 1024 )); then
        echo "${SCENE}.gif exceeds the 5 MB target (${BYTES} bytes)" >&2
    fi
done
