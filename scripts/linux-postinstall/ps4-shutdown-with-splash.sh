#!/usr/bin/env bash
# PS4_SUDO_ELEVATE
# Show boot-splash frames ~2s, then reboot or poweroff (Start menu Exit).
# No HDMI HPD / xrandr --off / force=on — only leave X and paint fb0.
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set -euo pipefail

ACTION="${1:-}"
case "$ACTION" in
reboot|poweroff) ;;
*)
  echo "usage: $0 reboot|poweroff" >&2
  exit 2
  ;;
esac

SPLASH_DIR="${PS4_BOOT_SPLASH_DIR:-/usr/share/ps4-linux/boot-splash}"
FBDEV="${PS4_FBDEV:-/dev/fb0}"
# ~2 seconds at ~4 fps (8 frames) — within the 1–3s ask
FRAMES="${PS4_SHUTDOWN_SPLASH_FRAMES:-8}"
FRAME_US="${PS4_SHUTDOWN_SPLASH_FRAME_US:-250000}"

fb_geom() {
  local w=0 h=0 bpp=32 stride=0 need=0
  if [[ -r /sys/class/graphics/fb0/virtual_size ]]; then
    IFS=',' read -r w h < /sys/class/graphics/fb0/virtual_size || true
  fi
  if [[ -z "${w:-}" || -z "${h:-}" || "$w" -le 0 || "$h" -le 0 ]]; then
    if [[ -r /sys/class/graphics/fb0/modes ]]; then
      local mode
      mode=$(head -1 /sys/class/graphics/fb0/modes 2>/dev/null || true)
      if [[ "$mode" =~ ([0-9]+)x([0-9]+) ]]; then
        w="${BASH_REMATCH[1]}"
        h="${BASH_REMATCH[2]}"
      fi
    fi
  fi
  [[ -r /sys/class/graphics/fb0/bits_per_pixel ]] && bpp=$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null || echo 32)
  [[ -r /sys/class/graphics/fb0/stride ]] && stride=$(cat /sys/class/graphics/fb0/stride 2>/dev/null || echo 0)
  w=${w:-0}; h=${h:-0}; bpp=${bpp:-32}; stride=${stride:-0}
  if [[ "$stride" -gt 0 && "$h" -gt 0 ]]; then
    need=$((stride * h))
  elif [[ "$w" -gt 0 && "$h" -gt 0 ]]; then
    need=$((w * h * (bpp / 8)))
  fi
  echo "${w} ${h} ${bpp} ${stride} ${need}"
}

unblank_fb() {
  echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
}

paint_raw() {
  local raw="$1" need="$2"
  [[ -r "$raw" && -n "$need" && "$need" -gt 0 ]] || return 1
  local sz
  sz=$(wc -c <"$raw" | tr -d ' ')
  [[ "$sz" == "$need" ]] || return 1
  unblank_fb
  dd if="$raw" of="$FBDEV" bs="$need" count=1 conv=fsync status=none 2>/dev/null || \
    dd if="$raw" of="$FBDEV" bs="$need" count=1 status=none 2>/dev/null || \
    cat "$raw" >"$FBDEV" 2>/dev/null || return 1
  return 0
}

paint_frame() {
  local fr="${1:-0}"
  [[ -e "$FBDEV" ]] || return 1
  local w h bpp stride need
  read -r w h bpp stride need < <(fb_geom)
  [[ "$need" -gt 0 ]] || need=8294400
  local idx raw
  idx=$(printf '%02d' "$(( fr % 12 ))")
  for raw in \
    "$SPLASH_DIR/ps4-arch-boot-splash-frame${idx}.fbraw" \
    "/data/linux/boot/ps4-arch-boot-splash-frame${idx}.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-frame${idx}.fbraw"
  do
    paint_raw "$raw" "$need" && return 0
  done
  for raw in \
    "$SPLASH_DIR/ps4-arch-boot-splash-frame00.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-frame00.fbraw" \
    "$SPLASH_DIR/ps4-arch-boot-splash-1080p.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-1080p.fbraw"
  do
    paint_raw "$raw" "$need" && return 0
  done
  return 1
}

sleep_frame() {
  if command -v usleep >/dev/null 2>&1; then
    usleep "$FRAME_US" 2>/dev/null || sleep 1
  elif [[ -x /bin/busybox ]]; then
    /bin/busybox usleep "$FRAME_US" 2>/dev/null || sleep 1
  else
    sleep 1
  fi
}

fbstatus_bin() {
  for _b in \
    /bin/ps4-fbstatus.sh \
    /usr/local/sbin/ps4-fbstatus.sh \
    /ps4hdd/system/boot/ps4-fbstatus.sh \
    /data/linux/boot/ps4-fbstatus.sh
  do
    [[ -x "$_b" ]] && { echo "$_b"; return 0; }
  done
  return 1
}

status_line_setup() {
  local msg="$1"
  local fb
  fb=$(fbstatus_bin) || return 0
  mkdir -p /run /etc/ps4-splash 2>/dev/null || true
  printf '%s\n' "$msg" >/run/ps4-boot-status 2>/dev/null || true
  # Durable hint if we return to Linux boot anim on same power cycle (Orbis→Boot).
  for _d in /ps4hdd/system/boot /data/linux/boot; do
    [[ -d "$_d" ]] && printf '%s\n' "$msg" >"$_d/ps4-boot-status-pending.txt" 2>/dev/null || true
  done
  "$fb" set "$msg" 2>/dev/null || true
  "$fb" 2>/dev/null || true
}

status_line_blit() {
  local fb
  fb=$(fbstatus_bin) || return 0
  "$fb" blit 2>/dev/null || true
}

# Mark intentional shutdown so boot splash refuse logic stays coherent next boot.
mkdir -p /run/ps4-linux-splash /ps4hdd/system/boot /data/linux/boot 2>/dev/null || true
echo shutdown >"/run/ps4-linux-splash/mode" 2>/dev/null || true
touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true

sync 2>/dev/null || true

# Softly leave desktop so fb0 can show (no HDMI force / modeset storms).
systemctl stop ps4-desktop.service 2>/dev/null || true
pkill -x jwm 2>/dev/null || true
pkill -x pcmanfm 2>/dev/null || true
pkill -x Xorg 2>/dev/null || true
# Brief settle so DRM releases the plane
sleep_frame

# Quiet console spam while painting
echo 0 >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 0 2>/dev/null || true
for v in /sys/class/vtconsole/vtcon*; do
  [[ -e "$v/bind" ]] && echo 0 >"$v/bind" 2>/dev/null || true
done
chvt 1 2>/dev/null || true
unblank_fb

case "$ACTION" in
reboot) _STATUS_MSG="Rebooting PS4" ;;
poweroff) _STATUS_MSG="Shutting Down PS4" ;;
*) _STATUS_MSG="Shutting Down PS4" ;;
esac
status_line_setup "$_STATUS_MSG"

fr=0
painted=0
while [[ "$fr" -lt "$FRAMES" ]]; do
  if paint_frame "$fr"; then
    painted=1
    status_line_blit
  fi
  fr=$((fr + 1))
  sleep_frame
done

# If no frames painted, still proceed — better reboot than hang on black desktop corpse
if [[ "$painted" -eq 0 ]]; then
  echo "ps4-shutdown-with-splash: no splash frames painted — continuing $ACTION" >&2
fi

sync 2>/dev/null || true

case "$ACTION" in
reboot)
  for _rb in /tmp/ps4-orbis-reboot.sh /usr/local/sbin/ps4-orbis-reboot.sh \
    /ps4hdd/system/boot/ps4-orbis-reboot.sh /data/linux/boot/ps4-orbis-reboot.sh \
    /bin/ps4-orbis-reboot.sh; do
    [[ -x "$_rb" ]] || continue
    bash "$_rb" && exit 0
  done
  systemctl reboot 2>/dev/null || reboot -f 2>/dev/null || true
  ;;
poweroff)
  # PS4: avoid bare halt that strands "System halted" — prefer Orbis return.
  for _rb in /tmp/ps4-orbis-reboot.sh /usr/local/sbin/ps4-orbis-reboot.sh \
    /ps4hdd/system/boot/ps4-orbis-reboot.sh; do
    [[ -x "$_rb" ]] || continue
    bash "$_rb" && exit 0
  done
  systemctl poweroff 2>/dev/null || poweroff 2>/dev/null || true
  ;;
esac

# If still alive, exit non-zero so caller notices
exit 1
