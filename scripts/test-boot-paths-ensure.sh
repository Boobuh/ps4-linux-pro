#!/usr/bin/env bash
# Unit test: ps4-boot-paths.sh ensure/write/append + unified boot log aliases.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SRC="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
[[ -f "$SRC" ]] || SRC="$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-boot-paths.sh"
[[ -f "$SRC" ]] || { echo "missing ps4-boot-paths.sh"; exit 1; }

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT

cp "$SRC" "$ROOT/ps4-boot-paths.sh"
# shellcheck disable=SC1091
umask 000
. "$ROOT/ps4-boot-paths.sh"

ps4_ensure_dir "$ROOT/run" "$ROOT/ps4hdd/system/boot" "$ROOT/data/linux/boot"
ps4_write "$ROOT/ps4hdd/system/boot/ps4-boot-health" "SUCCESS"
ps4_append "$ROOT/ps4hdd/system/boot/ps4-boot.log" "test line"
ps4_write "$ROOT/run/ps4-boot-status" "booting..."

for d in "$ROOT/run" "$ROOT/ps4hdd/system/boot" "$ROOT/data/linux/boot"; do
  [[ -d "$d" ]] || { echo "FAIL: missing dir $d"; exit 1; }
  mode=$(stat -f '%Lp' "$d" 2>/dev/null || stat -c '%a' "$d")
  if [[ "$mode" != *7 ]]; then
    echo "FAIL: $d mode=$mode (want world-writable)"
    exit 1
  fi
done

[[ -f "$ROOT/ps4hdd/system/boot/ps4-boot-health" ]] || { echo "FAIL: health missing"; exit 1; }
[[ -f "$ROOT/run/ps4-boot-status" ]] || { echo "FAIL: status missing"; exit 1; }
grep -q 'test line' "$ROOT/ps4hdd/system/boot/ps4-boot.log"

# Nested missing parents
ps4_write "$ROOT/a/b/c/d/file.txt" "nested"
[[ -f "$ROOT/a/b/c/d/file.txt" ]] || { echo "FAIL: nested write"; exit 1; }

ps4_ensure_file "$ROOT/run/marker.txt"
echo kept >"$ROOT/run/marker.txt"
ps4_ensure_file "$ROOT/run/marker.txt"
grep -qx 'kept' "$ROOT/run/marker.txt" || { echo "FAIL: ensure_file truncated existing"; exit 1; }

ps4_ensure_dir "$ROOT/run" "$ROOT/ps4hdd/system/boot"
[[ -d "$ROOT/run" ]] || { echo "FAIL: ensure_dir lost existing"; exit 1; }

ps4_ensure_file "$ROOT/dev/nullish"
_path="$ROOT/dev/nullish"
[ -e "$_path" ] || { echo "FAIL: nullish missing"; exit 1; }

ps4_write "$ROOT/run/health" "BOOTING"
ps4_write "$ROOT/run/health" "SUCCESS"
grep -qx 'SUCCESS' "$ROOT/run/health" || { echo "FAIL: atomic write"; exit 1; }

# Parent that cannot become a directory must not redirect (HDMI "can't create").
echo blocked >"$ROOT/not-a-dir"
miss_err=$(ps4_write "$ROOT/not-a-dir/ps4-boot-health" "BOOTING" 2>&1 || true)
[[ -z "$miss_err" ]] || { echo "FAIL: blocked parent printed: $miss_err"; exit 1; }
[[ ! -e "$ROOT/not-a-dir/ps4-boot-health" ]] || { echo "FAIL: wrote through blocked parent"; exit 1; }

# Stuck unwritable stamp must be replaced, not left as the old value.
echo "OLD" >"$ROOT/run/stuck-health"
chmod 444 "$ROOT/run/stuck-health"
ps4_write "$ROOT/run/stuck-health" "BOOTING"
grep -qx 'BOOTING' "$ROOT/run/stuck-health" || { echo "FAIL: stuck health not replaced"; exit 1; }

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

# Unified boot log aliases → same inode as SoT (no second body)
export PS4_BOOT_LOG="$ROOT/ps4hdd/system/boot/ps4-boot.log"
export PS4_BOOT_LOG_HDD="$PS4_BOOT_LOG"
export PS4_BOOT_LOG_DATA="$ROOT/data/linux/boot/ps4-boot.log"
mkdir -p "$ROOT/ps4hdd/system/boot" "$ROOT/data/linux/boot" "$ROOT/ps4hdd/data/linux/boot"
: >>"$PS4_BOOT_LOG"
# Seed a legacy separate file → must merge then symlink
echo "legacy-splash" >"$ROOT/ps4hdd/system/boot/ps4-splash.log"
# Orphan Arch mirror body → must merge + become symlink
echo "orphan-data" >"$PS4_BOOT_LOG_DATA"
ps4_boot_log_ensure
ps4_boot_log_aliases
grep -q 'legacy-splash' "$PS4_BOOT_LOG" || { echo "FAIL: alias did not merge legacy file"; exit 1; }
grep -q 'orphan-data' "$PS4_BOOT_LOG" || { echo "FAIL: orphan /data body not merged"; exit 1; }
[[ -L "$ROOT/ps4hdd/system/boot/ps4-splash.log" ]] || { echo "FAIL: splash not symlink"; exit 1; }
[[ -L "$ROOT/ps4hdd/system/boot/ps4-boot-console.log" ]] || { echo "FAIL: console not symlink"; exit 1; }
[[ -L "$ROOT/ps4hdd/system/boot/ps4-startx.log" ]] || { echo "FAIL: startx not symlink"; exit 1; }
[[ -L "$PS4_BOOT_LOG_DATA" ]] || { echo "FAIL: /data path must be symlink to SoT"; exit 1; }
[[ "$PS4_BOOT_LOG_DATA" -ef "$PS4_BOOT_LOG" ]] || { echo "FAIL: /data alias not same inode as SoT"; exit 1; }
mode=$(stat -f '%Lp' "$PS4_BOOT_LOG" 2>/dev/null || stat -c '%a' "$PS4_BOOT_LOG")
[[ "$mode" == "666" || "$mode" == "666"* ]] || [[ "$mode" == *6 ]] || { echo "FAIL: SoT mode=$mode want 666"; exit 1; }
ps4_boot_log grow "grow-ok"
grep -q '\[grow\] grow-ok' "$PS4_BOOT_LOG" || { echo "FAIL: ps4_boot_log line missing"; exit 1; }
# Symlink write lands on SoT
echo "via-alias" >>"$ROOT/ps4hdd/system/boot/ps4-desktop-start.log"
grep -q 'via-alias' "$PS4_BOOT_LOG" || { echo "FAIL: desktop-start alias write missed SoT"; exit 1; }
# One append only (no dual body growth)
before=$(wc -c <"$PS4_BOOT_LOG")
ps4_boot_log desktop "once-only"
after=$(wc -c <"$PS4_BOOT_LOG")
[[ "$after" -gt "$before" ]] || { echo "FAIL: SoT did not grow"; exit 1; }

echo "OK — ps4-boot-paths ensure/write/append + boot-log SoT aliases"
exit 0
