#!/usr/bin/env bash
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
# Never-again boot warning heal — FAIL-SAFE for networking.
# Config / permissions / systemd drop-ins only. Never tear down live Wi‑Fi/SSH.
set -u
LOG=/tmp/ps4-heal-boot-warnings.log
exec >>"$LOG" 2>&1
echo "=== heal-boot-warnings $(date -Is 2>/dev/null || date) uname=$(uname -r) ==="

[[ "$(id -u)" -eq 0 ]] || { echo "need root"; exit 1; }
mount -o remount,rw,errors=continue / 2>/dev/null || true
umask 022

# shellcheck source=/dev/null
for lib in /usr/local/lib/ps4-net-failsafe.sh /ps4hdd/system/boot/ps4-net-failsafe.sh \
           "$(cd "$(dirname "$0")" 2>/dev/null && pwd)/../lib/ps4-net-failsafe.sh"; do
  [[ -f "$lib" ]] && . "$lib" && break
done

fix_perms_quiet_conf() {
  echo "-- systemd quiet conf world-writable"
  for f in /etc/systemd/system.conf.d/99-ps4-quiet.conf \
           /etc/systemd/journald.conf.d/99-ps4-quiet.conf \
           /etc/systemd/logind.conf.d/99-ps4.conf \
           /etc/sysctl.d/99-ps4-quiet-console.conf; do
    [[ -f "$f" ]] || continue
    chmod 644 "$f" || true
    chown root:root "$f" 2>/dev/null || true
  done
  # 99-ps4.conf (no hyphen suffix) + 99-ps4-*.conf
  find /etc/systemd -type f \( -name '99-ps4.conf' -o -name '99-ps4-*.conf' \) -exec chmod 644 {} + 2>/dev/null || true
}

fix_hidepid() {
  echo "-- hidepid / ProtectProc=invisible on kernel 5.4"
  if [[ -x /usr/local/sbin/fix-hidepid-ps4.sh ]]; then
    bash /usr/local/sbin/fix-hidepid-ps4.sh || true
  elif [[ -x /ps4hdd/system/boot/fix-hidepid-ps4.sh ]]; then
    bash /ps4hdd/system/boot/fix-hidepid-ps4.sh || true
  fi
  install -d /etc/systemd/system/service.d /etc/systemd/user/service.d
  cat >/etc/systemd/system/service.d/00-ps4-no-hidepid.conf <<'EOF'
[Service]
ProtectProc=default
EOF
  cat >/etc/systemd/user/service.d/00-ps4-no-hidepid.conf <<'EOF'
[Service]
ProtectProc=default
EOF
  chmod 644 /etc/systemd/system/service.d/00-ps4-no-hidepid.conf \
            /etc/systemd/user/service.d/00-ps4-no-hidepid.conf
}

fix_steam_group() {
  echo "-- steamcontroller udev group"
  getent group steamcontroller >/dev/null 2>&1 || groupadd -r steamcontroller 2>/dev/null || \
    groupadd steamcontroller 2>/dev/null || true
  id psxita >/dev/null 2>&1 && usermod -aG steamcontroller,input psxita 2>/dev/null || true
}

fix_samba_conf_only() {
  echo "-- samba smb.conf (file only; no service restart while SSH may be up)"
  local conf=/etc/samba/smb.conf
  [[ -f "$conf" ]] || return 0
  cp -a "$conf" "$conf.bak-heal-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
  if grep -qE '^[[:space:]]*unix extensions' "$conf"; then
    sed -i '/^[[:space:]]*unix extensions[[:space:]]*=/d' "$conf"
    if grep -q '^\[global\]' "$conf"; then
      sed -i '/^\[global\]/a\   unix extensions = no' "$conf"
    else
      printf '%s\n' '[global]' '   unix extensions = no' '' | cat - "$conf" >"$conf.tmp" && mv "$conf.tmp" "$conf"
    fi
  fi
  awk '/^[[:space:]]*unix extensions/{ if (seen++) next } { print }' "$conf" >"$conf.tmp" && mv "$conf.tmp" "$conf"
  for u in smb nmb smbd nmbd; do
    install -d "/etc/systemd/system/${u}.service.d"
    cat >"/etc/systemd/system/${u}.service.d/00-ps4-network-online.conf" <<'EOF'
[Unit]
After=network-online.target NetworkManager-wait-online.service
Wants=network-online.target
EOF
    chmod 644 "/etc/systemd/system/${u}.service.d/00-ps4-network-online.conf"
  done 2>/dev/null || true
}

fix_pulse_polkit_dunst() {
  echo "-- pulse / polkit / dunst"
  mkdir -p /etc/pulse/default.pa.d
  chmod 755 /etc/pulse/default.pa.d
  local agent=/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1
  if [[ -x "$agent" ]]; then
    for desk in /home/psxita/.config/autostart/polkit-gnome.desktop \
                /etc/xdg/autostart/xfce-polkit-gnome-authentication-agent-1.desktop; do
      [[ -f "$desk" ]] || continue
      sed -i "s|^Exec=.*|Exec=$agent|" "$desk"
      chmod 644 "$desk"
    done
  fi
  if [[ -f /usr/lib/systemd/user/dunst.service ]]; then
    install -d /etc/systemd/user/dunst.service.d
    cat >/etc/systemd/user/dunst.service.d/00-ps4-soft.conf <<'EOF'
[Service]
Restart=on-failure
RestartSec=3
SuccessExitStatus=1 2
EOF
    chmod 644 /etc/systemd/user/dunst.service.d/00-ps4-soft.conf
  fi
}

fix_dhcpcd_unit_file_only() {
  echo "-- dhcpcd: disable unit for next boot only (never --now/mask/pkill)"
  systemctl disable dhcpcd.service 2>/dev/null || true
}

fix_dual_net_files_only() {
  echo "-- dual-net: install scripts/unit only (no live nmcli)"
  if [[ -x /ps4hdd/system/boot/enable-dual-net-ps4.sh ]]; then
    SELF=$(readlink -f /ps4hdd/system/boot/enable-dual-net-ps4.sh 2>/dev/null || true)
    DEST=/usr/local/sbin/enable-dual-net-ps4.sh
    DEST_R=$(readlink -f "$DEST" 2>/dev/null || true)
    if [[ -n "$SELF" && "$SELF" != "$DEST_R" ]]; then
      install -m 0755 /ps4hdd/system/boot/enable-dual-net-ps4.sh "$DEST" 2>/dev/null || true
    fi
  fi
  # Copy failsafe lib into place
  for src in /ps4hdd/system/boot/ps4-net-failsafe.sh /data/linux/boot/ps4-net-failsafe.sh; do
    if [[ -f "$src" ]]; then
      install -d /usr/local/lib
      install -m 0644 "$src" /usr/local/lib/ps4-net-failsafe.sh 2>/dev/null || true
      break
    fi
  done
  systemctl reset-failed ps4-dual-net.service 2>/dev/null || true
  systemctl enable ps4-dual-net.service 2>/dev/null || true
}

fix_dev_null_mode() {
  # NEVER-AGAIN 2026-12-18: /dev/null as 644 → every `>/dev/null` Permission denied
  # (profile.d, scripts) → looks like freeze + eternity boot.
  echo "-- /dev/null must be crw-rw-rw- (1,3)"
  if [[ ! -c /dev/null ]]; then
    rm -f /dev/null 2>/dev/null || true
    mknod -m 666 /dev/null c 1 3 2>/dev/null || true
  else
    chmod 666 /dev/null 2>/dev/null || true
  fi
  chown root:root /dev/null 2>/dev/null || true
}

fix_systemd_unit_modes() {
  # NEVER-AGAIN 2026-12-18: umask 000 → unit files 666/777 → PID1 paints
  # "Configuration file … world-writable/executable" on HDMI (breaks LOGGER-ONLY).
  echo "-- systemd unit modes 0644 (no world-writable / no +x on units)"
  shopt -s nullglob
  for f in /etc/systemd/system/ps4-*.service /etc/systemd/system/ps4-*.timer \
           /etc/systemd/system/ps4-*.service.d/*.conf; do
    [[ -f "$f" && ! -L "$f" ]] || continue
    chmod 644 "$f" 2>/dev/null || true
  done
  shopt -u nullglob
}

fix_hdmi_unit_no_cycle() {
  # After=graphical + WantedBy=multi-user → ordering cycle (jobs deleted).
  echo "-- HDMI stay-on/bounce/bravia: After=prep, no graphical cycle"
  for u in ps4-display-stay-on ps4-hdmi-bounce-once ps4-hdmi-bravia-heal; do
    f=/etc/systemd/system/${u}.service
    [[ -f "$f" ]] || continue
    if grep -q 'After=graphical.target' "$f" 2>/dev/null; then
      sed -i 's/^After=graphical.target.*/After=ps4-desktop-prep.service multi-user.target/' "$f" 2>/dev/null || true
      sed -i '/^Wants=graphical.target/d' "$f" 2>/dev/null || true
      chmod 644 "$f" 2>/dev/null || true
    fi
  done
  # 2026-12-18: boot picture is already fine — the blind 720p→1080p bounce after
  # desktop only caused a 1s blink/white-noise. Keep it off (next boot; no --now).
  # Recovery stays: ps4-hdmi-bravia-heal (only when picture is bad) + Space+Enter.
  if systemctl is-enabled ps4-hdmi-bounce-once.service >/dev/null 2>&1; then
    systemctl disable ps4-hdmi-bounce-once.service >/dev/null 2>&1 || true
  fi
}

fix_logger_sot_from_data() {
  # NEVER-AGAIN Boot I: packed initramfs cp's stale /bin/ps4-hush-console.sh over
  # Arch every Boot (wiped _skip_vtcon). Re-apply SoT from /data before desktop.
  echo "-- LOGGER-ONLY SoT from /data/linux/boot (override packed init)"
  local srcdst
  for srcdst in \
    ps4-hush-console.sh \
    ps4-boot-log.sh \
    ps4-desktop-pre.sh \
    ps4-boot-failsafe.sh
  do
    if [[ -x /data/linux/boot/$srcdst ]]; then
      cp -f "/data/linux/boot/$srcdst" "/usr/local/sbin/$srcdst" 2>/dev/null || true
      chmod 755 "/usr/local/sbin/$srcdst" 2>/dev/null || true
      echo "-- restored $srcdst from /data"
    fi
  done
  # Units: no sudo, printk-quiet present (init old heredoc may reintroduce sudo)
  if [[ -f /etc/systemd/system/ps4-hush-console.service ]]; then
    sed -i 's|^ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-hush-console.sh logs|ExecStart=/usr/local/sbin/ps4-hush-console.sh logs|' \
      /etc/systemd/system/ps4-hush-console.service 2>/dev/null || true
  fi
}

_ps4_heal_wants_logs_hdmi() {
  grep -q 'ps4_bootdisp=logs' /proc/cmdline 2>/dev/null && return 0
  grep -q 'ps4_bootdisp=logs' /run/ps4-cmdline 2>/dev/null && return 0
  local bd
  for f in /run/ps4-boot-display /ps4hdd/system/boot/ps4-boot-display.txt /data/linux/boot/ps4-boot-display.txt; do
    [[ -f "$f" ]] || continue
    bd=$(tr -d ' \n\r\t' <"$f" 2>/dev/null | tr 'A-Z' 'a-z')
    case "$bd" in
      logs | log | verbose | console | text) return 0 ;;
    esac
  done
  return 1
}

fix_systemd_logger_only_conf() {
  # Kill raw PID1 "configuration file" / multi-user status on HDMI (LOGGER-ONLY).
  echo "-- systemd Manager ShowStatus=no / LogTarget=journal"
  mkdir -p /etc/systemd/system.conf.d
  _src=
  for _c in /ps4hdd/system/boot/ps4-logger-only.conf /data/linux/boot/ps4-logger-only.conf; do
    [[ -f "$_c" ]] && _src=$_c && break
  done
  if [[ -n "$_src" ]]; then
    cp -f "$_src" /etc/systemd/system.conf.d/ps4-logger-only.conf
  else
    cat >/etc/systemd/system.conf.d/ps4-logger-only.conf <<'SL'
[Manager]
ShowStatus=no
LogLevel=warning
LogTarget=journal
DefaultStandardOutput=journal
DefaultStandardError=journal
SL
  fi
  chmod 644 /etc/systemd/system.conf.d/ps4-logger-only.conf 2>/dev/null || true
  # NEVER-AGAIN 2026-12-18: raw `audit: type=1130/1131/1138` on HDMI after switch_root
  # NEVER-AGAIN Boot I photo: 99-ps4-quiet-console.conf had printk=6 and sorted
  # AFTER 99-ps4-logger-only → undid quiet → audit cliff until hush-early.
  echo "-- audit disabled (auditctl -e 0 + sysctl stamp; cmdline audit=0 next Boot)"
  mkdir -p /etc/sysctl.d /etc/systemd/system-generators
  # Kill/overwrite any printk-loud drop-ins (name order must not win over quiet)
  rm -f /etc/sysctl.d/99-ps4-quiet-console.conf 2>/dev/null || true
  cat >/etc/sysctl.d/99-ps4-quiet-console.conf <<'SYS'
# LOGGER-ONLY (was printk=6 — NEVER again). Same value as zzz logger-only.
kernel.printk = 1 4 1 7
SYS
  cat >/etc/sysctl.d/zzz-ps4-logger-only.conf <<'SYS'
# LOGGER-ONLY: last sysctl.d win — unified logger owns HDMI text
kernel.printk = 1 4 1 7
SYS
  rm -f /etc/sysctl.d/99-ps4-logger-only.conf 2>/dev/null || true
  chmod 644 /etc/sysctl.d/99-ps4-quiet-console.conf /etc/sysctl.d/zzz-ps4-logger-only.conf 2>/dev/null || true
  sysctl -p /etc/sysctl.d/zzz-ps4-logger-only.conf >/dev/null 2>&1 || true
  # Generator: quiet printk BEFORE any sysinit unit (beats audit type=1130 race)
  cat >/etc/systemd/system-generators/ps4-logger-only-quiet <<'GEN'
#!/bin/sh
# PS4 LOGGER-ONLY — runs before units; keep HDMI free of raw kmsg/audit.
printf '1 4 1 7' >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 1 2>/dev/null || true
command -v auditctl >/dev/null 2>&1 && auditctl -e 0 >/dev/null 2>&1 || true
exit 0
GEN
  chmod 755 /etc/systemd/system-generators/ps4-logger-only-quiet 2>/dev/null || true
  if command -v auditctl >/dev/null 2>&1; then
    auditctl -e 0 >/dev/null 2>&1 || true
  fi
  mkdir -p /etc/systemd/system/sysinit.target.wants
  if _ps4_heal_wants_logs_hdmi; then
    # Ultra-early quiet + continue-logs (next Boot) — closes /sbin/init cliff
    echo "-- ps4-printk-quiet + hush-early (LOGGER-ONLY cliff)"
    cat >/etc/systemd/system/ps4-printk-quiet.service <<'PQ'
[Unit]
Description=PS4 printk quiet before sysinit (LOGGER-ONLY)
DefaultDependencies=no
Before=sysinit.target systemd-sysctl.service systemd-journald.service systemd-udevd.service systemd-tmpfiles-setup-dev.service
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'printf "1 4 1 7" >/proc/sys/kernel/printk 2>/dev/null; dmesg -n 1 2>/dev/null; command -v auditctl >/dev/null 2>&1 && auditctl -e 0 >/dev/null 2>&1; touch /run/ps4-printk-quieted /run/ps4-logger-only /run/ps4-console-live 2>/dev/null; true'
RemainAfterExit=yes
[Install]
WantedBy=sysinit.target
PQ
    cat >/etc/systemd/system/ps4-hush-console-early.service <<'HUE'
[Unit]
Description=PS4 unified logger continue after local-fs
DefaultDependencies=no
After=local-fs.target ps4-printk-quiet.service
Before=basic.target ps4-hush-console.service
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'printf "1 4 1 7" >/proc/sys/kernel/printk 2>/dev/null; dmesg -n 1 2>/dev/null; command -v auditctl >/dev/null 2>&1 && auditctl -e 0 >/dev/null 2>&1; for f in ps4-boot-log.sh ps4-hush-console.sh; do [ -x /data/linux/boot/$f ] && cp -f /data/linux/boot/$f /usr/local/sbin/$f && chmod 755 /usr/local/sbin/$f; done; B=/usr/local/sbin/ps4-boot-log.sh; [ -x "$B" ] && "$B" continue-logs; true'
RemainAfterExit=yes
[Install]
WantedBy=sysinit.target
HUE
    cat >/etc/systemd/system/ps4-hush-console.service <<'HU'
[Unit]
Description=PS4 console mode (logs=unified quiet; anim=unbind)
DefaultDependencies=no
After=local-fs.target ps4-ensure-ttys.service ps4-hush-console-early.service
Before=getty@tty1.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-hush-console.sh logs
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
HU
    ln -sf ../ps4-printk-quiet.service /etc/systemd/system/sysinit.target.wants/ps4-printk-quiet.service
    ln -sf ../ps4-hush-console-early.service /etc/systemd/system/sysinit.target.wants/ps4-hush-console-early.service
    chmod 644 /etc/systemd/system/ps4-printk-quiet.service \
      /etc/systemd/system/ps4-hush-console-early.service \
      /etc/systemd/system/ps4-hush-console.service 2>/dev/null || true
  else
    echo "-- ps4-printk-quiet + hush anim (no HDMI boot logs until desktop cover)"
    cat >/etc/systemd/system/ps4-printk-quiet.service <<'PQ'
[Unit]
Description=PS4 printk quiet (Boot animation)
DefaultDependencies=no
Before=sysinit.target systemd-sysctl.service systemd-journald.service
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'printf "0 0 0 0" >/proc/sys/kernel/printk 2>/dev/null; dmesg -n 0 2>/dev/null; command -v auditctl >/dev/null 2>&1 && auditctl -e 0 >/dev/null 2>&1; touch /run/ps4-anim-product-active /run/ps4-printk-quieted 2>/dev/null; rm -f /run/ps4-console-live /run/ps4-logger-only 2>/dev/null; true'
RemainAfterExit=yes
[Install]
WantedBy=sysinit.target
PQ
    rm -f /etc/systemd/system/sysinit.target.wants/ps4-hush-console-early.service 2>/dev/null || true
    ln -sf /dev/null /etc/systemd/system/ps4-hush-console-early.service 2>/dev/null || true
    cat >/etc/systemd/system/ps4-hush-console.service <<'HU'
[Unit]
Description=PS4 console hush (Boot animation — vtcon off)
DefaultDependencies=no
After=local-fs.target ps4-printk-quiet.service ps4-ensure-ttys.service
Before=getty@tty1.service ps4-desktop-prep.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ps4-hush-console.sh anim
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
HU
    ln -sf ../ps4-printk-quiet.service /etc/systemd/system/sysinit.target.wants/ps4-printk-quiet.service
    chmod 644 /etc/systemd/system/ps4-printk-quiet.service \
      /etc/systemd/system/ps4-hush-console.service 2>/dev/null || true
  fi
  if [[ -f /etc/systemd/system/ps4-hush-console.service ]]; then
    sed -i 's|^ExecStart=/usr/bin/sudo -n /usr/local/sbin/ps4-hush-console.sh |ExecStart=/usr/local/sbin/ps4-hush-console.sh |' \
      /etc/systemd/system/ps4-hush-console.service 2>/dev/null || true
  fi
  # Stamp next-boot cmdline hint for launcher/sync (also patched into bootargs.txt)
  for _ba in /ps4hdd/system/boot/bootargs.txt /data/linux/boot/bootargs.txt; do
    [[ -f "$_ba" ]] || continue
    if ! grep -qE '(^|[[:space:]])audit=0([[:space:]]|$)' "$_ba" 2>/dev/null; then
      # Insert before ps4_orbis_utc= if present, else append
      if grep -q 'ps4_orbis_utc=' "$_ba" 2>/dev/null; then
        sed -i 's/ps4_orbis_utc=/audit=0 ps4_orbis_utc=/' "$_ba" 2>/dev/null || true
      else
        # bootargs is often one line
        tr -d '\n' <"$_ba" | sed 's/[[:space:]]*$//' >"${_ba}.tmp" 2>/dev/null || continue
        printf ' audit=0\n' >>"${_ba}.tmp"
        mv -f "${_ba}.tmp" "$_ba"
      fi
      echo "-- bootargs.txt += audit=0 ($_ba)"
    fi
  done
}

fix_regulatory_link_only() {
  # Wi‑Fi: cfg80211 "malformed or signature missing" when db/p7s absent or mismatched.
  # Prefer Arch wireless-regdb; else drop-in from /ps4hdd|/data boot (FTP-uploaded).
  echo "-- regulatory.db install/link (never pacman)"
  mkdir -p /lib/firmware /usr/lib/firmware
  _src=
  for _c in \
    /usr/lib/firmware/regulatory.db \
    /ps4hdd/system/boot/regulatory.db \
    /data/linux/boot/regulatory.db; do
    [[ -f "$_c" ]] && _src=$_c && break
  done
  if [[ -n "$_src" ]]; then
    if [[ "$_src" != /usr/lib/firmware/regulatory.db ]]; then
      cp -f "$_src" /usr/lib/firmware/regulatory.db 2>/dev/null || true
      _p7=${_src}.p7s
      [[ -f "$_p7" ]] && cp -f "$_p7" /usr/lib/firmware/regulatory.db.p7s 2>/dev/null || true
    fi
    ln -sfn /usr/lib/firmware/regulatory.db /lib/firmware/regulatory.db
    [[ -f /usr/lib/firmware/regulatory.db.p7s ]] && \
      ln -sfn /usr/lib/firmware/regulatory.db.p7s /lib/firmware/regulatory.db.p7s
    echo "-- regulatory.db ok from $_src"
  else
    echo "-- regulatory.db MISSING (wifi channels may be restricted)"
  fi
}

schedule_e2fsck_if_needed() {
  # Boot-speed: do NOT full-FORCE on soft-reboot unclean (e2fsck_decide already
  # does journal/full from superblock). Only arm FORCE for real fs error spam.
  # NEVER-AGAIN: broad 'ext4.*error' + wiping DONE/SKIP made every next boot slow.
  if dmesg 2>/dev/null | grep -qE 'EXT4-fs error|EXT2-fs error'; then
    echo "-- EXT[24]-fs error in dmesg — schedule e2fsck FORCE next initramfs"
    echo "scheduled $(date -Is 2>/dev/null || date)" >/ps4hdd/system/boot/ps4-arch-e2fsck-force
    mkdir -p /data/linux/boot 2>/dev/null || true
    echo "scheduled $(date -Is 2>/dev/null || date)" >/data/linux/boot/ps4-arch-e2fsck-force 2>/dev/null || true
    # Leave DONE/SKIP — e2fsck FORCE path clears them when it actually runs
  elif dmesg 2>/dev/null | grep -qE 'Buffer I/O error on dev(ice)? loop0|I/O error 10 writing to inode'; then
    # Physical sda sector EIO. A full e2fsck of Arch.img cannot remap a dead
    # sector and would add minutes to the next boot. Record it; do not FORCE.
    echo "-- Arch.img sector EIO — record only, no boot e2fsck"
    _io=$(dmesg 2>/dev/null | grep -E 'I/O error, dev sda|I/O error 10 writing to inode' | tail -n 5 || true)
    if [[ -n "${_io:-}" ]]; then
      printf '%s\n' "$_io" >/ps4hdd/system/boot/ps4-arch-io-bad-sector
      mkdir -p /data/linux/boot 2>/dev/null || true
      cp -f /ps4hdd/system/boot/ps4-arch-io-bad-sector /data/linux/boot/ps4-arch-io-bad-sector 2>/dev/null || true
    fi
    unset _io
  else
    echo "-- no EXT[24]-fs error in dmesg — skip force e2fsck"
  fi
}

fix_benign_systemd_red_failed() {
  # NEVER-AGAIN 2026-12-19: anim boot gap shows raw PID1 [FAILED] for harmless units:
  #   systemd-remount-fs (stale LABEL=ps4linux fstab) + systemd-modules-load (crypto_user).
  echo "-- benign systemd red-fail heal (fstab remount + modules-load)"
  local dir
  dir="$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo /usr/local/sbin)"
  # shellcheck source=/dev/null
  for lib in /usr/local/lib/ps4-boot-paths.sh /ps4hdd/system/boot/ps4-boot-paths.sh \
             "$dir/../lib/ps4-boot-paths.sh"; do
    [[ -f "$lib" ]] && . "$lib" && break
  done
  if [[ -x "$dir/fix-fstab-remount-ps4.sh" ]]; then
    bash "$dir/fix-fstab-remount-ps4.sh" || true
  elif [[ -x /usr/local/sbin/ps4-fix-fstab-remount.sh ]]; then
    /usr/local/sbin/ps4-fix-fstab-remount.sh || true
  fi
  if [[ -x "$dir/fix-systemd-modules-load-ps4.sh" ]]; then
    bash "$dir/fix-systemd-modules-load-ps4.sh" || true
  elif [[ -x /usr/local/sbin/ps4-fix-systemd-modules-load.sh ]]; then
    /usr/local/sbin/ps4-fix-systemd-modules-load.sh || true
  fi
  systemctl reset-failed systemd-remount-fs.service systemd-modules-load.service 2>/dev/null || true
  if declare -F ps4_boot_log >/dev/null 2>&1; then
    ps4_boot_log systemd-skip "benign units healed (remount-fs fstab; modules-load cleaned/masked)"
  fi
}

fix_journal_soft() {
  # NEVER-AGAIN 2026-12-18: vacuum on every boot cost ~55s.
  # Cap size so systemd-journal-flush stays small (~28s with 433M → target <64M).
  echo "-- journald SystemMaxUse=64M (no vacuum on critical path)"
  mkdir -p /etc/systemd/journald.conf.d
  cat >/etc/systemd/journald.conf.d/99-ps4-size.conf <<'EOF'
[Journal]
SystemMaxUse=64M
RuntimeMaxUse=32M
SystemKeepFree=128M
MaxRetentionSec=7day
EOF
  chmod 644 /etc/systemd/journald.conf.d/99-ps4-size.conf 2>/dev/null || true
  # One-shot vacuum only when grossly oversized (stamp so we don't re-pay every boot)
  local stamp=/var/lib/ps4-linux-pro/journal-vacuum.stamp
  mkdir -p /var/lib/ps4-linux-pro 2>/dev/null || true
  local bytes=0
  bytes=$(du -sb /var/log/journal 2>/dev/null | awk '{print $1}')
  bytes=${bytes:-0}
  if [[ "$bytes" -gt $((200 * 1024 * 1024)) ]]; then
    if [[ ! -f "$stamp" ]] || [[ "$(find "$stamp" -mtime +7 2>/dev/null)" ]]; then
      echo "-- journal vacuum-size 64M (was ${bytes} bytes; stamped weekly)"
      journalctl --vacuum-size=64M >/dev/null 2>&1 || true
      date -Is >"$stamp" 2>/dev/null || date >"$stamp"
    else
      echo "-- journal oversized but vacuum stamp fresh — skip (next week)"
    fi
  else
    echo "-- journal size ok (${bytes} bytes)"
  fi
}

# --- run (never touches live routing/NM profiles) ---
fix_dev_null_mode
fix_perms_quiet_conf
fix_hidepid
fix_steam_group
fix_samba_conf_only
fix_pulse_polkit_dunst
fix_dhcpcd_unit_file_only
fix_dual_net_files_only
fix_systemd_unit_modes
fix_hdmi_unit_no_cycle
fix_logger_sot_from_data
fix_systemd_logger_only_conf
fix_benign_systemd_red_failed
fix_regulatory_link_only
schedule_e2fsck_if_needed
fix_journal_soft

# Fast UI file heal (tray/Start/desktop helpers) — hard ≤10s, file-size cache.
# Safe here: restores files only; skips live applets until jwm exists.
if [[ -x /usr/local/sbin/ps4-ui-boot-heal.sh ]]; then
  echo "-- ui-boot-heal (≤10s)"
  timeout 10 /usr/local/sbin/ps4-ui-boot-heal.sh boot || true
elif [[ -x /ps4hdd/system/boot/ps4-ui-boot-heal.sh ]]; then
  echo "-- ui-boot-heal from HDD (≤10s)"
  timeout 10 bash /ps4hdd/system/boot/ps4-ui-boot-heal.sh boot || true
fi

# Boot-speed: avoid daemon-reload unless units actually changed (file edits above are rare).
# systemctl daemon-reload 2>/dev/null || true
# Do NOT try-restart samba/nmb here — can race with clients; next boot picks up conf

echo "=== remaining failed units ==="
systemctl --failed --no-pager 2>/dev/null || true
echo "=== heal-boot-warnings done (net-failsafe) ==="
exit 0
