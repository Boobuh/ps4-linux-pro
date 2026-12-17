#!/usr/bin/env bash
# From Mac: push mts bzImage onto Orbis GoldHEN FTP boot slots (full RW via Orbis FS).
# Usage: bash scripts/ftp-activate-neocine-mts.sh [host] [port]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/downloads/ps4-linux-baikal/bzImage-neocine-1.1-mts"
[[ -f "$SRC" ]] || { echo "missing $SRC" >&2; exit 1; }
HOST="${1:-10.0.1.11}"
PORT="${2:-2121}"
ID=neocine-1.1-mts
SZ=$(stat -f%z "$SRC" 2>/dev/null || stat -c%s "$SRC")
echo "FTP activate $ID ($SZ) → $HOST:$PORT"

curl -fsS --connect-timeout 8 "ftp://$HOST:$PORT/" >/dev/null

TMP=$(mktemp)
printf '%s\n' "$ID" >"$TMP"
for slot in /data/linux/boot /user/system/boot; do
  echo "→ $slot/bzImage"
  curl -T "$SRC" "ftp://$HOST:$PORT$slot/bzImage"
  # Named cache + kernel-id: GoldHEN sometimes 550 on create under /user — overwrite-only is enough for Boot.
  curl -T "$SRC" "ftp://$HOST:$PORT$slot/bzImage-${ID}" || echo "  (skip named cache on $slot)"
  curl -T "$TMP" "ftp://$HOST:$PORT$slot/ps4-kernel-id.txt" || echo "  (skip kernel-id create on $slot — bzImage overwrite is enough)"
done
rm -f "$TMP"
echo "OK — open PS4 Linux app → Boot. Expect uname -r = 5.4.247-neocine-1.1-mts + eth0"
