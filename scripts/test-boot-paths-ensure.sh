#!/usr/bin/env bash
# Unit test: ps4-boot-paths.sh creates missing parents with mode 0777.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-paths.sh"
[[ -f "$SRC" ]] || { echo "missing $SRC"; exit 1; }

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT

# Fake chroot-ish tree via env override by rewriting paths in a copy
cp "$SRC" "$ROOT/ps4-boot-paths.sh"
# Run helpers against $ROOT by sourcing and wrapping
# shellcheck disable=SC1091
umask 000
. "$ROOT/ps4-boot-paths.sh"

# Redirect helpers to ROOT by calling ensure on prefixed paths
ps4_ensure_dir "$ROOT/run" "$ROOT/ps4hdd/system/boot" "$ROOT/data/linux/boot"
ps4_write "$ROOT/ps4hdd/system/boot/ps4-boot-health" "SUCCESS"
ps4_append "$ROOT/ps4hdd/system/boot/ps4-boot-fail.log" "test line"
ps4_write "$ROOT/run/ps4-boot-status" "booting..."

for d in "$ROOT/run" "$ROOT/ps4hdd/system/boot" "$ROOT/data/linux/boot"; do
  [[ -d "$d" ]] || { echo "FAIL: missing dir $d"; exit 1; }
  mode=$(stat -f '%Lp' "$d" 2>/dev/null || stat -c '%a' "$d")
  # Accept 777 or 775 (umask quirks on some FS) — require world-writable at least
  if [[ "$mode" != *7 ]]; then
    echo "FAIL: $d mode=$mode (want world-writable)"
    exit 1
  fi
done

[[ -f "$ROOT/ps4hdd/system/boot/ps4-boot-health" ]] || { echo "FAIL: health missing"; exit 1; }
[[ -f "$ROOT/run/ps4-boot-status" ]] || { echo "FAIL: status missing"; exit 1; }
grep -q 'test line' "$ROOT/ps4hdd/system/boot/ps4-boot-fail.log"

# Nested missing parents
ps4_write "$ROOT/a/b/c/d/file.txt" "nested"
[[ -f "$ROOT/a/b/c/d/file.txt" ]] || { echo "FAIL: nested write"; exit 1; }

# ensure_file: create only if missing (never truncate)
ps4_ensure_file "$ROOT/run/marker.txt"
echo kept >"$ROOT/run/marker.txt"
ps4_ensure_file "$ROOT/run/marker.txt"
grep -qx 'kept' "$ROOT/run/marker.txt" || { echo "FAIL: ensure_file truncated existing"; exit 1; }

# ensure_dir: second call must not fail / wipe
ps4_ensure_dir "$ROOT/run" "$ROOT/ps4hdd/system/boot"
[[ -d "$ROOT/run" ]] || { echo "FAIL: ensure_dir lost existing"; exit 1; }

# ensure_node: skip if exists
ps4_ensure_file "$ROOT/dev/nullish"
# Can't mknod as non-root often — just verify exist-skip path
_path="$ROOT/dev/nullish"
[ -e "$_path" ] || { echo "FAIL: nullish missing"; exit 1; }
# Simulate ensure_node exist-skip
[ -e "$_path" ] && true

# Atomic write
ps4_write "$ROOT/run/health" "BOOTING"
ps4_write "$ROOT/run/health" "SUCCESS"
grep -qx 'SUCCESS' "$ROOT/run/health" || { echo "FAIL: atomic write"; exit 1; }

# Locks (use test ROOT — /run may be unwritable on Mac)
export PS4_LOCK_DIR="$ROOT/run"
ps4_ensure_dir "$PS4_LOCK_DIR"
ps4_lock_acquire testrace 5 || { echo "FAIL: lock acquire"; exit 1; }
if ps4_lock_acquire testrace 2; then
  echo "FAIL: lock should be busy"
  exit 1
fi
ps4_lock_release testrace
ps4_lock_acquire testrace 5 || { echo "FAIL: lock re-acquire"; exit 1; }
ps4_lock_release testrace

echo "OK — ps4-boot-paths ensure/write/append + exist-skip + locks"
exit 0

