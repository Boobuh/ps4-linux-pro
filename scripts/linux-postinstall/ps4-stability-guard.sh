#!/bin/bash
# PS4 Arch stability guard (ps4-stability-guard.timer, every 20 s): kill heavy apps when memory is
# critical or dm Buffer I/O errors appear. Installed by harden-psxitarch-stability-ps4.sh, guarded by
# ps4-ui-boot-heal.sh.
#
# NEVER-AGAIN (2026-12-23, journal of the 2026-12-22 23:26 freeze): this used `pkill -9 -f
# 'dd if=/dev/zero|…|Discord|chromium|…'`. -f matches the FULL command line, and earlyoom's command line
# contains its own `--prefer "(…|Discord|discord|chromium|…)"` → the guard SIGKILLed earlyoom every time
# memory got low (6× that boot), so nothing stopped the slide while WoW rebuilt its shader cache with
# Battle.net open → hard freeze. Now every match is checked against a protected-process list first.
set -uo pipefail

PROTECT='^(earlyoom|systemd|systemd-.*|sshd|jwm|Xorg|NetworkManager|wpa_supplicant|dhcpcd|bluetoothd|pulseaudio|ps4-stability-g.*)$'

# kill_matching <pgrep -f regex>: SIGKILL matching processes, never a protected one or ourselves.
kill_matching() {
  local pid comm n=0
  for pid in $(pgrep -f -- "$1" 2>/dev/null); do
    [[ "$pid" == "$$" || "$pid" == "$PPID" ]] && continue
    comm=$(cat "/proc/$pid/comm" 2>/dev/null) || continue
    [[ "$comm" =~ $PROTECT ]] && continue
    kill -9 "$pid" 2>/dev/null && n=$((n + 1))
  done
  echo "$n"
}

MEM_AVAIL_KB=$(awk '/MemAvailable:/{print $2}' /proc/meminfo)
# ~250 MiB floor. Battle.net first: its CEF holds ~1.4 GiB and WoW keeps running without it once
# signed in (it is meant to exit after Play anyway).
if [[ "${MEM_AVAIL_KB:-999999}" -lt 256000 ]]; then
  k=$(kill_matching 'Battle\.net\.exe|dd if=/dev/zero|updater_bootstrap|Discord|chromium|Cursor\.AppImage')
  logger -t ps4-stability "low memory (${MEM_AVAIL_KB} kB) — killed ${k} heavy process(es)"
fi
if dmesg -T 2>/dev/null | tail -n 80 | grep -qiE 'Buffer I/O error|I/O error.*dm-|lost async page write|Ext[234]-fs error'; then
  kill_matching 'updater_bootstrap|Discord|chromium|Cursor\.AppImage|pacman' >/dev/null
  sync || true
  mount -o remount,ro / 2>/dev/null || true
  logger -t ps4-stability "storage I/O errors — remounted / ro and killed writers"
fi
exit 0
