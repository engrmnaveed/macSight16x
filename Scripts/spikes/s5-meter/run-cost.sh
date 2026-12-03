#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
#
# Runs the live cost matrix for spike S5, one status item at a time, each run quitting by
# itself. Prints one RESULT line per run, plus the CPU time WindowServer and ControlCenter
# used during the run (from `ps`, 10 ms resolution, shared with everything else on screen:
# indicative only).
#
#   Scripts/spikes/s5-meter/run-cost.sh [SECONDS]
#
# SECONDS is the measured time per run (default 60, at most 110). Each run adds 3 s to
# settle. Changes no setting and needs no permission.

set -o pipefail
cd "$(dirname "$0")" || exit 1

seconds=${1:-60}
swift build -c release >/dev/null || exit 1
bin="$(swift build -c release --show-bin-path)/s5-meter"

# CPU seconds of a system process, by exact name, or "-" if it cannot be read.
cpu_of() {
    local pid
    pid=$(pgrep -x "$1" | head -n 1)
    [ -n "$pid" ] || { echo "-"; return; }
    ps -o time= -p "$pid" | awk '{ n = split($1, a, ":"); if (n == 2) print a[1] * 60 + a[2]; else if (n == 3) print a[1] * 3600 + a[2] * 60 + a[3]; else print "-" }'
}

run() {
    local label="$1"
    shift
    local ws0 cc0 ws1 cc1 t0 t1 result
    ws0=$(cpu_of WindowServer)
    cc0=$(cpu_of ControlCenter)
    t0=$(date +%s)
    result=$("$bin" live --seconds "$seconds" "$@" | grep '^RESULT')
    t1=$(date +%s)
    ws1=$(cpu_of WindowServer)
    cc1=$(cpu_of ControlCenter)
    awk -v l="$label" -v r="$result" -v ws0="$ws0" -v ws1="$ws1" -v cc0="$cc0" -v cc1="$cc1" -v t="$((t1 - t0))" 'BEGIN {
        ws = (ws0 == "-" || ws1 == "-") ? "-" : sprintf("%.2f%%", (ws1 - ws0) / t * 100)
        cc = (cc0 == "-" || cc1 == "-") ? "-" : sprintf("%.2f%%", (cc1 - cc0) / t * 100)
        printf "%s | %s windowserver_core_pct=%s controlcenter_core_pct=%s\n", l, r, ws, cc
    }'
}

run "baseline" --interval 0 --state held
run "template 1s" --interval 1 --state held --vary
run "template 5s" --interval 5 --state held --vary
run "colored 1s" --style colored --interval 1 --state held --vary
run "colored 5s" --style colored --interval 5 --state held --vary
run "hybrid 1s" --style hybrid --interval 1 --state held --vary
run "hybrid 5s" --style hybrid --interval 5 --state held --vary
run "template 1s same drawing, new image" --interval 1 --state held
run "template 1s same image object" --interval 1 --state held --cache
run "template 1s skip unchanged" --interval 1 --state held --skip-unchanged
run "template 1s cross-fade" --interval 1 --state held --vary --fade
run "template 1s value text" --interval 1 --state held --vary --text
run "template 1s accessibility label every redraw" --interval 1 --state held --vary --label-every-redraw
run "baseline, repeat" --interval 0 --state held
run "template 1s, repeat" --interval 1 --state held --vary
run "template 5s, repeat" --interval 5 --state held --vary
