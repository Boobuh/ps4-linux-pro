#!/bin/bash
# Arch: hard return to Orbis if desktop never comes up.
# ALWAYS write durable FAILED health before reboot so next boot restores LKG.
# SSH alone is NOT success (that hid freezes). Use /run/ps4-ssh-hold to pause.
set -u
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
SEC=300
if [[ -f /ps4hdd/system/boot/ps4-boot-watchdog-sec.txt ]]; then
  read -r SEC </ps4hdd/system/boot/ps4-boot-watchdog-sec.txt || SEC=300
elif [[ -f /data/linux/boot/ps4-boot-watchdog-sec.txt ]]; then
  read -r SEC </data/linux/boot/ps4-boot-watchdog-sec.txt || SEC=300
elif [[ -f /etc/ps4-boot-watchdog-sec.txt ]]; then
  read -r SEC </etc/ps4-boot-watchdog-sec.txt || SEC=300
fi
[[ "$SEC" =~ ^[0-9]+$ ]] || SEC=300
# Enforce 5-minute class guardrail (never shorter than 240s via stale override)
(( SEC < 240 )) && SEC=300
(( SEC > 2400 )) && SEC=2400
# Mirror health to FTP-visible path
[ -e /data/linux/boot ] || mkdir -p /data/linux/boot 2>/dev/null || true
[ -e /ps4hdd/system/boot ] || mkdir -p /ps4hdd/system/boot 2>/dev/null || true
# shellcheck disable=SC1091
[[ -f /usr/local/lib/ps4-boot-paths.sh ]] && . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
[[ -f /bin/ps4-boot-paths.sh ]] && . /bin/ps4-boot-paths.sh 2>/dev/null || true
PS4_BOOT_HANDLER_SOURCED=1
[[ -f /usr/local/sbin/ps4-boot-handler.sh ]] && . /usr/local/sbin/ps4-boot-handler.sh 2>/dev/null || true
[[ -f /bin/ps4-boot-handler.sh ]] && . /bin/ps4-boot-handler.sh 2>/dev/null || true
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true

HDD=/ps4hdd/system/boot
# Touch path string for check-boot-log-sot (unified SoT via ps4_boot_log / ps4-boot-log.sh)
: "${PS4_BOOT_LOG:=$HDD/ps4-boot.log}"
wlog() {
  if command -v ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log watchdog "$*"
    return 0
  fi
  local _b
  for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
    [[ -x "$_b" ]] || continue
    PS4_BLOG_STAGE=watchdog PS4_BLOG_FORCE=1 "$_b" info "$*" >/dev/null 2>&1 || true
    return 0
  done
}
wlog "arch watchdog start sec=$SEC $(date -Is 2>/dev/null || date)"

hard_reboot_orbis() {
  wlog "TIMEOUT ${SEC}s — marking FAILED + rebooting to Orbis"
  [ -e "$HDD" ] || mkdir -p "$HDD" 2>/dev/null || true
  [ -e /var/lib/ps4-linux-boot ] || mkdir -p /var/lib/ps4-linux-boot 2>/dev/null || true
  [ -e /run/ps4-linux-boot ] || mkdir -p /run/ps4-linux-boot 2>/dev/null || true
  # shellcheck disable=SC1091
  . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
  if command -v ps4_health_set >/dev/null 2>&1; then
    ps4_health_set FAILED
  else
    [ -d "$HDD" ] && printf 'FAILED\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
    [ -d /ps4hdd/data/linux/boot ] && printf 'FAILED\n' >/ps4hdd/data/linux/boot/ps4-boot-health 2>/dev/null || true
    [ -d /data/linux/boot ] && printf 'FAILED\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
  fi
  printf 'watchdog-timeout\n' >"$HDD/ps4-arch-e2fsck-force" 2>/dev/null || true
  printf 'watchdog-timeout\n' >/data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
  echo "watchdog timeout $(date -Is 2>/dev/null || date)" >/var/lib/ps4-linux-boot/NEED_REPAIR
  echo "watchdog timeout $(date -Is 2>/dev/null || date)" >/run/ps4-linux-boot/failed
  if command -v ps4_boot_fail >/dev/null 2>&1; then
    ps4_boot_fail watchdog_timeout "Arch watchdog ${SEC}s no desktop"
  fi
  if [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]]; then
    /usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh fail "watchdog ${SEC}s no desktop" 2>/dev/null || true
  fi
  sync
  # NEVER bare echo >/proc/sysrq* (HDMI "can't create" spam)
  if [[ -x /bin/ps4-orbis-reboot.sh ]]; then
    /bin/ps4-orbis-reboot.sh || true
  elif [[ -x /usr/local/sbin/ps4-orbis-reboot.sh ]]; then
    /usr/local/sbin/ps4-orbis-reboot.sh || true
  else
    [[ -e /proc/sys/kernel/sysrq ]] && printf '1' >/proc/sys/kernel/sysrq || true
    [[ -e /proc/sysrq-trigger ]] && printf 'b' >/proc/sysrq-trigger || true
    sleep 2
    systemctl reboot -f 2>/dev/null || true
    reboot -f 2>/dev/null || true
    /bin/busybox reboot -f 2>/dev/null || true
    [[ -e /proc/sysrq-trigger ]] && printf 'c' >/proc/sysrq-trigger || true
  fi
}

for ((t=0; t<SEC; t++)); do
  if [[ -f /run/ps4-ssh-hold ]]; then
    wlog "ssh-hold at t=$t — not rebooting"
    sleep 1
    continue
  fi
  if [[ -f /run/ps4-boot-success ]]; then
    wlog "success marker at t=$t"
    exit 0
  fi
  # Real success = graphics/desktop (not mere sshd)
  if pgrep -x Xorg >/dev/null 2>&1; then
    touch /run/ps4-boot-success
    [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]] && \
      /usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh success >/dev/null 2>&1 &
    wlog "Xorg up at t=$t"
    exit 0
  fi
  if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1 || \
     pgrep -x xfce4-session >/dev/null 2>&1; then
    touch /run/ps4-boot-success
    [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]] && \
      /usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh success >/dev/null 2>&1 &
    wlog "desktop up at t=$t"
    exit 0
  fi
  sleep 1
done

hard_reboot_orbis
exit 1
