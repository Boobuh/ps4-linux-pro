#!/usr/bin/env bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# PS4 Arch boot splash — stable paint (no tear/flash).
# amdgpudrmfb tears if we rewrite /dev/fb0 mid-scan; so:
#   - exact-size frames only
#   - one atomic dd per frame
#   - unblank only if the FB is blanked — never rewrite blank/bind every frame
#   - never clear between frames
#   - ≤1 fps spinner (not 0.15s)
set -euo pipefail

SPLASH_DIR="${PS4_BOOT_SPLASH_DIR:-/usr/share/ps4-linux/boot-splash}"
STATE_DIR=/run/ps4-linux-splash
PIDFILE=$STATE_DIR/pid
MODEFILE=$STATE_DIR/mode
FBDEV="${PS4_FBDEV:-/dev/fb0}"
CHOSEN_FILE=$STATE_DIR/chosen-img

mkdir -p "$STATE_DIR"

fb_geom() {
  # prints: WIDTH HEIGHT BPP STRIDE NEED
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

fb_size() {
  local w h bpp stride need
  read -r w h bpp stride need < <(fb_geom)
  echo "${w} ${h}"
}

unblank_fb() {
  # Redundant blank=0 writes flash HDMI black on Baikal (same as hush sysw).
  [ -e /sys/class/graphics/fb0/blank ] || return 0
  [ "$(cat /sys/class/graphics/fb0/blank 2>/dev/null)" = "0" ] && return 0
  echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
}

pick_splash_img() {
  if [[ -n "${PS4_BOOT_SPLASH_IMG:-}" && -r "${PS4_BOOT_SPLASH_IMG}" ]]; then
    echo "$PS4_BOOT_SPLASH_IMG"
    return
  fi
  local w h
  read -r w h < <(fb_size)
  local tag=1080p
  if [[ "$h" -ge 2000 || "$w" -ge 3500 ]]; then
    tag=2160p
  elif [[ "$h" -ge 1300 || "$w" -ge 2400 ]]; then
    tag=1440p
  elif [[ "$h" -ge 900 || "$w" -ge 1600 ]]; then
    tag=1080p
  elif [[ "$h" -gt 0 || "$w" -gt 0 ]]; then
    tag=720p
  fi
  local candidates=(
    "$SPLASH_DIR/ps4-arch-boot-splash-${tag}.png"
    "/data/linux/boot/ps4-arch-boot-splash-${tag}.png"
    "/ps4hdd/system/boot/ps4-arch-boot-splash-${tag}.png"
    "$SPLASH_DIR/ps4-arch-boot-splash.png"
    "/data/linux/boot/ps4-arch-boot-splash.png"
    "/ps4hdd/system/boot/ps4-arch-boot-splash.png"
  )
  local c
  for c in "${candidates[@]}"; do
    if [[ -r "$c" ]]; then
      echo "splash pick fb=${w}x${h} tag=$tag file=$c" >"$STATE_DIR/pick.log" 2>/dev/null || true
      echo "$c"
      return
    fi
  done
  echo ""
}

paint_raw() {
  local raw="$1" need="$2"
  [[ -r "$raw" && -n "$need" && "$need" -gt 0 ]] || return 1
  local sz
  sz=$(wc -c <"$raw" | tr -d ' ')
  [[ "$sz" == "$need" ]] || return 1
  unblank_fb
  # Anim path: skip fsync — steady ~12fps; fsync stalls the spinner half the time.
  if [[ "${PS4_SPLASH_FAST:-0}" == "1" ]]; then
    dd if="$raw" of="$FBDEV" bs="$need" count=1 status=none 2>/dev/null || \
      cat "$raw" >"$FBDEV" 2>/dev/null || return 1
  else
    dd if="$raw" of="$FBDEV" bs="$need" count=1 conv=fsync status=none 2>/dev/null || \
      dd if="$raw" of="$FBDEV" bs="$need" count=1 status=none 2>/dev/null || \
      cat "$raw" >"$FBDEV" 2>/dev/null || return 1
  fi
  return 0
}

paint_splash() {
  local img="${1:-}"
  [[ -n "$img" && -r "$img" ]] || img=$(pick_splash_img)
  [[ -e "$FBDEV" ]] || return 1

  local w h bpp stride need
  read -r w h bpp stride need < <(fb_geom)
  [[ "$need" -gt 0 ]] || need=8294400

  local idx raw
  idx=$(printf '%02d' "$(( ${PS4_SPLASH_FRAME:-0} % 12 ))")
  # Animated frames ONLY — static 1080p.fbraw fallback froze the spinner on every tick
  for raw in \
    "$SPLASH_DIR/ps4-arch-boot-splash-frame${idx}.fbraw" \
    "/data/linux/boot/ps4-arch-boot-splash-frame${idx}.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-frame${idx}.fbraw"
  do
    if paint_raw "$raw" "$need"; then
      [[ -n "$img" ]] && echo "$img" >"$CHOSEN_FILE"
      return 0
    fi
  done
  # Last resort static (frame 0 / 1080p) — only when this idx missing
  for raw in \
    "$SPLASH_DIR/ps4-arch-boot-splash-frame00.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-frame00.fbraw" \
    "$SPLASH_DIR/ps4-arch-boot-splash-1080p.fbraw" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-1080p.fbraw"
  do
    if paint_raw "$raw" "$need"; then
      return 0
    fi
  done

  # PNG fallback only if no matching raw (slow; still one shot)
  [[ -n "$img" && -r "$img" ]] || return 1
  echo "$img" >"$CHOSEN_FILE"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$img" "$FBDEV" "$w" "$h" <<'PY' 2>/dev/null || return 1
import sys
img_path, fbdev, w, h = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
try:
    from PIL import Image
except ImportError:
    sys.exit(1)
im = Image.open(img_path).convert("RGB").resize((w, h), Image.LANCZOS)
px = im.tobytes("raw", "BGRX")
with open(fbdev, "wb", buffering=0) as f:
    f.write(px)
    f.flush()
PY
    unblank_fb
    return 0
  fi
  return 1
}

show_error_console() {
  local msg="${1:-boot failed}"
  echo fail >"$MODEFILE"
  if [[ -f "$PIDFILE" ]]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null || true
    rm -f "$PIDFILE"
  fi
  chvt 1 2>/dev/null || true
  clear 2>/dev/null || true
  printf '\n\n  *** PS4 Linux boot ERROR ***\n  %s\n\n' "$msg"
  journalctl -b -p err..alert --no-pager 2>/dev/null | tail -80 || dmesg | tail -80 || true
  printf '\n  (splash hidden — fix above, then: systemctl restart getty@tty1)\n\n'
}

cmd="${1:-start}"
case "$cmd" in
repaint-once)
  touch /run/ps4-anim-product-active 2>/dev/null || true
  export PS4_SPLASH_FAST=1
  PS4_SPLASH_FRAME=$(($(date +%s 2>/dev/null || echo 0) % 12)) paint_splash || true
  exit 0
  ;;
start)
  # Menu Boot logs → never paint Arch boot animation; desktop owns HDMI.
  _bd=$(tr -d ' \n\r\t' </ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null | tr 'A-Z' 'a-z')
  [[ -z "$_bd" ]] && _bd=$(tr -d ' \n\r\t' </data/linux/boot/ps4-boot-display.txt 2>/dev/null | tr 'A-Z' 'a-z')
  if [[ "$_bd" == "logs" || "$_bd" == "log" || "$_bd" == "verbose" || "$_bd" == "console" ]] || \
     grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null; then
    echo ok >"$MODEFILE"
    touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
    echo "splash start refused — Boot logs / no-anim (go to desktop)"
    exit 0
  fi
  # Resumable after initramfs handoff freeze (anim product clears durable close flags).
  if grep -q 'ps4_bootdisp=anim' /proc/cmdline 2>/dev/null; then
    touch /run/ps4-anim-product-active 2>/dev/null || true
    rm -f /ps4hdd/system/boot/ps4-splash-handoff.txt /data/linux/boot/ps4-splash-handoff.txt \
      /ps4hdd/system/boot/ps4-splash-closed /data/linux/boot/ps4-splash-closed 2>/dev/null || true
    rm -f /run/ps4-splash-closed /run/ps4-splash-frozen /run/ps4-splash-stop 2>/dev/null || true
  fi
  # NEVER restart if already exited/closed/failed (wipes text / fights Mate).
  _mode_now=$(cat "$MODEFILE" 2>/dev/null || true)
  if [[ "$_mode_now" == "ok" || "$_mode_now" == "fail" ]] || \
     [[ -f /run/ps4-splash-closed ]] || [[ -f /run/ps4-splash-frozen ]] || \
     [[ -f /run/ps4-boot-success ]] || [[ -f /run/ps4-linux-boot/failed ]]; then
    echo ok >"$MODEFILE"
    touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
    for _d in /ps4hdd/system/boot /data/linux/boot; do
      [ -e "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
    done
    echo "closed" >/ps4hdd/system/boot/ps4-splash-closed 2>/dev/null || true
    echo "splash start refused — already closed/exited/error"
    exit 0
  fi
  echo splash >"$MODEFILE"
  touch /run/ps4-anim-product-active 2>/dev/null || true
  mount -o remount,rw,errors=continue / 2>/dev/null || true
  printf '0 0 0 0\n' >/proc/sys/kernel/printk 2>/dev/null || true
  dmesg -n 0 2>/dev/null || true
  for v in /sys/class/vtconsole/vtcon*; do
    [[ -e "$v/bind" ]] || continue
    [[ "$(cat "$v/bind" 2>/dev/null)" == "0" ]] && continue
    echo 0 >"$v/bind" 2>/dev/null || true
  done
  unblank_fb
  umask 000
  mkdir -p /var/log /tmp
  chmod 1777 /tmp
  chmod 755 /var/log 2>/dev/null || true
  rm -f /var/log/Xorg.*.log /var/log/Xorg.*.log.old /tmp/Xorg.*.log /tmp/Xorg.*.log.old 2>/dev/null || true

  # First paint before stopping initramfs animator — avoids frozen handoff gap on HDMI.
  export PS4_SPLASH_FAST=1
  PS4_SPLASH_FRAME=0 paint_splash || true
  touch /run/ps4-splash-stop 2>/dev/null || true
  [[ -f /run/ps4-splash.pid ]] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true

  (
    set +e
    command -v renice >/dev/null 2>&1 && renice -n -15 -p $$ >/dev/null 2>&1 || true
    command -v ionice >/dev/null 2>&1 && ionice -c1 -n0 -p $$ >/dev/null 2>&1 || true

    # Subshell, not a function — `local` is invalid here (ShellCheck SC2168).
    w= h= bpp= stride= need= _spin_us=83333 fr=0 tick=0
    read -r w h bpp stride need < <(fb_geom)
    [[ "$need" -gt 0 ]] || need=8294400

    # Tmpfs frame cache — never read 8MB HDD fbraw inside the hot loop.
    _ram=/run/ps4-splash-frames
    mkdir -p "$_ram" 2>/dev/null || true
    _i= _idx= _raw= _best=
    for _i in $(seq 0 11); do
      _idx=$(printf '%02d' "$_i")
      _best=
      for _raw in \
        "$_ram/frame${_idx}.fbraw" \
        "$SPLASH_DIR/ps4-arch-boot-splash-frame${_idx}.fbraw" \
        "/data/linux/boot/ps4-arch-boot-splash-frame${_idx}.fbraw" \
        "/ps4hdd/system/boot/ps4-arch-boot-splash-frame${_idx}.fbraw"
      do
        [[ -r "$_raw" ]] || continue
        _best=$_raw
        break
      done
      [[ -n "$_best" ]] || continue
      if [[ "$_best" != "$_ram/frame${_idx}.fbraw" ]]; then
        cp -f "$_best" "$_ram/frame${_idx}.fbraw" 2>/dev/null || true
      fi
    done

    spin_paint() {
      local n=$1
      local idx
      idx=$(printf '%02d' "$(( n % 12 ))")
      local f="$_ram/frame${idx}.fbraw"
      [[ -r "$f" ]] || return 1
      paint_raw "$f" "$need"
    }

    spin_usleep() {
      local u=$1
      [[ "$u" -gt 0 ]] || return 0
      if command -v usleep >/dev/null 2>&1; then
        usleep "$u" 2>/dev/null && return 0
      fi
      if [[ -x /bin/busybox ]]; then
        /bin/busybox usleep "$u" 2>/dev/null && return 0
      fi
      sleep 1 2>/dev/null || true
    }

    while [[ -f "$MODEFILE" ]] && [[ "$(cat "$MODEFILE" 2>/dev/null)" == splash ]]; do
      if [[ -f /run/ps4-desktop-startup-splash-armed ]] || [[ -f /run/ps4-boot-success ]]; then
        echo ok >"$MODEFILE"
        break
      fi
      if [[ -f /run/ps4-splash-stop ]] && [[ ! -f /run/ps4-splash-frozen ]]; then
        echo ok >"$MODEFILE"
        break
      fi

      spin_paint "$fr" || PS4_SPLASH_FRAME=$fr paint_splash || true
      fr=$(( (fr + 1) % 12 ))
      tick=$((tick + 1))

      if [[ $((tick % 12)) -eq 0 ]]; then
        [[ -x /usr/local/sbin/ps4-hush-console.sh ]] && \
          /usr/local/sbin/ps4-hush-console.sh printk >/dev/null 2>&1 || true
      fi
      if [[ $((tick % 24)) -eq 0 ]] && [[ -x /usr/local/sbin/ps4-anim-hdmi-guard.sh ]]; then
        /usr/local/sbin/ps4-anim-hdmi-guard.sh >/dev/null 2>&1 || true
      fi
      # Heavy heals off the hot path (~4s) — grepping HDD every frame froze the spinner.
      if [[ $((tick % 48)) -eq 0 ]]; then
        for _sxlog in /tmp/startx.log /data/linux/boot/ps4-startx.log /ps4hdd/system/boot/ps4-startx.log; do
          [[ -r "$_sxlog" ]] || continue
          if grep -qE 'Only console users|/dev/null: Permission denied' "$_sxlog" 2>/dev/null; then
            [[ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]] && \
              /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh || true
            systemctl reset-failed ps4-desktop.service 2>/dev/null || true
            systemctl restart ps4-desktop.service 2>/dev/null || true
            break
          fi
        done
        if systemctl is-failed --quiet local-fs.target 2>/dev/null; then
          show_error_console "local-fs.target failed"
          exit 0
        fi
        if [[ -f /run/ps4-linux-boot/failed ]]; then
          show_error_console "$(cat /run/ps4-linux-boot/failed 2>/dev/null || echo boot failed)"
          exit 0
        fi
      fi

      spin_usleep "$_spin_us"
      [[ "$(cat "$MODEFILE" 2>/dev/null)" == splash ]] || break
    done
    rm -f "$PIDFILE" 2>/dev/null || true
  ) &
  echo $! >"$PIDFILE"
  ;;
stop|stop-ok)
  # Permanent close — later start must refuse
  echo ok >"$MODEFILE"
  [[ "$cmd" == "stop-ok" ]] && touch /run/ps4-boot-success 2>/dev/null || true
  touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
  mkdir -p /ps4hdd/system/boot /data/linux/boot 2>/dev/null || true
  echo "$cmd" >/ps4hdd/system/boot/ps4-splash-closed 2>/dev/null || true
  echo "$cmd" >/data/linux/boot/ps4-splash-closed 2>/dev/null || true
  if [[ -f "$PIDFILE" ]]; then
    _pid=$(cat "$PIDFILE" 2>/dev/null || true)
    # Graceful: mode=ok ends the loop; wait briefly, then SIGTERM/SIGKILL
    for _ in 1 2 3 4 5 6 7 8; do
      kill -0 "$_pid" 2>/dev/null || break
      if command -v usleep >/dev/null 2>&1; then usleep 100000
      else sleep 1; fi
    done
    if kill -0 "$_pid" 2>/dev/null; then
      kill "$_pid" 2>/dev/null || true
      if command -v usleep >/dev/null 2>&1; then usleep 100000; else sleep 1; fi
      kill -9 "$_pid" 2>/dev/null || true
    fi
    rm -f "$PIDFILE"
  fi
  # Also clear any leftover initramfs animator pid
  [[ -f /run/ps4-splash.pid ]] && kill "$(cat /run/ps4-splash.pid)" 2>/dev/null || true
  rm -f /run/ps4-splash.pid 2>/dev/null || true
  ;;
fail)
  shift || true
  echo fail >"$MODEFILE"
  touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
  mkdir -p /ps4hdd/system/boot /data/linux/boot /run/ps4-linux-boot 2>/dev/null || true
  echo "fail:$*" >/ps4hdd/system/boot/ps4-splash-closed 2>/dev/null || true
  echo "fail:$*" >/run/ps4-linux-boot/failed 2>/dev/null || true
  show_error_console "$*"
  ;;
*)
  echo "usage: $0 start|stop|stop-ok|fail [msg]" >&2
  exit 2
  ;;
esac
