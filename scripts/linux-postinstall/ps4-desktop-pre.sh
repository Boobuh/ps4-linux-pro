#!/bin/bash
# Root prep + launch desktop (proven 2026-12-16).
# NEVER-AGAIN 2026-12-16:
#  - do NOT enable ps4-startx.service (Conflicts=getty) — no-signal hard freeze
#  - do NOT bare `exec startx` in .bash_profile — getty start-limit + black HDMI
#  - do NOT bind dummy vtcon — black HDMI while Arch SSH still works
#  - do NOT runuser/startx as psxita alone — DRM "Unable to retrieve master"
# Proven: root /usr/lib/Xorg :0 vt1 + jwm as psxita (see ps4-desktop-launch.sh)
# NEVER-AGAIN 2026-12-18 boot-speed: exit as soon as WM is up; polish is async
# (ps4-desktop-polish.sh). Prep must not burn 5min after desktop is already visible.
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
# NEVER-AGAIN 2026-12-18: /dev/null as 644 → every `>/dev/null` Permission denied (looks like freeze)
if [[ ! -c /dev/null ]]; then
  rm -f /dev/null 2>/dev/null || true
  mknod -m 666 /dev/null c 1 3 2>/dev/null || true
else
  chmod 666 /dev/null 2>/dev/null || true
fi
# Unified boot SoT — prefer FTP /data over stale HDD copies (NEVER-AGAIN 2026-12-19).
for _bp in /data/linux/boot/ps4-boot-paths.sh /usr/local/lib/ps4-boot-paths.sh \
  /bin/ps4-boot-paths.sh "$HDD/ps4-boot-paths.sh"; do
  [[ -f "$_bp" ]] || continue
  # shellcheck disable=SC1090
  . "$_bp" 2>/dev/null && break
done
unset _bp
command -v ps4_boot_log_aliases >/dev/null 2>&1 && ps4_boot_log_aliases 2>/dev/null || true
# SoT: ps4-boot.log via ps4_boot_log / ps4-boot-log.sh (LOGGER-ONLY — no direct >>)
command -v ps4_boot_log_ensure >/dev/null 2>&1 && ps4_boot_log_ensure 2>/dev/null || true
# Touch path string for check-boot-log-sot (HDD/ps4-boot.log is the unified SoT)
: "${PS4_BOOT_LOG:=$HDD/ps4-boot.log}"
if [[ -n "${_BOOT_OPT:-}" ]]; then
  ps4_boot_timeline_start
  step() { ps4_boot_step "$*"; }
else
  step() {
    if command -v ps4_boot_log >/dev/null 2>&1; then
      ps4_boot_log desktop "desktop-pre: $*"
      return 0
    fi
    for _b in /usr/local/sbin/ps4-boot-log.sh /bin/ps4-boot-log.sh "$HDD/ps4-boot-log.sh"; do
      [[ -x "$_b" ]] || continue
      PS4_BLOG_STAGE=desktop PS4_BLOG_FORCE=1 "$_b" info "desktop-pre: $*" >/dev/null 2>&1 || true
      return 0
    done
  }
fi
step "begin $(date -Is 2>/dev/null || date)"

# Getty one-shot before first autologin can thrash recovery issue + startx (NEVER-AGAIN 2026-12-18).
_ps4_ensure_tty1_getty_once() {
  [ -e /etc/systemd/system/getty@tty1.service.d ] || mkdir -p /etc/systemd/system/getty@tty1.service.d 2>/dev/null
  [ -d /etc/systemd/system/getty@tty1.service.d ] || return 0
  local ag=/sbin/agetty
  [ -x /usr/bin/agetty ] && ag=/usr/bin/agetty
  cat >/etc/systemd/system/getty@tty1.service.d/override.conf <<EOF
[Service]
ExecStart=
ExecStart=-$ag --autologin psxita --noclear %I \$TERM
Type=idle
Restart=no
RestartSec=2
TTYVTDisallocate=no
EOF
  systemctl daemon-reload 2>/dev/null || true
}
_ps4_ensure_tty1_getty_once

# Power/reboot helpers on tmpfs + HDD first (EIO-safe; works from tty2 any time).
step "install power binaries (orbis-reboot + shutdown) → /tmp"
for _pb in \
  "$HDD/ps4-install-power-binaries.sh" \
  /usr/local/sbin/ps4-install-power-binaries.sh \
  "$(dirname "$0")/ps4-install-power-binaries.sh" \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-install-power-binaries.sh
do
  [ -x "$_pb" ] || continue
  "$_pb" >/dev/null 2>&1 || true
  break
done
unset _pb

# Fail-open background page-cache prefetch (POSIX_FADV_WILLNEED) for Xorg/jwm/pcmanfm.
# Never blocks boot, never writes to disk, exits 0 silently if anything is missing.
ps4_boot_prefetch_bg() {
  command -v python3 >/dev/null 2>&1 || return 0
  (
    python3 - <<'PY' 2>/dev/null || true
import os
paths = [
    "/usr/lib/Xorg",
    "/usr/bin/jwm",
    "/usr/bin/pcmanfm",
    "/usr/local/bin/ps4-kb-tray-applet.py",
    "/usr/local/bin/ps4-tray-clock.py",
    "/home/psxita/.jwmrc",
    "/home/psxita/.icons/jwm/wallpsxita.png",
]
fadv = getattr(os, "posix_fadvise", None)
willneed = getattr(os, "POSIX_FADV_WILLNEED", None)
if fadv is None or willneed is None:
    raise SystemExit(0)
for p in paths:
    try:
        fd = os.open(p, os.O_RDONLY)
        try:
            sz = os.fstat(fd).st_size
            if sz > 0:
                fadv(fd, 0, min(sz, 32 * 1024 * 1024), willneed)
        finally:
            os.close(fd)
    except OSError:
        pass
PY
  ) </dev/null >/dev/null 2>&1 &
  disown $! 2>/dev/null || true
}
ps4_boot_prefetch_bg

# Pull newest boot-speed helpers from HDD/FTP before anything else (skip write when identical)
for _hf in \
  ps4-desktop-pre.sh ps4-desktop-polish.sh ps4-desktop-polish.service \
  ps4-desktop-prep.service heal-boot-warnings-ps4.sh ps4-jwmrc-failsafe.sh \
  ps4-ui-boot-heal.sh \
  ps4-boot-failsafe.sh ps4-desktop-ensure.sh \
  ps4-desktop-launch.sh ps4-x-input-watchdog.sh \
  ps4-orbis-reboot.sh ps4-shutdown-with-splash.sh ps4-install-power-binaries.sh \
  ps4-boot-log.sh ps4-boot-splash.sh ps4-anim-hdmi-guard.sh ps4-hush-console.sh \
  ps4-kb-tray-boot-prep.sh ps4-kb-tray-render-glyphs.py ps4-tray-jwmrc-sot.py \
  ps4-kb-tray-keepalive.sh ps4-kb-tray-keepalive.service ps4-kb-tray-keepalive.timer \
  ps4-pcmanfm-desktop-keepalive.sh ps4-pcmanfm-desktop-keepalive.service ps4-pcmanfm-desktop-keepalive.timer \
  ps4-desktop-icons-failsafe.sh
do
  # Prefer the newer readable copy. /ps4hdd can return EIO on new dirents
  # while /data/linux/boot still accepts the upload (2026-12-18).
  _src=
  _hdd="$HDD/$_hf"
  _data="/data/linux/boot/$_hf"
  if [ -f "$_hdd" ] && [ -r "$_hdd" ]; then
    _src=$_hdd
  fi
  if [ -f "$_data" ] && [ -r "$_data" ]; then
    if [ -z "$_src" ] || [ "$_data" -nt "$_src" ]; then
      _src=$_data
    fi
  fi
  [ -n "$_src" ] || continue
  case "$_hf" in
  *.service|*.timer)
    _dst="/etc/systemd/system/$_hf"
    if ! cmp -s "$_src" "$_dst" 2>/dev/null; then
      cp -f "$_src" "$_dst" 2>/dev/null || true
      chmod 644 "$_dst" 2>/dev/null || true
    fi
    ;;
  *)
    _dst="/usr/local/sbin/$_hf"
    if ! cmp -s "$_src" "$_dst" 2>/dev/null; then
      cp -f "$_src" "$_dst" 2>/dev/null || true
      chmod 755 "$_dst" 2>/dev/null || true
    fi
    ;;
  esac
done
unset _hf _src _dst _hdd _data
# NEVER-AGAIN: umask 000 made unit files 666/777 → systemd console spam
chmod 644 /etc/systemd/system/ps4-*.service /etc/systemd/system/ps4-*.timer 2>/dev/null || true
# Boot-speed: never timeout 15 × N on the critical path (was ~52s).
sctl() { systemctl "$@" 2>/dev/null || true; }
# File-level speedups (skip systemctl when already done)
[[ -L /etc/systemd/system/ntpdate.service ]] \
  || { sctl disable ntpdate.service; sctl mask ntpdate.service; }
# 16s+ on blame — mask wait-online (SSH-safe; does not stop NM); skip D-Bus call when already masked
[[ "$(readlink /etc/systemd/system/NetworkManager-wait-online.service 2>/dev/null || true)" == "/dev/null" ]] \
  || { sctl disable NetworkManager-wait-online.service; sctl mask NetworkManager-wait-online.service; }

# Boot-speed: this unit is Before=desktop-prep and used to block ~18s.
# The one check before X is later in this script. Stamp skips it when unchanged.
if [[ -L /etc/systemd/system/multi-user.target.wants/ps4-jwmrc-failsafe.service ]]; then
  sctl disable ps4-jwmrc-failsafe.service
  rm -f /etc/systemd/system/multi-user.target.wants/ps4-jwmrc-failsafe.service
fi

# Docker stays running if it is already up. Next boot starts it from the
# graphical timer so it does not compete with desktop-prep for the disk.
_timer_src=
_hdd_timer=$HDD/ps4-docker-after-desktop.timer
_data_timer=/data/linux/boot/ps4-docker-after-desktop.timer
if [ -f "$_hdd_timer" ] && [ -r "$_hdd_timer" ]; then
  _timer_src=$_hdd_timer
fi
if [ -f "$_data_timer" ] && [ -r "$_data_timer" ]; then
  if [ -z "$_timer_src" ] || [ "$_data_timer" -nt "$_timer_src" ]; then
    _timer_src=$_data_timer
  fi
fi
_timer_dst=/etc/systemd/system/ps4-docker-after-desktop.timer
if [ -n "$_timer_src" ] && [ -f "$_timer_src" ]; then
  if ! cmp -s "$_timer_src" "$_timer_dst" 2>/dev/null; then
    cp -f "$_timer_src" "$_timer_dst" 2>/dev/null || true
    chmod 644 "$_timer_dst" 2>/dev/null || true
    sctl daemon-reload
  fi
fi
if [ -f "$_timer_dst" ]; then
  if [[ ! -L /etc/systemd/system/graphical.target.wants/ps4-docker-after-desktop.timer ]]; then
    sctl enable ps4-docker-after-desktop.timer
  fi
  if [[ -L /etc/systemd/system/multi-user.target.wants/docker.service ]]; then
    sctl disable docker.service
  fi
fi
unset _timer_src _timer_dst _hdd_timer _data_timer

# NEVER-AGAIN 2026-12-16: systemctl mask getty@tty* persists across reboot.
# If desktop-launch then fails (I/O / VT), boot lands on kernel logs with no X and no login.
for _g in getty@tty1 getty@tty2 getty@tty3; do
  if [[ -L /etc/systemd/system/${_g}.service ]] || [[ -f /etc/systemd/system/${_g}.service ]]; then
    sctl unmask "${_g}.service"
    rm -f "/etc/systemd/system/${_g}.service" 2>/dev/null || true
  fi
done
unset _g
step "unmasked getty@tty1/2/3 (never leave masked)"

# HDMI: two products via ps4-boot-display (file logs always via ps4_boot_log below).
_BDISP=
for _d in /usr/local/sbin/ps4-boot-display.sh /data/linux/boot/ps4-boot-display.sh \
  "$HDD/ps4-boot-display.sh" /bin/ps4-boot-display.sh; do
  [[ -x "$_d" ]] && _BDISP=$_d && break
done
if [[ -n "$_BDISP" ]]; then
  _bd_mode=$("$_BDISP" resolve 2>/dev/null || echo animation)
  if [[ "$_bd_mode" = logs ]]; then
    "$_BDISP" arch-pre-logs >/dev/null 2>&1 || true
    step "logs product — reclaimed fbcon (ps4-boot-display)"
  else
    "$_BDISP" arch-pre-anim >/dev/null 2>&1 || true
    step "anim boot — keep fb splash until X startup cover"
  fi
else
  step "WARN ps4-boot-display missing — HDMI product not applied"
fi
unset _BDISP _bd_mode _d

# Mask broken/dangerous units (symlink to /dev/null — no systemctl wait)
ln -sf /dev/null /etc/systemd/system/ps4-desktop.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/ps4-desktop.service 2>/dev/null || true
ln -sf /dev/null /etc/systemd/system/ps4-startx.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/ps4-startx.service 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service 2>/dev/null || true

# Full permissions + xserverrc (fail-open stamp: skip when script + Xwrapper + sudoers unchanged)
_PERMS_STAMP=/var/cache/ps4/perms-ok.stamp
_perms_fp() {
  local f mt sz
  for f in /usr/local/sbin/ps4-fix-permissions.sh /etc/X11/Xwrapper.config /etc/sudoers.d/psxita-nopasswd; do
    [ -f "$f" ] || return 1
    mt=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null) || return 1
    sz=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null) || return 1
    printf '%s|%s|%s\n' "$f" "$mt" "$sz"
  done
}
_perms_cur=$(_perms_fp 2>/dev/null || true)
if [ -n "$_perms_cur" ] && [ -f "$_PERMS_STAMP" ] && [ "$(cat "$_PERMS_STAMP" 2>/dev/null || true)" = "$_perms_cur" ]; then
  step "skip ps4-fix-permissions (cache stamp ok)"
else
  if [ -x /usr/local/sbin/ps4-fix-permissions.sh ]; then
    /usr/local/sbin/ps4-fix-permissions.sh psxita || true
  elif [ -x "$HDD/ps4-fix-permissions.sh" ]; then
    bash "$HDD/ps4-fix-permissions.sh" psxita || true
  elif [ -x /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh ]; then
    /usr/local/sbin/ps4-fix-xorg-wrap-devnull.sh psxita || true
  elif [ -x "$HDD/ps4-fix-xorg-wrap-devnull.sh" ]; then
    bash "$HDD/ps4-fix-xorg-wrap-devnull.sh" psxita || true
  fi
  _perms_cur=$(_perms_fp 2>/dev/null || true)
  if [ -n "$_perms_cur" ]; then
    [ -e /var/cache/ps4 ] || mkdir -p /var/cache/ps4 2>/dev/null || true
    printf '%s\n' "$_perms_cur" >"$_PERMS_STAMP" 2>/dev/null || true
  fi
fi
unset _PERMS_STAMP _perms_cur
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

# Install startx-once helper only if changed (desktop-launch already synced via newer-copy loop above)
step "install helpers"
for src in "$HDD/ps4-startx-once.sh" /usr/local/sbin/ps4-startx-once.sh; do
  [ -f "$src" ] || continue
  if ! cmp -s "$src" /home/psxita/.ps4-startx-once 2>/dev/null; then
    cp -f "$src" /home/psxita/.ps4-startx-once
    chmod 755 /home/psxita/.ps4-startx-once
    chown psxita:psxita /home/psxita/.ps4-startx-once
  fi
done

step "profile hooks (no bare exec startx)"
_PROF_WANT='# PS4: never bare exec startx (getty start-limit / black HDMI 2026-12-16)
[[ -f ~/.bashrc ]] && . ~/.bashrc
# Desktop is launched by ps4-desktop-launch.sh (root X + jwm). Profile is fallback only.
[[ -f ~/.ps4-startx-once ]] && source ~/.ps4-startx-once'
for pf in /home/psxita/.bash_profile /home/psxita/.profile; do
  if [ ! -f "$pf" ] || [ "$(cat "$pf" 2>/dev/null || true)" != "$_PROF_WANT" ]; then
    printf '%s\n' "$_PROF_WANT" >"$pf"
    chown psxita:psxita "$pf" 2>/dev/null || true
  fi
done
unset _PROF_WANT

# Product-specific vtcon/printk handled above via ps4-boot-display arch-pre-*.
printf '0' >/sys/class/graphics/fb0/blank 2>/dev/null || true
step "fb unblank (frame buffer only)"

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
# Boot-speed: full dock-forbid is ~30s; skip when stamp already present (reap only).
step "tray dock-forbid (shortcuts-only; no foreign StatusIcons)"
if [ -f /usr/local/share/ps4/PS4-TRAY-SHORTCUTS-ONLY ]; then
  step "skip dock-forbid install (stamp ok) — reap only"
  _uid=$(id -u psxita 2>/dev/null || echo 1000)
  for _m in pasystray nm-applet blueman-tray; do
    pkill -u "$_uid" -x "$_m" 2>/dev/null || true
  done
  unset _uid _m
elif [ -x /usr/local/sbin/ps4-tray-dock-forbid.sh ]; then
  /usr/local/sbin/ps4-tray-dock-forbid.sh >/dev/null 2>&1 || true
elif [ -x "$HDD/ps4-tray-dock-forbid.sh" ]; then
  bash "$HDD/ps4-tray-dock-forbid.sh" >/dev/null 2>&1 || true
elif [ -x /usr/local/sbin/ps4-blueman-divert-tray.sh ]; then
  /usr/local/sbin/ps4-blueman-divert-tray.sh >/dev/null 2>&1 || true
fi

# Language switcher: prerender EN/UA + golden kb-tray + jwmrc startup order (pre-X).
step "language tray boot-prep (prerender glyphs + golden preboot)"
for _kp in \
  /usr/local/sbin/ps4-kb-tray-boot-prep.sh \
  "$HDD/ps4-kb-tray-boot-prep.sh" \
  /data/linux/boot/ps4-kb-tray-boot-prep.sh \
  "$(dirname "$0")/ps4-kb-tray-boot-prep.sh"
do
  [ -x "$_kp" ] || continue
  timeout 25 "$_kp" >/dev/null 2>&1 || true
  break
done
unset _kp

# Fast UI heal (tray/Start/desktop helpers + jwmrc) — hard ≤10s via size cache
step "ui boot heal ≤10s (tray/Start/desktop files)"
if [ -x /usr/local/sbin/ps4-ui-boot-heal.sh ]; then
  timeout 10 /usr/local/sbin/ps4-ui-boot-heal.sh boot >/dev/null 2>&1 || true
elif [ -x "$HDD/ps4-ui-boot-heal.sh" ]; then
  timeout 10 bash "$HDD/ps4-ui-boot-heal.sh" boot >/dev/null 2>&1 || true
fi

# Start-menu failsafe BEFORE launch only (polish must not thrash jwmrc on critical path)
step "jwmrc start-menu failsafe (before launch)"
if [ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]; then
  /usr/local/sbin/ps4-jwmrc-failsafe.sh psxita >/dev/null 2>&1 || true
elif [ -x "$HDD/ps4-jwmrc-failsafe.sh" ]; then
  bash "$HDD/ps4-jwmrc-failsafe.sh" psxita >/dev/null 2>&1 || true
fi

# --- FAST PATH: xinitrc + launch; polish async (boot-speed 2026-12-18) ---
step "xinitrc early (jwm)"
if [ -f "$HDD/ps4-want-mate" ] && [ -x /usr/bin/mate-session ]; then
  _XINIT_WANT=$'#!/bin/sh\nexec mate-session >/tmp/mate-session.log 2>&1'
else
  _XINIT_WANT=$'#!/bin/sh\nexec jwm >/tmp/jwm-session.log 2>&1'
fi
if [ ! -f /home/psxita/.xinitrc ] || [ "$(cat /home/psxita/.xinitrc 2>/dev/null || true)" != "$_XINIT_WANT" ]; then
  printf '%s\n' "$_XINIT_WANT" >/home/psxita/.xinitrc
  chmod 755 /home/psxita/.xinitrc
  chown psxita:psxita /home/psxita/.xinitrc
fi
unset _XINIT_WANT

step "launch desktop EARLY (root X + jwm)"
# Launch/jwmrc self-log via logger — never >> SoT (bare OK/state=/tool stderr)
if [ -x /usr/local/sbin/ps4-desktop-launch.sh ]; then
  /usr/local/sbin/ps4-desktop-launch.sh >/dev/null 2>&1 \
    && step "ready desktop launched early xbin=$XBIN" \
    || step "desktop-launch EARLY FAILED xbin=$XBIN"
elif [ -x "$HDD/ps4-desktop-launch.sh" ]; then
  bash "$HDD/ps4-desktop-launch.sh" >/dev/null 2>&1 \
    && step "ready desktop launched early xbin=$XBIN" \
    || step "desktop-launch EARLY FAILED xbin=$XBIN"
else
  step "MISSING ps4-desktop-launch.sh"
fi

# Install polish helper + unit, hand off, EXIT when WM is up.
_polish_src=
for _cand in \
  "$HDD/ps4-desktop-polish.sh" \
  /usr/local/sbin/ps4-desktop-polish.sh \
  "$(dirname "$0")/ps4-desktop-polish.sh" \
  /home/psxita/dev/ps4-linux-pro/scripts/linux-postinstall/ps4-desktop-polish.sh
do
  [ -f "$_cand" ] || continue
  _polish_src=$_cand
  break
done
if [ -n "${_polish_src:-}" ]; then
  install -m 0755 "$_polish_src" /usr/local/sbin/ps4-desktop-polish.sh 2>/dev/null \
    || cp -f "$_polish_src" /usr/local/sbin/ps4-desktop-polish.sh
  chmod 755 /usr/local/sbin/ps4-desktop-polish.sh 2>/dev/null || true
  cp -f /usr/local/sbin/ps4-desktop-polish.sh "$HDD/ps4-desktop-polish.sh" 2>/dev/null || true
fi
unset _cand _polish_src
if [ -f "$HDD/ps4-desktop-polish.service" ]; then
  cp -f "$HDD/ps4-desktop-polish.service" /etc/systemd/system/ps4-desktop-polish.service
fi
if [ ! -f /etc/systemd/system/ps4-desktop-polish.service ]; then
  cat >/etc/systemd/system/ps4-desktop-polish.service <<'UNIT'
[Unit]
Description=PS4 desktop polish (async; after WM)
DefaultDependencies=no
After=ps4-desktop-prep.service local-fs.target
[Service]
Type=oneshot
ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-desktop-polish.sh
RemainAfterExit=yes
KillMode=process
TimeoutStartSec=300
[Install]
WantedBy=multi-user.target
UNIT
fi
systemctl daemon-reload 2>/dev/null || true
systemctl enable ps4-desktop-polish.service 2>/dev/null || true
# Off critical chain: after-prep jwmrc used to wait on 5min prep
systemctl disable --now ps4-jwmrc-failsafe-after-prep.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/ps4-jwmrc-failsafe-after-prep.service 2>/dev/null || true

if pgrep -x Xorg >/dev/null 2>&1 && pgrep -x jwm >/dev/null 2>&1; then
  step "WM up — start polish async + exit prep (boot-speed)"
  if command -v ps4_desktop_polish_stamp_begin >/dev/null 2>&1; then
    ps4_desktop_polish_stamp_begin
  else
    date +%s >/run/ps4-desktop-polish-active 2>/dev/null || true
  fi
  systemctl start --no-block ps4-desktop-polish.service 2>/dev/null \
    || nohup /usr/local/sbin/ps4-desktop-polish.sh >/dev/null 2>&1 &
  if [ -f "$HDD/ps4-desktop-ensure.sh" ]; then
    cp -f "$HDD/ps4-desktop-ensure.sh" /usr/local/sbin/ps4-desktop-ensure.sh 2>/dev/null || true
    chmod 755 /usr/local/sbin/ps4-desktop-ensure.sh 2>/dev/null || true
  fi
  if [ -f "$HDD/ps4-desktop-ensure.service" ]; then
    cp -f "$HDD/ps4-desktop-ensure.service" /etc/systemd/system/ps4-desktop-ensure.service 2>/dev/null || true
  fi
  if [ -f "$HDD/ps4-desktop-ensure.timer" ]; then
    cp -f "$HDD/ps4-desktop-ensure.timer" /etc/systemd/system/ps4-desktop-ensure.timer 2>/dev/null || true
  fi
  systemctl enable ps4-desktop-ensure.timer 2>/dev/null || true
  # Timer starts when polish finishes (ps4-desktop-polish.sh) — not during async polish.
  # NEVER-AGAIN: language EN/UA StatusIcon + order-lock watch must stay up forever
  for _kf in ps4-kb-tray-keepalive.sh ps4-kb-tray-keepalive.service ps4-kb-tray-keepalive.timer; do
    if [ -f "$HDD/$_kf" ]; then
      case "$_kf" in
        *.sh)
          cp -f "$HDD/$_kf" /usr/local/sbin/"$_kf" 2>/dev/null || true
          chmod 755 /usr/local/sbin/"$_kf" 2>/dev/null || true
          ;;
        *)
          cp -f "$HDD/$_kf" /etc/systemd/system/"$_kf" 2>/dev/null || true
          ;;
      esac
    fi
  done
  systemctl daemon-reload 2>/dev/null || true
  systemctl enable ps4-kb-tray-keepalive.timer 2>/dev/null || true
  systemctl start --no-block ps4-kb-tray-keepalive.timer 2>/dev/null || true
  systemctl start --no-block ps4-kb-tray-keepalive.service 2>/dev/null || true
  for _kf in ps4-pcmanfm-desktop-keepalive.sh ps4-pcmanfm-desktop-keepalive.service ps4-pcmanfm-desktop-keepalive.timer; do
  _kf_src=
  for _d in "$HDD" /data/linux/boot; do
    [ -f "$_d/$_kf" ] && [ -r "$_d/$_kf" ] && _kf_src="$_d/$_kf" && break
  done
  [ -n "$_kf_src" ] || continue
    case "$_kf" in
      *.sh)
        cp -f "$_kf_src" /usr/local/sbin/"$_kf" 2>/dev/null || true
        chmod 755 /usr/local/sbin/"$_kf" 2>/dev/null || true
        ;;
      *)
        cp -f "$_kf_src" /etc/systemd/system/"$_kf" 2>/dev/null || true
        ;;
    esac
  done
  systemctl daemon-reload 2>/dev/null || true
  systemctl enable ps4-pcmanfm-desktop-keepalive.timer 2>/dev/null || true
  systemctl start --no-block ps4-pcmanfm-desktop-keepalive.timer 2>/dev/null || true
  systemctl start --no-block ps4-pcmanfm-desktop-keepalive.service 2>/dev/null || true
  # NEVER-AGAIN: wedged X (xset dead) after GPU hang left KB/mouse dead
  if [ -f "$HDD/ps4-x-input-watchdog.sh" ]; then
    cp -f "$HDD/ps4-x-input-watchdog.sh" /usr/local/sbin/ps4-x-input-watchdog.sh 2>/dev/null || true
    chmod 755 /usr/local/sbin/ps4-x-input-watchdog.sh 2>/dev/null || true
  fi
  if [ -f "$HDD/ps4-x-input-watchdog.service" ]; then
    cp -f "$HDD/ps4-x-input-watchdog.service" /etc/systemd/system/ps4-x-input-watchdog.service 2>/dev/null || true
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable ps4-x-input-watchdog.service 2>/dev/null || true
    systemctl start --no-block ps4-x-input-watchdog.service 2>/dev/null || true
  fi
  # Next-boot sidecar + WoW launcher from HDD (file copy / tar extract only).
  for _wf in wow-forever-launch-ps4.sh ps4-mesa-sidecar-install.sh; do
    _wf_src=
    for _d in "$HDD" /data/linux/boot; do
      [ -f "$_d/$_wf" ] && [ -r "$_d/$_wf" ] && _wf_src="$_d/$_wf" && break
    done
    [ -n "$_wf_src" ] || continue
    cp -f "$_wf_src" /usr/local/sbin/"$_wf" 2>/dev/null || true
    chmod 755 /usr/local/sbin/"$_wf" 2>/dev/null || true
  done
  if [ -x /usr/local/sbin/ps4-mesa-sidecar-install.sh ]; then
    /usr/local/sbin/ps4-mesa-sidecar-install.sh >/dev/null 2>&1 || true
  fi
  step "done early mono=$(ps4_boot_mono 2>/dev/null || echo '?')"
  exit 0
fi

step "WM not up — run polish inline (degraded path)"
if [ -x /usr/local/sbin/ps4-desktop-polish.sh ]; then
  /usr/local/sbin/ps4-desktop-polish.sh >/dev/null 2>&1 || true
else
  step "MISSING ps4-desktop-polish.sh"
fi
step "done degraded mono=$(ps4_boot_mono 2>/dev/null || echo '?')"
exit 0
