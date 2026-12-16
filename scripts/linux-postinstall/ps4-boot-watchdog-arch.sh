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
(( SEC > 900 )) && SEC=900
# Mirror health to FTP-visible path
mkdir -p /data/linux/boot /ps4hdd/system/boot 2>/dev/null || true

LOG=/tmp/ps4-boot-watchdog.log
HDD=/ps4hdd/system/boot
exec >>"$LOG" 2>&1
echo "arch watchdog start sec=$SEC $(date -Is 2>/dev/null || date)"

hard_reboot_orbis() {
  echo "TIMEOUT ${SEC}s — marking FAILED + rebooting to Orbis"
  mkdir -p "$HDD" /var/lib/ps4-linux-boot /run/ps4-linux-boot 2>/dev/null || true
  printf 'FAILED\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
  printf 'FAILED\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
  echo "watchdog timeout $(date -Is 2>/dev/null || date)" >/var/lib/ps4-linux-boot/NEED_REPAIR
  echo "watchdog timeout $(date -Is 2>/dev/null || date)" >/run/ps4-linux-boot/failed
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
    echo "ssh-hold at t=$t — not rebooting"
    sleep 1
    continue
  fi
  if [[ -f /run/ps4-boot-success ]]; then
    echo "success marker at t=$t"
    exit 0
  fi
  # Real success = graphics/desktop (not mere sshd)
  if pgrep -x Xorg >/dev/null 2>&1; then
    touch /run/ps4-boot-success
    [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]] && \
      /usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh success >/dev/null 2>&1 &
    echo "Xorg up at t=$t"
    exit 0
  fi
  if pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1 || \
     pgrep -x xfce4-session >/dev/null 2>&1; then
    touch /run/ps4-boot-success
    [[ -x /usr/local/sbin/ps4-boot-failsafe.sh ]] && \
      /usr/bin/sudo -n /usr/local/sbin/ps4-boot-failsafe.sh success >/dev/null 2>&1 &
    echo "desktop up at t=$t"
    exit 0
  fi
  sleep 1
done

hard_reboot_orbis
exit 1
