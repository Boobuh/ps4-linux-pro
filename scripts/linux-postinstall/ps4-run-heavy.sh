#!/usr/bin/env bash
# Run a heavy GUI app with nice/ionice and optional MemoryMax.
# Usage: ps4-run-heavy [MemoryMax] -- command args...
#
# On this PS4 kernel, systemd-run --user --scope often fails:
#   Couldn't move process to cgroup ... Permission denied / Input/output error
# so we always fall back to nice/ionice when the scope cannot start.
set -euo pipefail
MEM="${1:-768M}"
shift || true
[[ "${1:-}" == "--" ]] && shift
if [[ $# -lt 1 ]]; then
  echo "Usage: ps4-run-heavy [768M] -- /path/to/app args..." >&2
  exit 2
fi
if findmnt -n -o OPTIONS / 2>/dev/null | grep -q '\bro\b'; then
  echo "Root is read-only (disk errors). Not starting heavy app." >&2
  exit 1
fi
AVAIL=$(awk '/MemAvailable:/{print $2}' /proc/meminfo)
if [[ "${AVAIL:-0}" -lt 200000 ]]; then
  echo "Not enough free memory to start safely." >&2
  exit 1
fi

# Priority (2026-12-22): defaults keep heavy apps polite (nice 10, idle I/O). Foreground games set
# PS4_HEAVY_NICE=0 PS4_HEAVY_IOCLASS=2 — WoW at nice 10 + idle I/O lost CPU to background tasks
# and stalled zone/texture loads behind any other disk user.
NICE="${PS4_HEAVY_NICE:-10}"
IOCLASS="${PS4_HEAVY_IOCLASS:-3}"
run_plain() {
  exec nice -n "$NICE" ionice -c"$IOCLASS" "$@"
}

# Prefer a memory-scoped unit when cgroup move works; otherwise plain nice.
if command -v systemd-run >/dev/null 2>&1; then
  HIGH="$MEM"
  if [[ "$MEM" =~ ^([0-9]+)([KMG])$ ]]; then
    n="${BASH_REMATCH[1]}"; u="${BASH_REMATCH[2]}"
    HIGH="$(( n * 85 / 100 ))${u}"
  fi
  # Do NOT exec: need fallback when scope create fails (common on Baikal/PS4).
  if systemd-run --user --scope \
      -p "MemoryMax=$MEM" -p "MemoryHigh=$HIGH" \
      --nice="$NICE" \
      -- "$@" 2>/tmp/ps4-run-heavy-systemd.err; then
    exit 0
  fi
  echo "ps4-run-heavy: systemd-run scope failed — falling back to nice/ionice" >&2
  cat /tmp/ps4-run-heavy-systemd.err >&2 2>/dev/null || true
fi
run_plain "$@"
