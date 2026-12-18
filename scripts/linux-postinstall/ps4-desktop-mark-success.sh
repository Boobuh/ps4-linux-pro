#!/bin/bash
# Background: wait for real X+WM then mark boot SUCCESS (root).
# Does not start X — ps4-desktop.service PAM session owns that.
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
HDD=/ps4hdd/system/boot
(
  for i in $(seq 1 90); do
    if pgrep -x Xorg >/dev/null 2>&1 \
      && { pgrep -x jwm >/dev/null 2>&1 || pgrep -x mate-session >/dev/null 2>&1 || pgrep -x openbox >/dev/null 2>&1; } \
      && { [ -S /tmp/.X11-unix/X0 ] || [ -S /tmp/.X11-unix/X1 ]; }; then
      # Refuse false success on wrap/-logfile fatals
      if [ -f /tmp/startx.log ] && grep -qE 'elevated privileges|Only console users|Fatal server error' /tmp/startx.log 2>/dev/null; then
        sleep 1
        continue
      fi
      touch /run/ps4-boot-success
      printf 'SUCCESS\n' >"$HDD/ps4-boot-health" 2>/dev/null || true
      printf 'SUCCESS\n' >/data/linux/boot/ps4-boot-health 2>/dev/null || true
      for _d in "$HDD" /data/linux/boot /var/lib/ps4-linux-boot /run; do
        mkdir -p "$_d" 2>/dev/null || true
        printf 'SUCCESS\n' >"$_d/ps4-last-good-health" 2>/dev/null || true
        printf 'SUCCESS\n' >"$_d/ps4-prev-boot-health" 2>/dev/null || true
      done
      echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] mark-success: X+WM at ${i}s" >>"$HDD/ps4-boot.log" 2>/dev/null || true
      if [ -x /usr/local/sbin/ps4-boot-splash.sh ]; then
        /usr/local/sbin/ps4-boot-splash.sh stop-ok >/dev/null 2>&1 || true
      fi
      if [ -x /usr/local/sbin/ps4-boot-failsafe.sh ]; then
        /usr/local/sbin/ps4-boot-failsafe.sh success >/dev/null 2>&1 &
      fi
      exit 0
    fi
    sleep 1
  done
  echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date)] [desktop] mark-success: no X+WM after 90s" >>"$HDD/ps4-boot.log" 2>/dev/null || true
) &
exit 0
