#!/bin/bash
# Read-only process diagnostics. Does not capture audio or change app settings.
set -euo pipefail
if [[ "${1:-}" == --help ]]; then
    echo "Usage: $0 [Otosata PID]"
    echo 'Run on the affected Mac while monitoring. Saves diagnostics under /tmp.'
    exit 0
fi
pid="${1:-}"
if [[ -z "$pid" ]]; then
    candidates="$(pgrep -x Otosata || true)"
    if [[ -z "$candidates" ]]; then
        echo 'Otosata is not running.' >&2
        exit 1
    fi
    if [[ "$(printf '%s\n' "$candidates" | wc -l | tr -d ' ')" != 1 ]]; then
        echo 'Multiple Otosata processes found; specify a PID:' >&2
        ps -p "$(printf '%s' "$candidates" | tr '\n' ',')" -o pid,pcpu,comm >&2
        exit 1
    fi
    pid="$candidates"
fi
if [[ ! "$pid" =~ ^[0-9]+$ ]] || [[ "$(ps -p "$pid" -o comm= | awk -F/ '{print $NF}')" != Otosata ]]; then
    echo 'Specify the PID of an Otosata process.' >&2
    exit 1
fi
report="$(mktemp -d /tmp/otosata-performance-XXXXXX)"
{
    date -u '+%Y-%m-%dT%H:%M:%SZ'
    sw_vers
    sysctl hw.model hw.ncpu hw.memsize
    ps -p "$pid" -o pid,pcpu,rss,etime,comm
    binary="$(ps -p "$pid" -o comm=)"
    if [[ -f "$binary" ]]; then shasum -a 256 "$binary"; fi
} > "$report/environment.txt"
echo 'Measuring Otosata only (about 10 seconds, no audio capture)...'
top -l 4 -s 2 -pid "$pid" -stats pid,command,cpu,time,threads,mem > "$report/cpu.txt" &
cpu_job=$!
sample "$pid" 5 10 -file "$report/sample.txt" > "$report/sample-status.txt" 2>&1 &
sample_job=$!
failed=0
wait "$cpu_job" || failed=1
wait "$sample_job" || failed=1
echo "Report: $report"
if [[ "$failed" != 0 ]]; then
    echo 'Some diagnostics failed; see cpu.txt and sample-status.txt.' >&2
    exit 1
fi
