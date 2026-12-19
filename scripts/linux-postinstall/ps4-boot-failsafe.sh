#!/usr/bin/env bash
# Fail-safe boot for psxitarch on PS4 — DURABLE across reboots.
#
# Why last time failed:
#  - /run/failed is wiped every boot → never saw "previous boot failed"
#  - Watchdog could not sleep/reboot (no busybox sleep) → 15s power hold
#  - LKG only covered fstab/xorg, not initramfs; never auto-restored
#
# Durable health on HDD (survives reboot):
#   /ps4hdd/system/boot/ps4-boot-health   BOOTING|SUCCESS|FAILED
#   /ps4hdd/system/boot/initramfs.cpio.gz.known-good
#   /var/lib/ps4-linux-boot/known-good/   config snapshot
set -u
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
run_sh() { /usr/bin/sudo -n "$@"; }

STORE=/var/lib/ps4-linux-boot/known-good
RUN=/run/ps4-linux-boot
MANIFEST="$STORE/MANIFEST"
LAST_OK="$STORE/LAST_SUCCESS"
HDD_BOOT=/ps4hdd/system/boot
DATA_BOOT=/data/linux/boot
HEALTH="$HDD_BOOT/ps4-boot-health"
NEED_REPAIR_DISK=/var/lib/ps4-linux-boot/NEED_REPAIR
U=psxita

umask 000
[[ -f /bin/ps4-boot-paths.sh ]] && . /bin/ps4-boot-paths.sh
[[ -f /usr/local/lib/ps4-boot-paths.sh ]] && . /usr/local/lib/ps4-boot-paths.sh
[[ -f /usr/local/sbin/ps4-boot-paths.sh ]] && . /usr/local/sbin/ps4-boot-paths.sh
PS4_BOOT_HANDLER_SOURCED=1
[[ -f /bin/ps4-boot-handler.sh ]] && . /bin/ps4-boot-handler.sh
[[ -f /usr/local/sbin/ps4-boot-handler.sh ]] && . /usr/local/sbin/ps4-boot-handler.sh
[[ -f /ps4hdd/system/boot/ps4-boot-handler.sh ]] && . /ps4hdd/system/boot/ps4-boot-handler.sh
if declare -F ps4_ensure_boot_tree >/dev/null 2>&1; then
  ps4_ensure_boot_tree
  ps4_ensure_dir "$STORE" "$RUN" /var/lib/ps4-linux-boot "$HDD_BOOT" "$DATA_BOOT"
else
  for _d in "$STORE" "$RUN" /var/lib/ps4-linux-boot "$HDD_BOOT" "$DATA_BOOT"; do
    [ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
  done
  chmod 0777 "$STORE" "$RUN" /var/lib/ps4-linux-boot "$HDD_BOOT" "$DATA_BOOT" 2>/dev/null || true
fi
mount -o remount,rw,errors=continue / 2>/dev/null || true
[[ -d "$HDD_BOOT" ]] || HDD_BOOT=$DATA_BOOT
HEALTH="$HDD_BOOT/ps4-boot-health"

# LOGGER-ONLY: SoT via ps4_boot_log / emitter — never echo >>ps4-boot.log
_fs_blog() {
  if ! command -v ps4_boot_log >/dev/null 2>&1; then
    # shellcheck disable=SC1091
    . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || . /bin/ps4-boot-paths.sh 2>/dev/null || true
  fi
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log failsafe "$*"
    return 0
  fi
  for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD_BOOT/ps4-boot-log.sh"; do
    [ -x "$_b" ] || continue
    PS4_BLOG_STAGE=failsafe PS4_BLOG_FORCE=1 "$_b" info "$*" >/dev/null 2>&1 || true
    return 0
  done
}

# Sticky last-good: NEVER overwritten by BOOTING (survives missing prev after switch_root).
health_write_last_good() {
  local st=$1
  [[ "$st" == "SUCCESS" ]] || return 0
  for _d in "$HDD_BOOT" "$DATA_BOOT" /var/lib/ps4-linux-boot /run; do
    [ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
    printf '%s\n' "$st" >"$_d/ps4-last-good-health" 2>/dev/null || true
    printf '%s\n' "$st" >"$_d/ps4-prev-boot-health" 2>/dev/null || true
  done
}

health_get() {
  # Prefer durable PREV from initramfs (saved before heal writes BOOTING).
  # NEVER-AGAIN 2026-12-18: reading live ps4-boot-health always saw BOOTING →
  # cmd_repair every Boot (~30s) even after SUCCESS (Boot H blame).
  # NEVER-AGAIN Boot I: /run/ps4-prev-boot-health not mirrored to newroot →
  # prev MISSING → repair + xorg-log-prep (~100s) every Boot.
  local st="" f
  for f in \
    /run/ps4-prev-boot-health \
    "$HDD_BOOT/ps4-prev-boot-health" \
    "$DATA_BOOT/ps4-prev-boot-health" \
    /var/lib/ps4-linux-boot/ps4-prev-boot-health \
    "$HDD_BOOT/ps4-last-good-health" \
    "$DATA_BOOT/ps4-last-good-health" \
    /var/lib/ps4-linux-boot/ps4-last-good-health \
    /run/ps4-last-good-health
  do
    [[ -f "$f" ]] || continue
    st=$(tr -d ' \n\r\t' <"$f" 2>/dev/null || true)
    [[ -n "$st" ]] && { printf '%s\n' "$st"; return 0; }
  done
  [[ -f "$HEALTH" ]] && tr -d ' \n\r\t' <"$HEALTH" || echo ""
}

health_set() {
  local st=$1
  if declare -F ps4_health_set >/dev/null 2>&1; then
    ps4_health_set "$st"
  elif declare -F ps4_write >/dev/null 2>&1; then
    ps4_ensure_dir "$(dirname "$HEALTH")" /var/lib/ps4-linux-boot
    [ -d /data/linux ] && ps4_ensure_dir "$DATA_BOOT"
    [ -d /ps4hdd/data ] && ps4_ensure_dir /ps4hdd/data/linux/boot
    ps4_write "$HEALTH" "$st"
    [ -d /data/linux/boot ] && ps4_write "$DATA_BOOT/ps4-boot-health" "$st"
    [ -d /ps4hdd/data/linux/boot ] && ps4_write /ps4hdd/data/linux/boot/ps4-boot-health "$st"
    ps4_write /var/lib/ps4-linux-boot/ps4-boot-health "$st"
  else
    for _d in "$(dirname "$HEALTH")" /var/lib/ps4-linux-boot; do
      [ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
    done
    [ -d /data/linux ] && { [ -e "$DATA_BOOT" ] || mkdir -p "$DATA_BOOT" >/dev/null 2>&1 || true; }
    chmod 0777 "$(dirname "$HEALTH")" /var/lib/ps4-linux-boot 2>/dev/null || true
    printf '%s\n' "$st" >"$HEALTH" 2>/dev/null || true
    [ -d "$DATA_BOOT" ] && printf '%s\n' "$st" >"$DATA_BOOT/ps4-boot-health" 2>/dev/null || true
    [ -d /ps4hdd/data/linux/boot ] && printf '%s\n' "$st" >/ps4hdd/data/linux/boot/ps4-boot-health 2>/dev/null || true
    printf '%s\n' "$st" >/var/lib/ps4-linux-boot/ps4-boot-health 2>/dev/null || true
  fi
  [[ "$st" == "SUCCESS" ]] && health_write_last_good SUCCESS
}

snapshot_list() {
  # NEVER restore live SoT scripts/units from LKG — Mac/heal updates would be
  # stomped every false-BOOTING repair (Boot I: old failsafe + hush sudo returned).
  cat <<'EOF'
/etc/fstab
/etc/X11/xorg.conf.d
/home/psxita/.xinitrc
/etc/systemd/system/ps4-zram-swap.service
/etc/systemd/system/ps4-boot-watchdog.service
/etc/systemd/system/ps4-early-ssh.service
/etc/systemd/system/ps4-dual-net.service
/usr/local/sbin/ps4-boot-watchdog-arch.sh
/usr/local/sbin/ps4-early-ssh.sh
/usr/local/sbin/enable-dual-net-ps4.sh
/usr/local/lib/ps4-net-failsafe.sh
EOF
}

# NEVER-AGAIN: heal masks splash for Boot logs; repair used to RESTORE the unit
# over the /dev/null mask → Arch painted frame00 and froze HDMI. Never snapshot
# splash; always re-mask when menu chose logs.
ps4_failsafe_logs_mode() {
  grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
  [[ -f /ps4hdd/system/boot/ps4-no-boot-anim ]] && return 0
  [[ -f /data/linux/boot/ps4-no-boot-anim ]] && return 0
  local _bd
  _bd=$(tr -d ' \n\r\t' </ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null | tr 'A-Z' 'a-z')
  [[ -z "$_bd" ]] && _bd=$(tr -d ' \n\r\t' </data/linux/boot/ps4-boot-display.txt 2>/dev/null | tr 'A-Z' 'a-z')
  case "$_bd" in logs|log|verbose|console|text) return 0 ;; esac
  return 1
}

ps4_failsafe_mask_splash() {
  systemctl stop ps4-boot-splash.service 2>/dev/null || true
  systemctl mask ps4-boot-splash.service 2>/dev/null || true
  ln -sf /dev/null /etc/systemd/system/ps4-boot-splash.service 2>/dev/null || true
  rm -f /etc/systemd/system/multi-user.target.wants/ps4-boot-splash.service \
    /etc/systemd/system/graphical.target.wants/ps4-boot-splash.service \
    /usr/lib/systemd/system/multi-user.target.wants/ps4-boot-splash.service 2>/dev/null || true
  [[ -x /usr/local/sbin/ps4-boot-splash.sh ]] && /usr/local/sbin/ps4-boot-splash.sh stop >/dev/null 2>&1 || true
  pkill -9 -f 'ps4-boot-splash' 2>/dev/null || true
  pkill -9 -f 'ps4-init-splash' 2>/dev/null || true
  touch /run/ps4-splash-stop /run/ps4-splash-closed /run/ps4-splash-frozen 2>/dev/null || true
  : >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true
  : >/data/linux/boot/ps4-no-boot-anim 2>/dev/null || true
  for _v in /sys/class/vtconsole/vtcon*; do
    [[ -e "$_v/bind" ]] && echo 1 >"$_v/bind" 2>/dev/null || true
  done
  echo "failsafe: masked boot splash (Boot logs / no-anim)"
}

hash_tree() {
  local path="$1"
  if [[ -d "$path" ]]; then
    find "$path" -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum 2>/dev/null || true
  elif [[ -f "$path" ]]; then
    sha256sum "$path" 2>/dev/null || true
  fi
}

cmd_snapshot() {
  echo "=== failsafe snapshot $(date -Is 2>/dev/null || date) ==="
  local tmp listf
  tmp=$(mktemp -d)
  listf=$(mktemp)
  # Avoid bash process-substitution (/dev/fd) — broken under initramfs chroot
  snapshot_list >"$listf"
  while IFS= read -r p; do
    [[ -z "$p" ]] && continue
    if [[ -e "$p" ]]; then
      ps4_ensure_dir "$tmp$(dirname "$p")"
      cp -a "$p" "$tmp$p" 2>/dev/null || true
    fi
  done <"$listf"
  rm -f "$listf"
  rm -rf "$STORE/files"
  ps4_ensure_dir "$STORE/files"
  cp -a "$tmp"/. "$STORE/files/" 2>/dev/null || true
  rm -rf "$tmp"
  {
    echo "timestamp=$(date -Is 2>/dev/null || date)"
    echo "hostname=$(hostname 2>/dev/null || echo ps4)"
    snapshot_list | while read -r p; do hash_tree "$p"; done
  } >"$MANIFEST"
  date -Is 2>/dev/null >"$LAST_OK" || date >"$LAST_OK"

  # LKG initramfs on HDD — next failed boot can roll back
  for src in "$DATA_BOOT/initramfs.cpio.gz" "$HDD_BOOT/initramfs.cpio.gz" /data/linux/boot/initramfs.cpio.gz; do
    if [[ -f "$src" && -s "$src" ]]; then
      cp -f "$src" "$HDD_BOOT/initramfs.cpio.gz.known-good" 2>/dev/null || \
        cp -f "$src" "$DATA_BOOT/initramfs.cpio.gz.known-good" 2>/dev/null || true
      # also keep bootargs
      [[ -f "${src%/*}/bootargs.txt" ]] && \
        cp -f "${src%/*}/bootargs.txt" "$HDD_BOOT/bootargs.txt.known-good" 2>/dev/null || true
      echo "LKG initramfs ← $src"
      break
    fi
  done

  health_set SUCCESS
  rm -f "$RUN/failed" "$RUN/repaired" "$NEED_REPAIR_DISK"
  # Clear boot-loop counter after a real desktop success
  printf '0\n' >"$HDD_BOOT/ps4-boot-loop-count" 2>/dev/null || true
  printf '0\n' >"$DATA_BOOT/ps4-boot-loop-count" 2>/dev/null || true
  echo "OK — known-good + health=SUCCESS"
}

cmd_repair() {
  echo "=== failsafe repair $(date -Is 2>/dev/null || date) ==="
  if [[ ! -d "$STORE/files" ]] || [[ ! -f "$MANIFEST" ]]; then
    echo "No known-good config snapshot yet — skip file restore"
  else
    local changed=0 listf
    listf=$(mktemp)
    snapshot_list >"$listf"
    while IFS= read -r p; do
      [[ -z "$p" ]] && continue
      local live="$p"
      local good="$STORE/files$p"
      [[ -e "$good" ]] || continue
      if [[ -d "$good" ]]; then
        if ! diff -rq "$good" "$live" >/dev/null 2>&1; then
          echo "RESTORE dir $p"
          ps4_ensure_dir "$(dirname "$live")"
          cp -a "$good"/. "$live"/ 2>/dev/null || cp -a "$good" "$live"
          changed=1
        fi
      else
        if [[ ! -f "$live" ]] || ! cmp -s "$good" "$live" 2>/dev/null; then
          echo "RESTORE file $p"
          ps4_ensure_dir "$(dirname "$live")"
          cp -a "$good" "$live"
          # NEVER-AGAIN: LKG often 666 from umask 000 → PID1 world-writable spam on HDMI
          case "$live" in
            /etc/systemd/system/*.service|/etc/systemd/system/*.timer|/etc/systemd/*.conf.d/*.conf)
              chmod 644 "$live" 2>/dev/null || true
              ;;
          esac
          changed=1
        fi
      fi
    done <"$listf"
    rm -f "$listf"
    # Always normalize unit modes after repair path (even if cmp said match — LKG may be 666)
    chmod 644 /etc/systemd/system/ps4-*.service /etc/systemd/system/ps4-*.timer 2>/dev/null || true
    find /etc/systemd -type f \( -name '99-ps4.conf' -o -name '99-ps4-*.conf' -o -name 'ps4-*.conf' \) -exec chmod 644 {} + 2>/dev/null || true
    if [[ "$changed" -eq 1 ]]; then
      echo "repaired $(date -Is 2>/dev/null || date)" >"$RUN/repaired"
      systemctl daemon-reload 2>/dev/null || true
      echo "OK — restored known-good configs"
    else
      echo "OK — configs already match known-good"
    fi
  fi

  # NEVER-AGAIN: do NOT restore initramfs/bootargs here.
  # Heal runs repair on every BOOTING leftover → stomped fresh Mac uploads with stale
  # LKG (and once rewrote bootargs to forbidden drm.edid_firmware). Config snapshot
  # restore above is enough; payload rollback is manual only.
  echo "SKIP initramfs/bootargs restore (configs-only repair — never stomp payload)"

  # Re-mask splash AFTER any config restore (old LKG used to unmask it).
  if ps4_failsafe_logs_mode; then
    ps4_failsafe_mask_splash
  fi

  mount -o remount,rw,errors=continue / 2>/dev/null || true
  [[ -x /usr/local/sbin/ps4-xorg-log-prep.sh ]] && run_sh /usr/local/sbin/ps4-xorg-log-prep.sh || true
}

cmd_mark_failed() {
  echo "${1:-boot failed}" >"$RUN/failed"
  health_set FAILED
  printf 'boot-failed\n' >"$HDD_BOOT/ps4-arch-e2fsck-force" 2>/dev/null || true
  printf 'boot-failed\n' >/data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
  ps4_ensure_dir /var/lib/ps4-linux-boot
  echo "${1:-boot failed}" >"$NEED_REPAIR_DISK"
  # Persist reason via unified handler when present
  if command -v ps4_boot_fail >/dev/null 2>&1; then
    ps4_boot_fail failsafe "${1:-boot failed}"
  else
    _fs_blog "FAIL: $*"
    [[ -x /usr/local/sbin/ps4-boot-splash.sh ]] && run_sh /usr/local/sbin/ps4-boot-splash.sh fail "$*" || true
  fi
}

cmd_boot() {
  ps4_ensure_dir "$RUN"
  if ! touch /etc/.ps4-failsafe-rw 2>/dev/null; then
    mount -o remount,rw,errors=continue / 2>/dev/null || true
  fi
  rm -f /etc/.ps4-failsafe-rw

  # FIRST: kill splash if Boot logs — before any repair that might race-paint HDMI
  if ps4_failsafe_logs_mode; then
    ps4_failsafe_mask_splash
  fi

  local prev
  prev=$(health_get)
  _fs_blog "previous health=$prev"

  # Previous boot never reached SUCCESS → restore LKG configs only (no splash/initramfs)
  if [[ "$prev" == "BOOTING" || "$prev" == "FAILED" ]] || \
     [[ -f "$NEED_REPAIR_DISK" ]] || [[ -f "$RUN/failed" ]]; then
    _fs_blog "incomplete/failed previous boot — repairing from known-good"
    cmd_repair
    rm -f "$NEED_REPAIR_DISK" "$RUN/failed"
  elif [[ -d "$STORE/files" && -f /etc/fstab && -f "$STORE/files/etc/fstab" ]]; then
    if ! cmp -s /etc/fstab "$STORE/files/etc/fstab" 2>/dev/null; then
      _fs_blog "fstab drifted — auto-repair"
      cmd_repair
    fi
  else
    _fs_blog "health ok — no repair"
  fi

  if ps4_failsafe_logs_mode; then
    ps4_failsafe_mask_splash
  fi

  # Mark this attempt; if we crash before success, next boot repairs
  health_set BOOTING
  # Boot-speed: xorg-log-prep → fix-permissions every boot was ~tens of seconds.
  # After a proven SUCCESS, desktop-pre already grants perms — skip here.
  if [[ "$prev" != "SUCCESS" ]]; then
    [[ -x /usr/local/sbin/ps4-xorg-log-prep.sh ]] && run_sh /usr/local/sbin/ps4-xorg-log-prep.sh || true
  else
    _fs_blog "skip xorg-log-prep (previous health=SUCCESS)"
  fi
}

cmd_success() {
  rm -f "$RUN/failed" "$NEED_REPAIR_DISK"
  cmd_snapshot
  [[ -x /usr/local/sbin/ps4-boot-splash.sh ]] && run_sh /usr/local/sbin/ps4-boot-splash.sh stop-ok || true
  touch /run/ps4-boot-success 2>/dev/null || true
}

case "${1:-}" in
boot) cmd_boot ;;
snapshot|success) cmd_success ;;
repair) cmd_repair ;;
fail) shift; cmd_mark_failed "$*" ;;
status)
  echo "health=$(health_get)"
  echo "NEED_REPAIR=$([[ -f $NEED_REPAIR_DISK ]] && echo yes || echo no)"
  echo "LKG_config=$([[ -d $STORE/files ]] && echo yes || echo no)"
  echo "LKG_initramfs=$([[ -f $HDD_BOOT/initramfs.cpio.gz.known-good ]] && echo yes || echo no)"
  ;;
*)
  echo "usage: $0 boot|success|repair|fail|status [msg]" >&2
  exit 2
  ;;
esac
exit 0
