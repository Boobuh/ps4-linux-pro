#!/usr/bin/env bash
# NEVER-AGAIN: pre-emount strip of `if command -v ps4_splash_*` left orphan else/fi → kill init → panic.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
IMG="$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"
[[ -f "$IMG" ]] || { echo "SKIP no initramfs"; exit 0; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
gzip -dc "$IMG" | (cd "$TMP" && cpio -id init 2>/dev/null)
fail=0
python3 - "$TMP/init" <<'PY'
import sys
lines=open(sys.argv[1]).read().splitlines()
pre=[]
for i,l in enumerate(lines):
    if l.strip().startswith("emount /proc"):
        pre=list(enumerate(lines[:i],1)); break
orph=[(n,l) for n,l in pre if "ps4_splash_clear_for_new_boot" in l and "command -v" not in l]
els=[(n,l) for n,l in pre if l.strip() in ("else","fi")]
if orph or els:
    print("FAIL: pre-emount orphan splash clear/else/fi (will panic)")
    for n,l in (orph+els)[:10]:
        print(f"  {n}: {l}")
    sys.exit(1)
print("OK — no pre-emount splash orphan that kills init")
PY
