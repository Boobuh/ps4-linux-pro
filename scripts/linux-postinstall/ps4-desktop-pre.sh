#!/bin/bash
# Root prep + launch desktop (proven 2026-12-16).
# NEVER-AGAIN 2026-12-16:
#  - do NOT enable ps4-startx.service (Conflicts=getty) — no-signal hard freeze
#  - do NOT bare `exec startx` in .bash_profile — getty start-limit + black HDMI
#  - do NOT bind dummy vtcon — black HDMI while Arch SSH still works
#  - do NOT runuser/startx as psxita alone — DRM "Unable to retrieve master"
# Proven: root /usr/lib/Xorg :0 vt1 + jwm as psxita (see ps4-desktop-launch.sh)
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
HDD=/ps4hdd/system/boot
# Boot opt helpers (timeline + enable stamps) — NEVER-AGAIN 2026-12-16 slow prep
_BOOT_OPT=
_BOOT_OPT_SRC=
for _p in \
  "$(dirname "$0")/../lib/ps4-boot-opt.sh" \
  /usr/local/lib/ps4-boot-opt.sh \
  "$HDD/ps4-boot-opt.sh" \
  /home/psxita/dev/ps4-linux-pro/scripts/lib/ps4-boot-opt.sh
 do
  [[ -f "$_p" ]] || continue
  # shellcheck source=/dev/null
  source "$_p"
  _BOOT_OPT=1
  _BOOT_OPT_SRC=$_p
  break
done
unset _p
# Persist helper next to desktop-pre (heal/PKG uploads)
if [[ -n "${_BOOT_OPT_SRC:-}" ]]; then
  for _d in /usr/local/lib "$HDD"; do
    [ -e "$_d" ] || [ -d "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
  done
  install -m 0644 "$_BOOT_OPT_SRC" /usr/local/lib/ps4-boot-opt.sh 2>/dev/null \
    || cp -f "$_BOOT_OPT_SRC" /usr/local/lib/ps4-boot-opt.sh 2>/dev/null || true
  cp -f "$_BOOT_OPT_SRC" "$HDD/ps4-boot-opt.sh" 2>/dev/null || true
fi
unset _BOOT_OPT_SRC
mount -o remount,rw,errors=continue / 2>/dev/null || true
# Unified boot SoT — do not truncate; aliases join legacy filenames
if [[ -x /bin/ps4-boot-paths.sh ]] || [[ -f /usr/local/lib/ps4-boot-paths.sh ]]; then
  # shellcheck disable=SC1091
  . /bin/ps4-boot-paths.sh 2>/dev/null || . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
fi
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
: >>"$HDD/ps4-boot.log" 2>/dev/null || true
if [[ -n "${_BOOT_OPT:-}" ]]; then
  ps4_boot_timeline_start
  step() { ps4_boot_step "$*"; }
else
  step() {
    if command -v ps4_boot_log >/dev/null 2>&1; then
      ps4_boot_log desktop "desktop-pre: $*"
    else
      echo "[desktop] desktop-pre: $*" >>"$HDD/ps4-boot.log" 2>/dev/null || true
    fi
  }
fi
step "begin $(date -Is 2>/dev/null || date)"
sctl() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 15 systemctl "$@" 2>/dev/null || true
  else
    systemctl "$@" 2>/dev/null || true
  fi
}
# Safe next-boot speedups (no --now on NM; disable only)
sctl disable ntpdate.service
sctl mask ntpdate.service
sctl disable NetworkManager-wait-online.service

# NEVER-AGAIN 2026-12-16: systemctl mask getty@tty* persists across reboot.
# If desktop-launch then fails (I/O / VT), boot lands on kernel logs with no X and no login.
sctl unmask getty@tty1.service
sctl unmask getty@tty2.service
sctl unmask getty@tty3.service
rm -f /etc/systemd/system/getty@tty1.service /etc/systemd/system/getty@tty2.service /etc/systemd/system/getty@tty3.service 2>/dev/null || true
step "unmasked getty@tty1/2/3 (never leave masked)"

reclaim_fbcon() {
  # Bind real amdgpu fbcon only — never dummy (dummy-bound = black HDMI)
  # Nazky logs = printk 8 (not 6)
  printf '8' >/proc/sys/kernel/printk 2>/dev/null || true
  dmesg -n 8 2>/dev/null || true
  for v in /sys/class/vtconsole/vtcon*; do
    [ -e "$v/name" ] || continue
    case "$(cat "$v/name" 2>/dev/null)" in
      *dummy*) echo 0 >"$v/bind" 2>/dev/null || true ;;
      *'frame buffer'*) echo 1 >"$v/bind" 2>/dev/null || true ;;
    esac
  done
  echo 0 >/sys/class/graphics/fb0/blank 2>/dev/null || true
}

# Logs mode: reclaim HDMI text early
if grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null \
	|| [[ -f /ps4hdd/system/boot/ps4-no-boot-anim ]] \
	|| grep -qiE '^(logs|log)$' /ps4hdd/system/boot/ps4-boot-display.txt 2>/dev/null; then
  reclaim_fbcon
  step "reclaimed fbcon (logs mode, no dummy)"
fi

# Kill splash hard — it steals fb0 from getty/X
sctl stop ps4-boot-splash.service
sctl mask ps4-boot-splash.service
rm -f /etc/systemd/system/multi-user.target.wants/ps4-boot-splash.service 2>/dev/null || true
[ -x /usr/local/sbin/ps4-boot-splash.sh ] && /usr/local/sbin/ps4-boot-splash.sh stop >/dev/null 2>&1 || true
# PID-only kill — never pkill -f (matches this script)
for p in $(pidof ps4-boot-splash 2>/dev/null); do kill -9 "$p" 2>/dev/null || true; done
touch /run/ps4-splash-stop /run/ps4-splash-closed 2>/dev/null || true
: >/ps4hdd/system/boot/ps4-no-boot-anim 2>/dev/null || true

# Mask broken/dangerous units
ln -sf /dev/null /etc/systemd/system/ps4-desktop.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/ps4-desktop.service 2>/dev/null || true
ln -sf /dev/null /etc/systemd/system/ps4-startx.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/ps4-startx.service 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service 2>/dev/null || true

# Full permissions + xserverrc
if [ -x /usr/local/sbin/ps4-fix-permissions.sh ]; then
  /usr/local/sbin/ps4-fix-permissions.sh psxita || true
elif [ -x "$HDD/ps4-fix-permissions.sh" ]; then
  bash "$HDD/ps4-fix-permissions.sh" psxita || true
elif [ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]; then
  /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh psxita || true
elif [ -x "$HDD/ps4-fix-xorg-wrap-devnull.sh" ]; then
  bash "$HDD/ps4-fix-xorg-wrap-devnull.sh" psxita || true
fi
[ -x /usr/local/sbin/ps4-xorg-log-prep.sh ] && /usr/local/sbin/ps4-xorg-log-prep.sh || true

XBIN=/usr/lib/Xorg
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg /usr/lib/xorg-server/Xorg; do
  [ -x "$c" ] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF') XBIN=$c; break ;;
  esac
done
[ -n "$XBIN" ] && [ ! -e /usr/lib/Xorg ] && ln -sf "$XBIN" /usr/lib/Xorg 2>/dev/null || true
step "xbin=$XBIN"

# Install helpers
step "install helpers"
for src in \
  "$HDD/ps4-desktop-launch.sh" \
  /usr/local/sbin/ps4-desktop-launch.sh \
  "$HDD/ps4-startx-once.sh" \
  /usr/local/sbin/ps4-startx-once.sh
 do
  [ -f "$src" ] || continue
  case "$src" in
    *desktop-launch*)
      cp -f "$src" /usr/local/sbin/ps4-desktop-launch.sh
      chmod 755 /usr/local/sbin/ps4-desktop-launch.sh
      ;;
    *startx-once*)
      cp -f "$src" /home/psxita/.ps4-startx-once
      chmod 755 /home/psxita/.ps4-startx-once
      chown psxita:psxita /home/psxita/.ps4-startx-once
      ;;
  esac
done
# Prefer HDD launch script if present
[ -f "$HDD/ps4-desktop-launch.sh" ] && cp -f "$HDD/ps4-desktop-launch.sh" /usr/local/sbin/ps4-desktop-launch.sh && chmod 755 /usr/local/sbin/ps4-desktop-launch.sh

step "profile hooks (no bare exec startx)"
for pf in /home/psxita/.bash_profile /home/psxita/.profile; do
  cat >"$pf" <<'P'
# PS4: never bare exec startx (getty start-limit / black HDMI 2026-12-16)
[[ -f ~/.bashrc ]] && . ~/.bashrc
# Desktop is launched by ps4-desktop-launch.sh (root X + jwm). Profile is fallback only.
[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once
P
  chown psxita:psxita "$pf" 2>/dev/null || true
done

reclaim_fbcon
step "fbcon reclaim (frame buffer only)"

# Broken /etc/resolv.conf → ../run/systemd/resolve/stub-resolv.conf (file missing)
# makes blueman NAP popup: "Failed to apply network settings" / dnsmasq.
step "fix resolv.conf for NM (no dangling systemd-resolved stub)"
if [ -L /etc/resolv.conf ]; then
  _rt=$(readlink /etc/resolv.conf 2>/dev/null || true)
  case "$_rt" in
    *systemd/resolve*)
      rm -f /etc/resolv.conf
      if [ -f /run/NetworkManager/resolv.conf ]; then
        # Prefer concrete DNS file — avoid 127.0.0.53 stub without resolved
        if grep -q '127.0.0.53' /run/NetworkManager/resolv.conf 2>/dev/null; then
          printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf
        else
          cp -f /run/NetworkManager/resolv.conf /etc/resolv.conf
        fi
      else
        printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf
      fi
      ;;
  esac
elif [ ! -e /etc/resolv.conf ]; then
  printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >/etc/resolv.conf
fi
unset _rt

# NEVER-AGAIN: tray = TrayButtons only (+ language StatusIcon). Forbid blueman-tray,
# nm-applet, pasystray, lan/wifi/lightshot Dock applets (see docs/PS4-TRAY.md).
step "tray dock-forbid (shortcuts-only; no foreign StatusIcons)"
if [ -x /usr/local/sbin/ps4-tray-dock-forbid.sh ]; then
  /usr/local/sbin/ps4-tray-dock-forbid.sh >>"$HDD/ps4-boot.log" 2>&1 || true
elif [ -x "$HDD/ps4-tray-dock-forbid.sh" ]; then
  bash "$HDD/ps4-tray-dock-forbid.sh" >>"$HDD/ps4-boot.log" 2>&1 || true
elif [ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]; then
  /usr/local/sbin/ps4-blueman-divert-tray.sh >>"$HDD/ps4-boot.log" 2>&1 || true
fi

# Start-menu failsafe BEFORE tray patches (restore saved default if already broken)
step "jwmrc start-menu failsafe (before helpers)"
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >>"$HDD/ps4-boot.log" 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >>"$HDD/ps4-boot.log" 2>&1 || true
fi

# Shutdown splash: Start Exit → anim ~2s then reboot/poweroff (install binary + wire jwmrc)
step "shutdown splash Exit wiring"
_sh_src=
for _cand in \
  "$HDD/ps4-shutdown-with-splash.sh" \
  /usr/local/sbin/ps4-shutdown-with-splash.sh \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-shutdown-with-splash.sh \
  "$(dirname "$0")/ps4-shutdown-with-splash.sh"
do
  [ -f "$_cand" ] || continue
  _sh_src=$_cand
  break
done
if [ -n "${_sh_src:-}" ]; then
  install -m 0755 "$_sh_src" /usr/local/sbin/ps4-shutdown-with-splash.sh 2>/dev/null \
    || cp -f "$_sh_src" /usr/local/sbin/ps4-shutdown-with-splash.sh
  chmod 755 /usr/local/sbin/ps4-shutdown-with-splash.sh 2>/dev/null || true
  cp -f /usr/local/sbin/ps4-shutdown-with-splash.sh "$HDD/ps4-shutdown-with-splash.sh" 2>/dev/null || true
  for _j in /home/psxita/.jwmrc /home/psxita/.jwmrc-en_US /home/psxita/.jwmrc-uk_UA; do
    [ -f "$_j" ] || continue
    grep -q 'sudo reboot\|sudo poweroff' "$_j" 2>/dev/null || continue
    sed -i \
      -e 's|sudo reboot|/usr/local/sbin/ps4-shutdown-with-splash.sh reboot|g' \
      -e 's|sudo poweroff|/usr/local/sbin/ps4-shutdown-with-splash.sh poweroff|g' \
      "$_j" 2>/dev/null || true
  done
  unset _j
fi
unset _cand _sh_src

# Desktop startup splash: boot anim ~2s covering X while jwm/Start/pcmanfm render
step "desktop startup splash install"
_dss=
for _cand in \
  "$HDD/ps4-desktop-startup-splash.sh" \
  /usr/local/sbin/ps4-desktop-startup-splash.sh \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-desktop-startup-splash.sh \
  "$(dirname "$0")/ps4-desktop-startup-splash.sh"
do
  [ -f "$_cand" ] || continue
  _dss=$_cand
  break
done
if [ -n "${_dss:-}" ]; then
  install -m 0755 "$_dss" /usr/local/sbin/ps4-desktop-startup-splash.sh 2>/dev/null \
    || cp -f "$_dss" /usr/local/sbin/ps4-desktop-startup-splash.sh
  chmod 755 /usr/local/sbin/ps4-desktop-startup-splash.sh 2>/dev/null || true
  cp -f /usr/local/sbin/ps4-desktop-startup-splash.sh "$HDD/ps4-desktop-startup-splash.sh" 2>/dev/null || true
  # Prefer GIF next to PNG set (mpv cover)
  for _gif in \
    /home/psxita/dev/ps4-linux-pro/assets/boot-splash/ps4-arch-boot-splash-1080p.gif \
    /home/psxita/dev/ps4-linux-pro/assets/boot-splash/ps4-arch-boot-splash.gif
  do
    [ -r "$_gif" ] || continue
    install -d -m 0755 /usr/share/ps4-linux/boot-splash 2>/dev/null || true
    cp -f "$_gif" /usr/share/ps4-linux/boot-splash/ 2>/dev/null || true
    cp -f "$_gif" "$HDD/" 2>/dev/null || true
  done
  unset _gif
fi
unset _cand _dss

# --- FAST PATH: xinitrc + launch X/jwm BEFORE polish enables ---
step "xinitrc early (jwm)"
if [ -f "$HDD/ps4-want-mate" ] && [ -x /usr/bin/mate-session ]; then
  printf '%s\n' '#!/bin/sh' 'exec mate-session >/tmp/mate-session.log 2>&1' >/home/psxita/.xinitrc
else
  printf '%s\n' '#!/bin/sh' 'exec jwm >/tmp/jwm-session.log 2>&1' >/home/psxita/.xinitrc
fi
chmod 755 /home/psxita/.xinitrc
chown psxita:psxita /home/psxita/.xinitrc

step "launch desktop EARLY (root X + jwm)"
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  /usr/local/sbin/ps4-desktop-launch.sh >>"$HDD/ps4-boot.log" 2>&1 \
    && step "ready desktop launched early xbin=$XBIN" \
    || step "desktop-launch EARLY FAILED xbin=$XBIN"
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  bash "$HDD/ps4-desktop-launch.sh" >>"$HDD/ps4-boot.log" 2>&1 \
    && step "ready desktop launched early xbin=$XBIN" \
    || step "desktop-launch EARLY FAILED xbin=$XBIN"
else
  step "MISSING ps4-desktop-launch.sh"
fi

# Helper: stamped enable (falls back to always-run if boot-opt missing)
run_once() {
  local id=$1 src=$2
  shift 2 || true
  if declare -F ps4_run_enable_once >/dev/null 2>&1; then
    for _cand in "$HDD/$src" /usr/local/sbin/"$src"; do
      [ -f "$_cand" ] || continue
      ps4_run_enable_once "$id" "$_cand" psxita || true
      return 0
    done
    step "missing script for $id ($src)"
    return 1
  fi
  for _cand in "$HDD/$src" /usr/local/sbin/"$src"; do
    [ -f "$_cand" ] || continue
    bash "$_cand" psxita >/tmp/ps4-enable-"$id".log 2>&1 || true
    return 0
  done
}

# Polish enables — skipped on subsequent boots when stamps match
step "kb tray EN/UA"
run_once kb-tray enable-kb-tray-ps4.sh

step "desktop icons failsafe"
run_once desktop-icons-failsafe enable-desktop-icons-failsafe-ps4.sh

step "desktop icon snap-to-grid"
run_once icon-snap enable-desktop-icon-snap-ps4.sh

step "my ps4 pro desktop shortcut"
run_once my-ps4-pro enable-my-ps4-pro-desktop-ps4.sh

step "x11vnc screen sharing (boot)"
run_once x11vnc enable-x11vnc-ps4.sh
# Keep unit alive even if stamp already set (X may come up after first enable)
systemctl enable ps4-x11vnc.service 2>/dev/null || true
systemctl start ps4-x11vnc.service 2>/dev/null || true

step "tray uniform + lightshot"
run_once tray-lightshot enable-tray-uniform-lightshot-ps4.sh

step "lan tray"
run_once lan-tray enable-lan-tray-ps4.sh

step "hdmi display stay-on"
run_once display-stay-on display-stay-on-ps4.sh
# enable without thrashing if already active
systemctl enable ps4-display-stay-on.service 2>/dev/null || true
systemctl enable ps4-display-watchdog.timer 2>/dev/null || true
systemctl start ps4-display-stay-on.service 2>/dev/null || true
systemctl start ps4-display-watchdog.timer 2>/dev/null || true

step "desktop icon align menu"
run_once icon-align enable-desktop-icon-align-ps4.sh

step "desktop refresh ui menu"
run_once refresh-ui enable-desktop-refresh-ui-ps4.sh

step "ntp timezone kyiv (timesyncd only)"
run_once ntp-tz enable-ntp-timezone-ps4.sh

# Start-menu failsafe AFTER helpers — only if polish may have touched jwmrc
step "jwmrc start-menu failsafe (after helpers)"
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >>"$HDD/ps4-boot.log" 2>&1 || true
  /usr/local/sbin/ps4-jwmrc-failsafe.sh status psxita >>"$HDD/ps4-boot.log" 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >>"$HDD/ps4-boot.log" 2>&1 || true
fi

# Mid-tray clock: NEVER JWM <Clock> (any %S/%M redraws whole tray → TaskList blink).
# Spacer placeholder + /usr/local/bin/ps4-tray-clock overlay paints only its text.
step "jwm tray isolated overlay clock (no JWM Clock)"
JWMRC=/home/psxita/.jwmrc
if [ -f "$JWMRC" ]; then
  if grep -q '<TaskList' "$JWMRC" && grep -q '<Dock/>' "$JWMRC"; then
    cp -a "$JWMRC" "$JWMRC.bak-date-tray" 2>/dev/null || true
    python3 - <<'PY' || true
from pathlib import Path
import re
p = Path("/home/psxita/.jwmrc")
t = p.read_text(encoding="utf-8", errors="replace")
# Drop every JWM Clock
t2 = re.sub(r"[ \t]*<Clock\b[^>]*>.*?</Clock>\s*", "", t, flags=re.S)
slot = (
    "        <!-- PS4-TRAY-CLOCK-BEGIN -->\n"
    "        <Spacer width=\"420\"/>\n"
    "        <!-- PS4-TRAY-CLOCK-END -->\n"
)
if "PS4-TRAY-CLOCK-BEGIN" not in t2:
    # Insert after first mid-tray Spacer following TaskList
    t2, n = re.subn(
        r"(<TaskList[^/]*/>\s*<Spacer\s*/>\s*)",
        r"\1" + slot,
        t2,
        count=1,
        flags=re.S,
    )
    if n == 0:
        t2, n = re.subn(
            r"(<!-- PS4-TRAY-SHORTCUTS-BEGIN -->)",
            slot + r"        <Spacer/>\n\1",
            t2,
            count=1,
        )
if "ps4-tray-clock" not in t2:
    t2 = t2.replace(
        "/usr/local/bin/ps4-kb-tray &amp;",
        "/usr/local/bin/ps4-kb-tray &amp;\n       /usr/local/bin/ps4-tray-clock &amp;",
        1,
    )
t2 = re.sub(
    r'<TrayStyle group="true" list="all">',
    '<TrayStyle group="false" list="desktop">',
    t2,
)
if t2 != t:
    p.write_text(t2, encoding="utf-8")
    print("jwmrc: overlay clock slot OK")
PY
  fi
  chown psxita:psxita "$JWMRC" 2>/dev/null || true
fi
# Install overlay clock binary if present next to this script / already on HDD
for src in \
  /usr/local/bin/ps4-tray-clock.py \
  /ps4hdd/system/boot/ps4-tray-clock.py \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-tray-clock.py; do
  if [ -f "$src" ]; then
    install -m 755 "$src" /usr/local/bin/ps4-tray-clock.py 2>/dev/null || true
    printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 /usr/local/bin/ps4-tray-clock.py "$@"' \
      >/usr/local/bin/ps4-tray-clock 2>/dev/null || true
    chmod 755 /usr/local/bin/ps4-tray-clock 2>/dev/null || true
    break
  fi
done

# Sound / Wi‑Fi / LAN / Lightshot / BT Dock icons FORBIDDEN — TrayButtons only.
# (Replaces old single-instance pasystray/nm-applet/lightshot that still started StatusIcons.)
step "forbid Dock applets (pasystray nm-applet lightshot lan wifi blueman-tray)"
for _d in /etc/xdg/autostart /home/psxita/.config/autostart /usr/local/bin /usr/local/share/ps4; do
  [ -e "$_d" ] || [ -d "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
done
# Install repo noops if present, then force exit-0 wrappers
for pair in   "ps4-pasystray.sh:/usr/local/bin/ps4-pasystray"   "ps4-nm-applet.sh:/usr/local/bin/ps4-nm-applet"
do
  src_name=${pair%%:*}
  dest=${pair##*:}
  for src in "$HDD/$src_name" /usr/local/share/ps4/$src_name "$(dirname "$0")/$src_name"; do
    [ -f "$src" ] || continue
    install -m755 "$src" "$dest"
    cp -f "$src" "/usr/local/share/ps4/$src_name" 2>/dev/null || true
    cp -f "$src" "$HDD/$src_name" 2>/dev/null || true
    break
  done
done
printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-pasystray
printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-nm-applet
printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-lightshot-tray
printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-lan-tray
printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-wifi-tray
chmod 755 /usr/local/bin/ps4-pasystray /usr/local/bin/ps4-nm-applet   /usr/local/bin/ps4-lightshot-tray /usr/local/bin/ps4-lan-tray /usr/local/bin/ps4-wifi-tray
# Still install .py sources (they self-exit under shortcuts-only flag) for reference
for src in "$HDD/ps4-lightshot-tray-applet.py" "$(dirname "$0")/ps4-lightshot-tray-applet.py"; do
  [ -f "$src" ] || continue
  install -m755 "$src" /usr/local/bin/ps4-lightshot-tray-applet.py
  break
done
for src in "$HDD/ps4-lan-tray-applet.py" "$(dirname "$0")/ps4-lan-tray-applet.py"; do
  [ -f "$src" ] || continue
  install -m755 "$src" /usr/local/bin/ps4-lan-tray-applet.py
  break
done
for src in "$HDD/ps4-wifi-tray-applet.py" "$(dirname "$0")/ps4-wifi-tray-applet.py"; do
  [ -f "$src" ] || continue
  install -m755 "$src" /usr/local/bin/ps4-wifi-tray-applet.py
  break
done
cat >/etc/xdg/autostart/pasystray.desktop <<'EOF'
[Desktop Entry]
Name=PulseAudio System Tray
Comment=Disabled — PS4 tray uses TrayButton shortcuts only
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
cat >/etc/xdg/autostart/nm-applet.desktop <<'EOF'
[Desktop Entry]
Name=Network
Comment=Disabled — PS4 tray uses TrayButton shortcuts only
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
cat >/home/psxita/.config/autostart/pasystray.desktop <<'EOF'
[Desktop Entry]
Name=PulseAudio System Tray
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
cat >/home/psxita/.config/autostart/nm-applet.desktop <<'EOF'
[Desktop Entry]
Name=Network
Hidden=true
X-GNOME-Autostart-enabled=false
Type=Application
EOF
chown psxita:psxita /home/psxita/.config/autostart/pasystray.desktop   /home/psxita/.config/autostart/nm-applet.desktop 2>/dev/null || true
# Kill ALL foreign Dock applets (never NetworkManager / pulse / blueman-applet / kb-tray)
pkill -u psxita -x pasystray 2>/dev/null || true
pkill -u psxita -x nm-applet 2>/dev/null || true
pkill -u psxita -x blueman-tray 2>/dev/null || true
pkill -u psxita -f 'ps4-lightshot-tray-applet\.py' 2>/dev/null || true
pkill -u psxita -f 'ps4-lan-tray-applet\.py' 2>/dev/null || true
pkill -u psxita -f 'ps4-wifi-tray-applet\.py' 2>/dev/null || true
if [ -x /usr/local/sbin/ps4-tray-dock-forbid.sh ]; then
  /usr/local/sbin/ps4-tray-dock-forbid.sh >>"$HDD/ps4-boot.log" 2>&1 || true
elif [ -x "$HDD/ps4-tray-dock-forbid.sh" ]; then
  bash "$HDD/ps4-tray-dock-forbid.sh" >>"$HDD/ps4-boot.log" 2>&1 || true
fi

# One language (EN/UA) tray only — same rule as pasystray
step "single-instance language tray"
for src in "$HDD/ps4-kb-tray.sh" "$(dirname "$0")/ps4-kb-tray.sh"; do
  [ -f "$src" ] || continue
  install -m755 "$src" /usr/local/bin/ps4-kb-tray
  break
done
for src in "$HDD/ps4-kb-tray-applet.py" "$(dirname "$0")/ps4-kb-tray-applet.py"; do
  [ -f "$src" ] || continue
  install -m755 "$src" /usr/local/bin/ps4-kb-tray-applet.py
  break
done
if [ ! -x /usr/local/bin/ps4-kb-tray ]; then
  cat >/usr/local/bin/ps4-kb-tray <<'WRAP'
#!/bin/bash
set -euo pipefail
uid="$(id -u)"
[[ -x /usr/local/bin/ps4-kb-tray-applet.py ]] || exit 0
pgrep -u "$uid" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 && exit 0
lock="${XDG_RUNTIME_DIR:-/tmp}/ps4-kb-tray.lock"
exec 9>"$lock"
flock -n 9 || exit 0
pgrep -u "$uid" -f 'ps4-kb-tray-applet\.py' >/dev/null 2>&1 && exit 0
exec /usr/local/bin/ps4-kb-tray-applet.py "$@"
WRAP
  chmod 755 /usr/local/bin/ps4-kb-tray
fi
# Disable systemd --user duplicate
rm -f /etc/systemd/user/ps4-kb-tray-applet.service /etc/xdg/systemd/user/ps4-kb-tray-applet.service 2>/dev/null || true
runuser -u psxita -- systemctl --user disable --now ps4-kb-tray-applet.service 2>/dev/null || true
for j in /home/psxita/.jwmrc /home/psxita/.jwmrc-*; do
  [ -f "$j" ] || continue
  sed -i 's|/usr/local/bin/ps4-kb-tray-applet.py|/usr/local/bin/ps4-kb-tray|g' "$j" 2>/dev/null || true
  python3 - "$j" <<'PY' 2>/dev/null || true
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
t = p.read_text(encoding="utf-8", errors="replace")
t2 = re.sub(
    r"<!-- PS4-KB-BEGIN -->.*?<!-- PS4-KB-END -->",
    "<!-- PS4-KB-BEGIN --><!-- tray via ps4-kb-tray (single instance) --><!-- PS4-KB-END -->",
    t, count=1, flags=re.S,
)
if t2 != t:
    p.write_text(t2, encoding="utf-8")
PY
  chown psxita:psxita "$j" 2>/dev/null || true
done
if command -v pgrep >/dev/null 2>&1; then
  _pids=$(pgrep -u psxita -f 'ps4-kb-tray-applet\.py' 2>/dev/null || true)
  _keep=$(printf '%s\n' $_pids | awk 'NR==1{print; exit}')
  for _p in $_pids; do
    [ -n "$_keep" ] && [ "$_p" = "$_keep" ] && continue
    kill -9 "$_p" 2>/dev/null || true
  done
  unset _pids _keep _p
fi

# Combo KB/mouse dock — YESTERDAY known-good only (ignore Consumer/System Control).
# NEVER-AGAIN 2026-12-16: do not auto-enable clean-mouse filter / AttrEventCode quirks here.
step "xorg hid-combo (known-good)"
[ -e /etc/X11/xorg.conf.d ] || [ -d /etc/X11/xorg.conf.d ] || mkdir -p /etc/X11/xorg.conf.d >/dev/null 2>&1 || true
# Ensure experimental filter stays off
systemctl disable --now ps4-clean-mouse.service 2>/dev/null || true
rm -f /etc/libinput/local-overrides.quirks 2>/dev/null || true
for src in "$HDD/40-ps4-hid-combo.conf" /usr/local/share/ps4/40-ps4-hid-combo.conf; do
  [ -f "$src" ] || continue
  cp -f "$src" /etc/X11/xorg.conf.d/40-ps4-hid-combo.conf
  break
done
if [ ! -f /etc/X11/xorg.conf.d/40-ps4-hid-combo.conf ]; then
  cat >/etc/X11/xorg.conf.d/40-ps4-hid-combo.conf <<'EOF'
Section "InputClass"
    Identifier "PS4 ignore HID Consumer Control"
    MatchProduct "Consumer Control"
    Option "Ignore" "true"
EndSection
Section "InputClass"
    Identifier "PS4 ignore System Control noise"
    MatchProduct "System Control"
    Option "Ignore" "true"
EndSection
Section "InputClass"
    Identifier "PS4 libinput pointer accel"
    MatchIsPointer "on"
    MatchDevicePath "/dev/input/event*"
    Driver "libinput"
    Option "AccelSpeed" "-0.5"
    Option "AccelProfile" "flat"
EndSection
Section "InputClass"
    Identifier "PS4 system keyboard us,ua"
    MatchIsKeyboard "on"
    Option "XkbLayout" "us,ua"
    Option "XkbOptions" "grp:alt_shift_toggle,grp_led:scroll"
EndSection
EOF
fi

step "xinitrc already set early (skip rewrite)"

# Keep getty override for rescue, but do NOT restart getty on tty1 before X —
# launch script stops tty1 + recovery tty2/tty3 (active recovery steals seat0 input).
step "getty@tty1 override on disk (not started)"
[ -d /etc/systemd/system/getty@tty1.service.d ] || mkdir -p /etc/systemd/system/getty@tty1.service.d
AG=/sbin/agetty
[ -x /usr/bin/agetty ] && AG=/usr/bin/agetty
cat >/etc/systemd/system/getty@tty1.service.d/override.conf <<EOF
[Service]
ExecStart=
ExecStart=-$AG --autologin psxita --noclear %I \$TERM
Type=idle
# NEVER-AGAIN: Restart=always + VT disallocate fought root X (dead desktop 2026-12-17)
Restart=no
RestartSec=2
TTYVTDisallocate=no
EOF
sctl daemon-reload


rm -f /run/user/1000/ps4-startx-attempted /tmp/ps4-startx-attempted-1000 2>/dev/null || true

# ALWAYS-BOOT-DESKTOP: install ensure helper (HDD copy preferred, else embedded)
step "install desktop-ensure (always-on retries)"
if [ -f "$HDD/ps4-desktop-ensure.sh" ]; then
  cp -f "$HDD/ps4-desktop-ensure.sh" /usr/local/sbin/ps4-desktop-ensure.sh
else
  # Minimal embedded ensure — full script should live on HDD; this is last resort
  cat >/usr/local/sbin/ps4-desktop-ensure.sh <<'ENS'
#!/bin/bash
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set +e
systemctl unmask getty@tty1 getty@tty2 getty@tty3 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service /etc/systemd/system/getty@tty2.service /etc/systemd/system/getty@tty3.service
pgrep -x Xorg >/dev/null && pgrep -x jwm >/dev/null && exit 0
[ -x /usr/local/sbin/ps4-desktop-launch.sh ] && exec /usr/local/sbin/ps4-desktop-launch.sh
[ -x /ps4hdd/system/boot/ps4-desktop-launch.sh ] && exec bash /ps4hdd/system/boot/ps4-desktop-launch.sh
exit 1
ENS
fi
chmod 755 /usr/local/sbin/ps4-desktop-ensure.sh
cp -f /usr/local/sbin/ps4-desktop-ensure.sh "$HDD/ps4-desktop-ensure.sh" 2>/dev/null || true

if [ -f "$HDD/ps4-desktop-ensure.service" ]; then
  cp -f "$HDD/ps4-desktop-ensure.service" /etc/systemd/system/ps4-desktop-ensure.service
else
  cat >/etc/systemd/system/ps4-desktop-ensure.service <<'UNIT'
[Unit]
Description=PS4 ensure desktop always (boot + continuous restore)
After=ps4-desktop-prep.service local-fs.target
Wants=ps4-desktop-prep.service
[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-desktop-ensure.sh
KillMode=process
TimeoutStartSec=240
[Install]
WantedBy=multi-user.target
UNIT
fi

if [ -f "$HDD/ps4-desktop-ensure.timer" ]; then
  cp -f "$HDD/ps4-desktop-ensure.timer" /etc/systemd/system/ps4-desktop-ensure.timer
else
  cat >/etc/systemd/system/ps4-desktop-ensure.timer <<'UNIT'
[Unit]
Description=PS4 desktop ensure — boot passes + continuous restore
[Timer]
OnBootSec=15s
OnBootSec=40s
OnBootSec=90s
OnBootSec=3min
OnUnitInactiveSec=45s
AccuracySec=10s
Persistent=false
Unit=ps4-desktop-ensure.service
[Install]
WantedBy=timers.target
UNIT
fi

# Keep prep itself enabled (SoT for always-desktop)
if [ -f "$HDD/ps4-desktop-prep.service" ]; then
  cp -f "$HDD/ps4-desktop-prep.service" /etc/systemd/system/ps4-desktop-prep.service
fi
sctl daemon-reload
sctl enable ps4-desktop-prep.service
sctl enable ps4-desktop-ensure.service
sctl enable ps4-desktop-ensure.timer
sctl start ps4-desktop-ensure.timer
step "desktop-prep+ensure enabled"

# Relaunch only if early launch missed X/jwm
step "launch desktop (retry if needed)"
if pgrep -x Xorg >/dev/null 2>&1 && pgrep -x jwm >/dev/null 2>&1; then
  step "skip relaunch — Xorg+jwm already up"
elif [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  /usr/local/sbin/ps4-desktop-launch.sh >>"$HDD/ps4-boot.log" 2>&1 \
    && step "ready desktop launched xbin=$XBIN" \
    || step "desktop-launch FAILED xbin=$XBIN"
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  bash "$HDD/ps4-desktop-launch.sh" >>"$HDD/ps4-boot.log" 2>&1 \
    && step "ready desktop launched xbin=$XBIN" \
    || step "desktop-launch FAILED xbin=$XBIN"
else
  step "MISSING ps4-desktop-launch.sh"
fi

# Final start-menu check + status (what menu loaded)
step "jwmrc start-menu failsafe (final)"
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >>"$HDD/ps4-boot.log" 2>&1 || true
fi

# Immediate ensure pass (covers launch failure in this same boot)
if [ -x /usr/local/sbin/ps4-desktop-ensure.sh ]; then
  /usr/local/sbin/ps4-desktop-ensure.sh >>"$HDD/ps4-boot.log" 2>&1 || true
fi

step "done mono=$(ps4_boot_mono 2>/dev/null || echo '?')"
sync 2>/dev/null || true
exit 0
