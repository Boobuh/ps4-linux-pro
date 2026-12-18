#!/usr/bin/env bash
# Contract: one durable boot log SoT — writers must not invent separate files.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
fail=0
say() { echo "$*"; }
bad() { echo "FAIL: $*"; fail=1; }

BP="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
[[ -f "$BP" ]] || { echo "missing $BP"; exit 1; }

need() {
  local f=$1 pat=$2 msg=$3
  [[ -f "$f" ]] || { bad "missing $f ($msg)"; return; }
  if ! grep -qE "$pat" "$f"; then
    bad "$msg ($f !~ /$pat/)"
  fi
}

forbid() {
  local f=$1 pat=$2 msg=$3
  [[ -f "$f" ]] || return 0
  if grep -nE "$pat" "$f" | grep -vE '^\s*#' | grep -v 'symlink|legacy|SoT|alias|compat|DEPRECATED' | grep -q .; then
    # Allow comments mentioning old names; forbid live writers
    if grep -nE "$pat" "$f" | grep -vE '^\s*#|symlink|legacy|SoT|alias|compat|DEPRECATED|ps4-boot\.log' | grep -qE "$pat"; then
      bad "$msg"
      grep -nE "$pat" "$f" | head -5
    fi
  fi
}

say "== unified boot log SoT =="
need "$BP" 'PS4_BOOT_LOG=' "boot-paths must define SoT path"
need "$BP" 'ps4_boot_log\(\)' "boot-paths must export ps4_boot_log"
need "$BP" 'ps4_boot_log_ensure' "boot-paths must ensure SoT + 0666 perms"
need "$BP" 'ps4_boot_log_aliases' "boot-paths must alias legacy names"
need "$BP" 'ps4_boot_log_begin_linux' "boot-paths must begin_linux merge orphans→SoT"
need "$BP" 'Welcome To Linux!' "begin_linux must guarantee Welcome To Linux! first"
need "$REPO/scripts/linux-postinstall/ps4-boot-log.sh" 'ps4_blog_welcome' "boot-log must define welcome helper"
need "$REPO/scripts/linux-postinstall/ps4-boot-log.sh" 'Welcome To Linux!' "boot-log welcome string must be exact"
need "$REPO/scripts/linux-postinstall/ps4-boot-log.sh" 'ps4_blog_welcome' "replay/start-logs must call welcome first"
need "$BP" 'ps4_boot_log_make_symlink' "boot-paths must symlink aliases (no second body)"
need "$BP" 'ps4-startx\.log' "aliases must include startx/heal legacy names"
need "$BP" 'chmod 0666' "SoT must force world r/w (0666)"

# Forbid dual-append to Arch /data (creates a second inode on loop root)
for f in \
  "$BP" \
  "$REPO/scripts/linux-postinstall/ps4-boot-log.sh" \
  "$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh" \
  "$REPO/scripts/linux-postinstall/ps4-init-splash.sh" \
  "$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh" \
  "$REPO/scripts/linux-postinstall/ps4-orbis-reboot.sh" \
  "$REPO/scripts/linux-postinstall/ps4-arch-grow-online.sh" \
  "$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
do
  [[ -f "$f" ]] || continue
  if grep -nE '>>\s*/data/linux/boot/ps4-boot\.log|ps4_append\s+/data/linux/boot/ps4-boot\.log|tee -a.*"\$LOG".*LOG_DATA|tee -a \$LOG >>\$LOG_DATA' "$f" \
    | grep -vE '^\s*#|symlink|legacy|SoT|alias|merge|orphan|make_symlink|ln -s' | grep -q .; then
    bad "dual-write to /data/linux/boot/ps4-boot.log forbidden: $f"
    grep -nE '>>\s*/data/linux/boot/ps4-boot\.log|ps4_append\s+/data/linux/boot/ps4-boot\.log|tee -a.*"\$LOG"' "$f" | head -5
  fi
done

# Core writers → SoT
for f in \
  ps4-boot-log.sh \
  ps4-e2fsck-arch.sh \
  ps4-init-splash.sh \
  ps4-boot-watchdog.sh \
  ps4-boot-watchdog-arch.sh \
  ps4-orbis-reboot.sh \
  ps4-boot-failsafe.sh \
  ps4-desktop-pre.sh \
  ps4-desktop-launch.sh \
  ps4-desktop-ensure.sh \
  ps4-fbstatus.sh
do
  need "$REPO/scripts/linux-postinstall/$f" 'ps4-boot\.log' "$f must reference unified ps4-boot.log"
done

need "$REPO/scripts/lib/ps4-boot-opt.sh" 'PS4_BOOT_LOG' "boot-opt must use PS4_BOOT_LOG SoT"
# BootTrace routes through Ps4Log (SoT path lives in Ps4Log.c)
need "$REPO/ps4-linux-launcher-app/linux-loader/src/BootTrace.c" 'ps4_log_(write|run_start)' "BootTrace must call Ps4Log"
need "$REPO/ps4-linux-launcher-app/linux-loader/src/Ps4Log.c" 'ps4-boot\.log' "Ps4Log.c must write Orbis lines to SoT"
need "$REPO/scripts/linux-postinstall/ps4-startx-once.sh" 'ps4-boot\.log' "startx-once must log to SoT only"
# startx/perms must not dual-write /tmp *.log (attempt markers OK)
if grep -nE '/tmp/ps4-startx\.log|/tmp/ps4-boot\.log' "$REPO/scripts/linux-postinstall/ps4-startx-once.sh" \
  "$REPO/scripts/linux-postinstall/ps4-fix-permissions.sh" 2>/dev/null | grep -q .; then
  bad "boot helpers must not write /tmp side logs"
fi
# Heal must not truncate SoT
if grep -nE ':[[:space:]]*>"\$HEAL_LOG"|:[[:space:]]*>/ps4hdd/system/boot/ps4-init-heal' \
  "$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet" 2>/dev/null | grep -q .; then
  bad "init heal must not truncate heal/SoT log"
fi
# Heal lines must go through stamped _he (never bare "heal: …")
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
if [[ -f "$SNIP" ]]; then
  need "$SNIP" '_he\(\)' "init heal must define stamped _he()"
  if grep -nE 'echo[[:space:]]+"heal:' "$SNIP" 2>/dev/null | grep -vE '^\s*#' | grep -q .; then
    bad "init heal must not echo bare heal: lines (use _he)"
  fi
fi
# Callers must not dump helper stdout into SoT (bare OK/state=)
for f in ps4-desktop-pre.sh ps4-desktop-polish.sh ps4-desktop-ensure.sh; do
  p="$REPO/scripts/linux-postinstall/$f"
  if grep -nE 'jwmrc-failsafe\.sh[^|]*>>.*ps4-boot\.log' "$p" 2>/dev/null | grep -vE '^\s*#' | grep -q .; then
    bad "$f must not redirect jwmrc-failsafe into ps4-boot.log"
  fi
done

# Truncate of legacy desktop-start / fail logs is forbidden (wipes SoT via symlink)
for f in ps4-desktop-start.sh ps4-desktop-pre.sh ps4-desktop-launch.sh; do
  p="$REPO/scripts/linux-postinstall/$f"
  if grep -nE '>\s*"?\$HDD/ps4-desktop-start\.log|>\s*/ps4hdd/system/boot/ps4-desktop-start\.log|:[[:space:]]*>.*desktop-start' "$p" 2>/dev/null \
    | grep -vE '^\s*#|>>' | grep -q .; then
    bad "$f truncates desktop-start.log (would wipe SoT via symlink)"
    grep -nE '>\s*"?\$HDD/ps4-desktop-start|:[[:space:]]*>.*desktop-start' "$p" | head -5
  fi
done

# Watchdog must not rotate SoT (EARLY /run log rotate is OK)
WD="$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh"
if grep -q 'NEVER rotate/truncate unified SoT' "$WD"; then
  :
elif grep -n 'rotated' "$WD" | grep -vE 'EARLY|/run/' | grep -q .; then
  bad "watchdog must not rotate unified SoT"
fi

# Overlay must not be the only stale copy of watchdog (postinstall SoT preferred)
need "$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh" 'ps4_wd_should_handoff' "postinstall watchdog must be real handoff WD"
need "$REPO/scripts/linux-postinstall/ps4-boot-watchdog.sh" 'ps4-boot\.log' "postinstall watchdog must log to SoT"

if [[ "$fail" -ne 0 ]]; then
  echo "check-boot-log-sot: FAILED"
  exit 1
fi
echo "check-boot-log-sot: OK"
exit 0
