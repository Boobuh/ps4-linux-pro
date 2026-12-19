#!/bin/bash
# Post-desktop polish — NEVER on the critical path to WM / graphical.target.
# Started async by ps4-desktop-pre.sh after Xorg+jwm are up (boot-speed 2026-12-18).
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
umask 000
HDD=/ps4hdd/system/boot
# Boot opt helpers
for _p in \
  "$(dirname "$0")/../lib/ps4-boot-opt.sh" \
  /usr/local/lib/ps4-boot-opt.sh \
  "$HDD/ps4-boot-opt.sh"
do
  [[ -f "$_p" ]] || continue
  # shellcheck source=/dev/null
  source "$_p"
  break
done
unset _p
mount -o remount,rw,errors=continue / 2>/dev/null || true
if [[ -x /bin/ps4-boot-paths.sh ]] || [[ -f /usr/local/lib/ps4-boot-paths.sh ]]; then
  # shellcheck disable=SC1091
  . /bin/ps4-boot-paths.sh 2>/dev/null || . /usr/local/lib/ps4-boot-paths.sh 2>/dev/null || true
fi
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
command -v ps4_boot_log_ensure >/dev/null 2>&1 && ps4_boot_log_ensure 2>/dev/null || true
if declare -F ps4_boot_step >/dev/null 2>&1; then
  step() { ps4_boot_step "polish: $*"; }
else
  step() {
    if command -v ps4_boot_log >/dev/null 2>&1; then
      ps4_boot_log desktop "desktop-polish: $*"
      return 0
    fi
    for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
      [[ -x "$_b" ]] || continue
      PS4_BLOG_STAGE=desktop PS4_BLOG_FORCE=1 "$_b" info "desktop-polish: $*" >/dev/null 2>&1 || true
      return 0
    done
  }
fi
sctl() { systemctl "$@" 2>/dev/null || true; }
XBIN=/usr/lib/Xorg
for c in /usr/lib/Xorg /usr/lib/xorg/Xorg /usr/libexec/Xorg; do
  [ -x "$c" ] || continue
  case "$(head -c 4 "$c" 2>/dev/null)" in
    $'\x7fELF') XBIN=$c; break ;;
  esac
done
step "begin $(date -Is 2>/dev/null || date)"
if command -v ps4_desktop_polish_stamp_begin >/dev/null 2>&1; then
  ps4_desktop_polish_stamp_begin
else
  date +%s >/run/ps4-desktop-polish-active 2>/dev/null || true
fi
trap 'command -v ps4_desktop_polish_stamp_end >/dev/null 2>&1 && ps4_desktop_polish_stamp_end || rm -f /run/ps4-desktop-polish-active' EXIT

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
  # Boot-speed: only sed profiles that still call bare sudo reboot/poweroff
  _need_wire=0
  for _j in /home/psxita/.jwmrc /home/psxita/.jwmrc-en_US /home/psxita/.jwmrc-uk_UA; do
    [ -f "$_j" ] || continue
    if grep -qE 'sudo (reboot|poweroff)' "$_j" 2>/dev/null \
      && ! grep -q 'ps4-shutdown-with-splash.sh' "$_j" 2>/dev/null; then
      _need_wire=1
      break
    fi
  done
  if [ "$_need_wire" -eq 1 ]; then
    for _j in /home/psxita/.jwmrc /home/psxita/.jwmrc-en_US /home/psxita/.jwmrc-uk_UA; do
      [ -f "$_j" ] || continue
      grep -qE 'sudo (reboot|poweroff)' "$_j" 2>/dev/null || continue
      sed -i \
        -e 's|sudo reboot|/usr/local/sbin/ps4-shutdown-with-splash.sh reboot|g' \
        -e 's|sudo poweroff|/usr/local/sbin/ps4-shutdown-with-splash.sh poweroff|g' \
        "$_j" 2>/dev/null || true
    done
  else
    step "skip shutdown splash jwmrc wire (already wired)"
  fi
  unset _j _need_wire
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

step "desktop boot sound (Windows-like once)"
run_once desktop-boot-sound enable-desktop-boot-sound-ps4.sh

step "my ps4 pro desktop shortcut"
run_once my-ps4-pro enable-my-ps4-pro-desktop-ps4.sh

step "x11vnc screen sharing (boot)"
# Stamp lives on HDD. A fresh/small root can lose the x11vnc package while the
# stamp still says OK — then Screen Sharing stays down. Re-run if missing.
if ! command -v x11vnc >/dev/null 2>&1 \
  || [[ ! -f /etc/systemd/system/ps4-x11vnc.service ]] \
  || [[ ! -x /usr/local/sbin/ps4-x11vnc-stream.sh ]]; then
  if declare -F ps4_stamp_clear >/dev/null 2>&1; then
    ps4_stamp_clear x11vnc
  else
    rm -f /ps4hdd/system/boot/ps4-enable-stamps/x11vnc 2>/dev/null || true
  fi
fi
run_once x11vnc enable-x11vnc-ps4.sh
# Boot-speed NEVER-AGAIN 2026-12-18: blocking `systemctl start` waited on
# After=network-online + ExecStartPre X-wait → ~90s hole in polish (WM already up).
systemctl enable ps4-x11vnc.service 2>/dev/null || true
systemctl start --no-block ps4-x11vnc.service 2>/dev/null || true

step "tray uniform + lightshot"
run_once tray-lightshot enable-tray-uniform-lightshot-ps4.sh

step "lan tray"
run_once lan-tray enable-lan-tray-ps4.sh

step "hdmi display stay-on"
run_once display-stay-on display-stay-on-ps4.sh
# enable without thrashing if already active
systemctl enable ps4-display-stay-on.service 2>/dev/null || true
systemctl enable ps4-display-watchdog.timer 2>/dev/null || true
systemctl start --no-block ps4-display-stay-on.service 2>/dev/null || true
systemctl start --no-block ps4-display-watchdog.timer 2>/dev/null || true

step "desktop icon align menu"
run_once icon-align enable-desktop-icon-align-ps4.sh

step "desktop refresh ui menu"
run_once refresh-ui enable-desktop-refresh-ui-ps4.sh

step "ntp timezone kyiv (timesyncd only)"
run_once ntp-tz enable-ntp-timezone-ps4.sh

# Start-menu failsafe AFTER helpers — only if polish may have touched jwmrc
step "jwmrc start-menu failsafe (after helpers if needed)"
# jwmrc-failsafe logs via ps4_boot_log — do NOT >> boot.log (double/noise)
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  if ! /usr/local/sbin/ps4-jwmrc-failsafe.sh check psxita >/dev/null 2>&1; then
    /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
  fi
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >/dev/null 2>&1 || true
fi

# Mid-tray clock: NEVER JWM <Clock> (any %S/%M redraws whole tray → TaskList blink).
# Spacer placeholder + /usr/local/bin/ps4-tray-clock overlay paints only its text.
step "jwm tray isolated overlay clock (no JWM Clock)"
JWMRC=/home/psxita/.jwmrc
# Boot-speed: skip rewrite when slot already present (Boot C: patch broke main → RESTORE ~62s)
if [ -f "$JWMRC" ] && grep -q 'PS4-TRAY-CLOCK-BEGIN' "$JWMRC" 2>/dev/null; then
  step "skip overlay clock jwmrc patch (stamp ok)"
elif [ -f "$JWMRC" ]; then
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
    # If patch invalidated start-menu gate, revert immediately (no RESTORE storm)
    if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
      if ! /usr/local/sbin/ps4-jwmrc-failsafe.sh check psxita >/dev/null 2>&1; then
        if [ -f "$JWMRC.bak-date-tray" ]; then
          cp -a "$JWMRC.bak-date-tray" "$JWMRC"
          chown psxita:psxita "$JWMRC" 2>/dev/null || true
          step "overlay clock patch reverted (kept valid jwmrc)"
        fi
        /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
      fi
    fi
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
    # NEVER write launcher through a wrap→py symlink (clobbers Python → no clock).
    rm -f /usr/local/bin/ps4-tray-clock 2>/dev/null || true
    if [ -f /ps4hdd/system/boot/ps4-tray-clock ]; then
      install -m 755 /ps4hdd/system/boot/ps4-tray-clock /usr/local/bin/ps4-tray-clock 2>/dev/null || true
    elif [ -f /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-tray-clock.sh ]; then
      install -m 755 /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-tray-clock.sh \
        /usr/local/bin/ps4-tray-clock 2>/dev/null || true
    else
      printf '%s\n' '#!/bin/sh' 'exec /usr/bin/python3 -u /usr/local/bin/ps4-tray-clock.py "$@"' \
        >/usr/local/bin/ps4-tray-clock 2>/dev/null || true
      chmod 755 /usr/local/bin/ps4-tray-clock 2>/dev/null || true
    fi
    break
  fi
done

# Sound / Wi‑Fi / LAN / Lightshot / BT Dock icons FORBIDDEN — TrayButtons only.
# Boot-speed: if shortcuts-only stamp exists, only reap (full install was ~15–30s).
step "forbid Dock applets (pasystray nm-applet lightshot lan wifi blueman-tray)"
pkill -u psxita -x pasystray 2>/dev/null || true
pkill -u psxita -x nm-applet 2>/dev/null || true
pkill -u psxita -x blueman-tray 2>/dev/null || true
pkill -u psxita -f 'ps4-lightshot-tray-applet\.py' 2>/dev/null || true
pkill -u psxita -f 'ps4-lan-tray-applet\.py' 2>/dev/null || true
pkill -u psxita -f 'ps4-wifi-tray-applet\.py' 2>/dev/null || true
if [ -f /usr/local/share/ps4/PS4-TRAY-SHORTCUTS-ONLY ]; then
  step "skip dock-forbid install (stamp ok)"
else
  for _d in /etc/xdg/autostart /home/psxita/.config/autostart /usr/local/bin /usr/local/share/ps4; do
    [ -e "$_d" ] || [ -d "$_d" ] || mkdir -p "$_d" >/dev/null 2>&1 || true
  done
  for pair in "ps4-pasystray.sh:/usr/local/bin/ps4-pasystray" "ps4-nm-applet.sh:/usr/local/bin/ps4-nm-applet"; do
    src_name=${pair%%:*}
    dest=${pair##*:}
    for src in "$HDD/$src_name" /usr/local/share/ps4/$src_name "$(dirname "$0")/$src_name"; do
      [ -f "$src" ] || continue
      install -m755 "$src" "$dest"
      break
    done
  done
  printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-pasystray
  printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-nm-applet
  printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-lightshot-tray
  printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-lan-tray
  printf '%s\n' '#!/bin/sh' '# PS4-NO-DOCK-TRAY' 'exit 0' >/usr/local/bin/ps4-wifi-tray
  chmod 755 /usr/local/bin/ps4-pasystray /usr/local/bin/ps4-nm-applet \
    /usr/local/bin/ps4-lightshot-tray /usr/local/bin/ps4-lan-tray /usr/local/bin/ps4-wifi-tray
  if [ -x /usr/local/sbin/ps4-tray-dock-forbid.sh ]; then
    /usr/local/sbin/ps4-tray-dock-forbid.sh >/dev/null 2>&1 || true
  elif [ -x "$HDD/ps4-tray-dock-forbid.sh" ]; then
    bash "$HDD/ps4-tray-dock-forbid.sh" >/dev/null 2>&1 || true
  fi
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
# Boot-speed: never wait on user bus (was ~85s). File removal above is enough.
rm -f /home/psxita/.config/systemd/user/ps4-kb-tray-applet.service 2>/dev/null || true
# Boot-speed 2026-12-18: do NOT sed/python rewrite every .jwmrc-* here.
# That broke .jwmrc-uk_UA → failsafe RESTORE + jwm -reload (~90s after WM).
# Language is Dock StatusIcon; wrappers above are enough. Heal locales cheaply:
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh check psxita >/dev/null 2>&1 \
    || /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
fi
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

# NEVER clear ps4-startx-attempted here (getty thrash). break-xorg-bootloop clears it.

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
# Defer timer start until polish finishes — avoid ensure/watchdog dogpile on live X (2026-12-19).
step "desktop-prep+ensure enabled (timer starts after polish)"

# Relaunch only if early launch missed X/jwm
step "launch desktop (retry if needed)"
if pgrep -x Xorg >/dev/null 2>&1 && pgrep -x jwm >/dev/null 2>&1; then
  step "skip relaunch — Xorg+jwm already up"
elif [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  /usr/local/sbin/ps4-desktop-launch.sh >/dev/null 2>&1 \
    && step "ready desktop launched xbin=$XBIN" \
    || step "desktop-launch FAILED xbin=$XBIN"
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  bash "$HDD/ps4-desktop-launch.sh" >/dev/null 2>&1 \
    && step "ready desktop launched xbin=$XBIN" \
    || step "desktop-launch FAILED xbin=$XBIN"
else
  step "MISSING ps4-desktop-launch.sh"
fi

# Final start-menu check only if currently invalid (no thrash restore)
step "jwmrc start-menu failsafe (final if needed)"
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  if ! /usr/local/sbin/ps4-jwmrc-failsafe.sh check psxita >/dev/null 2>&1; then
    /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
  else
    step "jwmrc already valid — skip final restore"
  fi
fi

sctl start ps4-desktop-ensure.timer
step "desktop-ensure timer armed (post-polish)"

step "done mono=$(ps4_boot_mono 2>/dev/null || echo '?')"
sync 2>/dev/null || true
exit 0
