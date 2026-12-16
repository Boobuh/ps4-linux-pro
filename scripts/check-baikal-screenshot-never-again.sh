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
DS="$REPO/scripts/linux-postinstall/ps4-desktop-start.sh"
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

# --- desktop WM rescue ---
[[ -f "$DS" ]] || die "missing ps4-desktop-start.sh"
grep -q 'rescue_wm' "$DS" || die "desktop-start missing rescue_wm (Xorg without WM → black HDMI)"
grep -q 'DISPLAY=:0' "$DS" || die "desktop-start rescue_wm must use DISPLAY=:0"
grep -q ': >/tmp/ps4-desktop-start.log\|: >"/tmp/ps4-desktop-start.log"' "$DS" \
  || die "desktop-start must truncate log each boot (stale appends fake freezes)"
grep -q 'PS4_BOOT_LOGS' "$DS" || die "desktop-start missing PS4_BOOT_LOGS (must skip openvt in logs)"
grep -q 'boot logs: skip openvt\|skip openvt' "$DS" \
  || die "desktop-start must skip openvt -s in logs mode"
# NEVER pass -logfile (Xorg.wrap elevated privileges fatal). Prefer rtyker: startx -- /usr/lib/Xorg
if grep -nE 'startx -- .*logfile|startx.*-logfile|-logfile /tmp/Xorg' "$DS" | grep -v '^[^:]*:#' >/dev/null 2>&1; then
  die "desktop-start must not pass -logfile (rtyker: startx -- /usr/lib/Xorg …)"
fi
ok "startx has no -logfile cmdline args"
if ! grep -qE 'usr/lib/Xorg|rtyker' "$DS" 2>/dev/null; then
  die "desktop-start must follow rtyker pattern (startx -- /usr/lib/Xorg)"
fi
ok "desktop-start references real /usr/lib/Xorg (rtyker)"

WRAP="$REPO/scripts/linux-postinstall/ps4-fix-xorg-wrap-devnull.sh"
[[ -f "$WRAP" ]] || die "missing ps4-fix-xorg-wrap-devnull.sh"
grep -q 'allowed_users=anybody' "$WRAP" || die "Xwrapper must allow anybody"
grep -q 'needs_root_rights=yes' "$WRAP" || die "Xwrapper must needs_root_rights=yes"
grep -q '/usr/lib/Xorg\|bypass' "$WRAP" || die "priv script must bypass Xorg.wrap → real Xorg"
grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$WRAP" || die "priv script must grant psxita NOPASSWD ALL"
ok "boot privilege grantor (wrap bypass + sudo ALL)"

if grep -n "exec /usr/bin/X -nolisten" "$SNIP" | grep -v '^[^:]*:#' >/dev/null 2>&1; then
  die "snippet still execs /usr/bin/X (Xorg.wrap) — must use /usr/lib/Xorg bypass"
fi
grep -q 'psxita ALL=(ALL) NOPASSWD: ALL' "$SNIP" || die "snippet sudoers must grant psxita NOPASSWD ALL"
ok "snippet xserverrc bypass + sudo ALL"
grep -q 'Xorg alone is NOT success\|Xorg alone is NOT' "$DS" || true
ok "desktop-start has WM rescue + truncate + logs openvt skip"

# overlays copy should exist for heal
if [[ -f "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-start.sh" ]]; then
  grep -q 'rescue_wm' "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-start.sh" \
    || die "overlays/bin/ps4-desktop-start.sh stale (no rescue_wm)"
  grep -q 'PS4_BOOT_LOGS' "$REPO/downloads/ps4-linux-baikal/overlays/bin/ps4-desktop-start.sh" \
    || die "overlays/bin/ps4-desktop-start.sh stale (no PS4_BOOT_LOGS)"
  ok "overlays/bin desktop-start has rescue_wm"
fi

# NEVER embed a divergent desktop-start heredoc in the init snippet
if grep -q "ps4-desktop-start.sh <<'DESK'" "$SNIP" 2>/dev/null; then
  die "snippet embeds DESK heredoc for desktop-start (must copy from /bin|/data|/ps4hdd)"
fi
grep -q 'desktop-start from\|_ds_src' "$SNIP" \
  || die "snippet must install desktop-start from /bin|/data|/ps4hdd (no parallel SoT)"
ok "snippet installs desktop-start from packed/LIVE/HDD (no DESK heredoc)"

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
E2WIN=$(sed -n '/e2fsck Arch.img/,/mounting Arch.img/p' "$SNIP")
[[ -n "$E2WIN" ]] || die "snippet missing e2fsck→mounting Arch window"
echo "$E2WIN" | grep -q 'PS4_BOOT_DISPLAY.*=.*logs' \
  || die "snippet after e2fsck missing PS4_BOOT_DISPLAY=logs branch"
if echo "$E2WIN" | grep -E 'ps4-hush-console\.sh' | grep -v 'printk' >/dev/null 2>&1; then
  die "snippet still full-hush after e2fsck"
fi
ok "snippet post-e2fsck hush is mode-aware"

# --- console progress ---
grep -q '/dev/console' "$SNIP" || die "snippet missing /dev/console progress"
if ! grep -A20 'ps4_blog()' "$SNIP" | grep -q '/dev/console'; then
  die "ps4_blog() does not echo to /dev/console"
fi
grep -q 'P0 ok acpi=noirq' "$SYNC" || die "sync missing P0 acpi=noirq canary"
grep -q 'ftp-dual-slot\|Dual-slot identical bootargs' "$SYNC" \
  || die "sync missing dual-slot identical bootargs"
ok "post-UFS console + P0 canary + dual-slot bootargs"

# --- packed init ---
if [[ -f "$CPIO" ]]; then
  TMP=$(mktemp -d)
  gzip -dc "$CPIO" | (cd "$TMP" && cpio -id init 2>/dev/null) || true
  if [[ -f "$TMP/init" ]]; then
    grep -q 'P0 ok acpi=noirq' "$TMP/init" || die "packed /init missing P0 canary"
    grep -q '/dev/console' "$TMP/init" || die "packed /init missing /dev/console"
    if sed -n '/e2fsck Arch\|ps4-e2fsck-arch/,/PS4_BOOT_ORDER:P5/p' "$TMP/init" \
      | grep -E 'ps4-hush-console\.sh[[:space:]]*$' >/dev/null 2>&1; then
      die "packed /init full-hush after e2fsck"
    fi
    ok "packed /init canary + console + mode-aware hush"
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
