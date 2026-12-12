#!/bin/zsh
# measure.sh <binary> <new.trace> <seconds> [--tpl 'Time Profiler'] -- <app args...>
# Direct execution + --attach avoids --launch resolving the bundle ID to an installed copy.
set -euo pipefail
if (( $# < 3 )); then
    print -u2 'usage: measure.sh <binary> <new.trace> <seconds> [--tpl template] -- <app args...>'
    exit 2
fi
perf_binary=${1:A}
perf_trace=${2:A}
perf_seconds=$3
shift 3
perf_template='Animation Hitches'
if [[ ${1:-} == --tpl ]]; then
    (( $# >= 2 )) || exit 2
    perf_template=$2
    shift 2
fi
[[ ${1:-} != -- ]] || shift
[[ -x $perf_binary && $perf_seconds == <-> && $perf_seconds -gt 0 ]] || exit 2
if [[ -e $perf_trace ]]; then
    print -u2 "Trace already exists: $perf_trace"
    exit 2
fi
mkdir -p "${perf_trace:h}"
# Keep stdin open for QA fixtures; never terminate unrelated app instances.
"$perf_binary" "$@" < <(sleep $((perf_seconds + 6))) > "${perf_trace%.trace}.app.log" 2>&1 &
perf_pid=$!
perf_record_pid=''
cleanup() {
    if [[ -n $perf_record_pid ]]; then
        kill "$perf_record_pid" 2>/dev/null || true
        wait "$perf_record_pid" 2>/dev/null || true
    fi
    kill "$perf_pid" 2>/dev/null || true
    wait "$perf_pid" 2>/dev/null || true
    # A different recording may still own these shared Instruments files.
    local perf_record_status=0
    pgrep -f '[x]ctrace record' >/dev/null 2>&1 || perf_record_status=$?
    if (( perf_record_status == 1 )); then
        local perf_temp_files=("${TMPDIR:-/tmp}"/instruments*.ktrace(N))
        (( ${#perf_temp_files} == 0 )) || rm -rf -- "${perf_temp_files[@]}"
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
sleep 0.2
kill -0 "$perf_pid"
print "pid=$perf_pid binary=$perf_binary" > "${perf_trace%.trace}.log"
xcrun xctrace record --template "$perf_template" --time-limit "${perf_seconds}s" \
    --output "$perf_trace" --attach "$perf_pid" >> "${perf_trace%.trace}.log" 2>&1 &
perf_record_pid=$!
wait "$perf_record_pid"
perf_record_pid=''
