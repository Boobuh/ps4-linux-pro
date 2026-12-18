#!/usr/bin/env bash
# NEVER-AGAIN — 2026-12-15 Boot-logs screenshot / no-signal regressions (Baikal Pro).
#
# 1) FORBIDDEN drm.edid_firmware= on cmdline (forced EDID blanked HDMI)
# 2) unconditional printk=0 + full hush after e2fsck → blank logs HDMI
# 3) silent post-UFS / missing P0 canary
# 4) desktop-start must rescue WM when Xorg up without jwm/mate
# 5) dual-slot identical bootargs writer
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
SYNC="$REPO/tools/ps4-linux-sync.swift"
# SoT moved: legacy desktop-start is a prep shim; X+WM lives in desktop-launch.
DS="$REPO/scripts/linux-postinstall/ps4-desktop-launch.sh"
DS_LEGACY="$REPO/scripts/linux-postinstall/ps4-desktop-start.sh"
BA="$REPO/downloads/ps4-linux-baikal/bootargs.txt"
CPIO=${1:-"$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"}
fail=0

die() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

# --- FORBIDDEN forced EDID on cmdline (bootargs lines only) ---
for f in "$SYNC" \
  "$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfig.cpp" \
  "$REPO/ps4-linux-launcher-app/linux-loader/src/LinuxBootConfigLite.cpp" \
  "$BA"
do
  [[ -f "$f" ]] || continue
  # Real bootargs: video=… drm.edid_firmware= or bare token in bootargs.txt
  if grep -nE 'video=HDMI[^"\\n]*drm\.edid_firmware=|drm\.edid_firmware=edid/1920x1080\.bin' "$f" \
    | grep -vE 'FORBIDDEN|NEVER-AGAIN|never put|blanked|Optional EDID|not on cmdline' >/dev/null 2>&1; then
    die "$(basename "$f") still embeds drm.edid_firmware= in bootargs"
  fi
done
ok "no drm.edid_firmware= in shipped bootargs strings"

if ! grep -A45 'func assertBaikalHdmiBootargs' "$SYNC" | grep -q 'drm.edid_firmware'; then
  die "assertBaikalHdmiBootargs must FORBID drm.edid_firmware="
fi
if ! grep -A45 'func assertBaikalHdmiBootargs' "$SYNC" | grep -q 'FORBIDDEN drm.edid\|has FORBIDDEN drm'; then
  die "assertBaikalHdmiBootargs missing FORBIDDEN edid check"
fi
ok "assertBaikal forbids edid_firmware"

# --- desktop WM rescue (SoT = desktop-launch; legacy start is prep shim) ---
[[ -f "$DS" ]] || die "missing ps4-desktop-launch.sh"
grep -qE 'Xorg up but no WM|falling back to jwm|SUCCESS WM' "$DS" \
  || die "desktop-launch missing WM rescue path (Xorg without WM → black HDMI)"
grep -q '/usr/lib/Xorg' "$DS" || die "desktop-launch must use real /usr/lib/Xorg"
grep -q 'vt1' "$DS" || die "desktop-launch must bind Xorg to vt1"
# Truncate / fresh log each boot
grep -qE ': >"\$LOG"|: >\$LOG|truncate|=== ' "$DS" \
  || die "desktop-launch must refresh log each boot (stale appends fake freezes)"
# NEVER pass startx -logfile (elevated privileges). Root Xorg -logfile /tmp is OK.
if grep -nE 'startx -- .*logfile|startx.*-logfile' "$DS" | grep -v '^[^:]*:#' >/dev/null 2>&1; then
  die "desktop-launch must not pass -logfile to startx (use /usr/lib/Xorg directly)"
fi
ok "desktop-launch uses /usr/lib/Xorg vt1 + WM rescue"
[[ -f "$DS_LEGACY" ]] || die "missing legacy ps4-desktop-start.sh shim"
grep -q 'desktop-pre' "$DS_LEGACY" || die "legacy desktop-start must hand off to desktop-pre"
ok "legacy desktop-start is prep shim"

WRAP="$REPO/scripts/linux-postinstall/ps4-fix-xorg-wrap-devnull.sh"
PRIV="$REPO/scripts/linux-postinstall/ps4-fix-permissions.sh"
[[ -f "$WRAP" ]] || die "missing ps4-fix-xorg-wrap-devnull.sh"
grep -qE 'allowed_users=anybody|ps4-fix-permissions' "$WRAP" || die "wrap must set Xwrapper anybody or call fix-permissions"
grep -qE '/usr/lib/Xorg|bypass|ps4-fix-permissions' "$WRAP" || die "priv script must bypass Xorg.wrap → real Xorg"
if ! grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$WRAP" && ! grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$PRIV"; then
  die "priv/fix-permissions must grant psxita NOPASSWD ALL"
fi
ok "boot privilege grantor (wrap bypass + sudo ALL)"

if grep -n "exec /usr/bin/X -nolisten" "$SNIP" | grep -v '^[^:]*:#' >/dev/null 2>&1; then
  die "snippet still execs /usr/bin/X (Xorg.wrap) — must use /usr/lib/Xorg bypass"
fi
if ! grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$SNIP" && ! grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$PRIV"; then
  die "snippet or fix-permissions must grant psxita NOPASSWD ALL"
fi
ok "snippet/permissions sudo ALL"

# overlays: launch SoT must be present for pack
if [[ -f "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-launch.sh" ]]; then
  grep -q '/usr/lib/Xorg' "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-launch.sh" \
    || die "overlays/bin/ps4-desktop-launch.sh stale (no /usr/lib/Xorg)"
  ok "overlays/bin desktop-launch has /usr/lib/Xorg"
fi

# NEVER embed a divergent desktop-start heredoc in the init snippet
if grep -q "ps4-desktop-start.sh <<'DESK'" "$SNIP" 2>/dev/null; then
  die "snippet embeds DESK heredoc for desktop-start (must copy from /bin|/data|/ps4hdd)"
fi
grep -q 'desktop-start from\|_ds_src' "$SNIP" \
  || die "snippet must install desktop-start from /bin|/data|/ps4hdd (no parallel SoT)"
ok "snippet installs desktop helpers from packed/LIVE/HDD (no DESK heredoc)"

# Agent guidelines must exist (agents read before boot/HDMI edits)
GUIDE="$REPO/docs/PS4-AGENT-NEVER-BREAK.md"
[[ -f "$GUIDE" ]] || die "missing docs/PS4-AGENT-NEVER-BREAK.md"
grep -q 'drm.edid_firmware' "$GUIDE" || die "guidelines missing edid forbid"
grep -q 'rescue_wm' "$GUIDE" || die "guidelines missing rescue_wm"
grep -q 'Dual-slot' "$GUIDE" || die "guidelines missing dual-slot rule"
ok "PS4-AGENT-NEVER-BREAK.md present"

# --- logs-mode: never silence console in heal / xorg-log-prep ---
if grep -n "dmesg -n 1" "$SNIP" | grep -v 'MODE\|anim\|else\|#' >/dev/null 2>&1; then
  # Allow dmesg -n 1 only inside non-logs branches
  if ! grep -B5 "dmesg -n 1" "$SNIP" | grep -qE 'logs|MODE|else|anim'; then
    die "snippet has unconditional dmesg -n 1 (silences logs HDMI)"
  fi
fi
# heal must not force printk=0 in logs
if grep -A3 'never-again Xorg/home heal' "$SNIP" | grep -q "printf '%s' '0'"; then
  if ! grep -A8 'never-again Xorg/home heal' "$SNIP" | grep -q 'PS4_BOOT_DISPLAY'; then
    die "heal still forces printk=0 without logs-mode guard"
  fi
fi
ok "heal/xorg-log-prep keep console in logs mode"

# --- logs-mode hush after e2fsck ---
[[ -f "$SNIP" ]] || { echo "FAIL: missing snippet"; exit 1; }
# Window: e2fsck of active slot → mount (dual-slot uses PS4_ROOT_IMG)
E2WIN=$(awk '/e2fsck \$\{PS4_ROOT_IMG|ps4-e2fsck-arch\.sh/{p=1} p; /mounting \$\{PS4_ROOT_IMG/{if(p){exit}}' "$SNIP")
[[ -n "$E2WIN" ]] || die "snippet missing e2fsck→mounting root-image window"
echo "$E2WIN" | grep -qE 'PS4_BOOT_DISPLAY.*logs|\[ "\$\{PS4_BOOT_DISPLAY:-animation\}" = "logs" \]' \
  || die "snippet after e2fsck missing PS4_BOOT_DISPLAY=logs branch"
if echo "$E2WIN" | grep -E 'ps4-hush-console\.sh[[:space:]]*$' >/dev/null 2>&1; then
  die "snippet still bare hush after e2fsck (need logs|anim|printk argv)"
fi
ok "snippet post-e2fsck hush is mode-aware"

# --- console progress (unified logger — never raw printf to HDMI) ---
if ! grep -A25 'ps4_blog()' "$SNIP" | grep -q 'ps4-boot-log\.sh'; then
  die "ps4_blog() must route HDMI through ps4-boot-log.sh (unified style)"
fi
# Forbid raw console printf inside ps4_blog (half-wrap / no datetime)
if grep -A25 'ps4_blog()' "$SNIP" | grep -vE '^\s*#' | grep -qE 'printf.*/dev/console|>/dev/console'; then
  die "ps4_blog() still raw-prints /dev/console — use ps4-boot-log.sh"
fi
grep -q 'P0 ok acpi=noirq' "$SYNC" || die "sync missing P0 acpi=noirq canary"
grep -q 'ftp-dual-slot\|Dual-slot identical bootargs' "$SYNC" \
  || die "sync missing dual-slot identical bootargs"
ok "post-UFS unified blog + P0 canary + dual-slot bootargs"

# --- packed init ---
if [[ -f "$CPIO" ]]; then
  TMP=$(mktemp -d)
  gzip -dc "$CPIO" | (cd "$TMP" && cpio -id init 2>/dev/null) || true
  if [[ -f "$TMP/init" ]]; then
    grep -q 'P0 ok acpi=noirq' "$TMP/init" || die "packed /init missing P0 canary"
    grep -q 'ps4-boot-log\.sh' "$TMP/init" || die "packed /init missing unified ps4-boot-log.sh"
    if sed -n '/e2fsck Arch\|ps4-e2fsck-arch/,/PS4_BOOT_ORDER:P5/p' "$TMP/init" \
      | grep -E 'ps4-hush-console\.sh[[:space:]]*$' >/dev/null 2>&1; then
      die "packed /init full-hush after e2fsck"
    fi
    ok "packed /init canary + unified blog + mode-aware hush"
  fi
  rm -rf "$TMP"
fi

# SoT note
SOT="$REPO/downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER"
grep -qiE 'edid_firmware|forced EDID|no-signal' "$SOT" \
  || die "PS4-BOOT-ORDER must document FORBIDDEN drm.edid_firmware"
ok "SoT documents edid forbid"

if ((fail)); then
  echo "SCREENSHOT NEVER-AGAIN FAILED"
  exit 1
fi
echo "OK — screenshot/no-signal regressions gated"
exit 0
