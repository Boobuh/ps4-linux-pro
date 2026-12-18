#!/usr/bin/env bash
# LOGGER-ONLY contract: Boot logs HDMI must go through ps4-boot-log.sh — no raw >>> / printk 8.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
fail=0
bad() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

SYNC="$REPO/tools/ps4-linux-sync.swift"
E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
BLOG="$REPO/scripts/linux-postinstall/ps4-boot-log.sh"
BD="$REPO/ps4-linux-launcher-app/linux-loader/src/BootDisplayMode.cpp"

# unlockWithProgress / quiet einfo must not paint raw >>> (ignore `noisy` replace-from template)
if grep -n '_ps4_blog()\|let quiet' -A6 "$SYNC" | grep -E 'echo -ne.*1;3[136]m' | grep -v 'noisy' | grep -q .; then
  bad "sync.swift unlock/quiet still has raw echo -ne >>> HDMI fallbacks"
  grep -n '_ps4_blog()\|let quiet' -A6 "$SYNC" | grep -E 'echo -ne' | head -8
else
  ok "sync unlock/quiet have no raw >>> fallbacks"
fi

grep -q 'LOGGER-ONLY' "$SYNC" || bad "sync.swift missing LOGGER-ONLY einfo policy"
ok "sync has LOGGER-ONLY policy"

# e2fsck grow_hdmi: no printf to tty with ANSI
if grep -nE 'printf.*1;3[136]m.*>"\$_e2_out"|printf.*1;3[136]m.*>/dev/' "$E2" | grep -q .; then
  bad "e2fsck still raw-prints HDMI"
else
  ok "e2fsck grow_hdmi is logger-only"
fi

grep -q 'ps4-logger-only' "$BLOG" || bad "boot-log must stamp /run/ps4-logger-only"
ok "boot-log stamps logger-only"

grep -q 'systemd.show_status=false' "$BD" || bad "BootDisplayMode missing show_status=false"
grep -q 'systemd.log_target=journal' "$BD" || bad "BootDisplayMode missing log_target=journal"
grep -q 'audit=0' "$BD" || bad "BootDisplayMode logs bootargs missing audit=0"
ok "launcher logs bootargs are logger-friendly"

# NEVER-AGAIN: raw audit: type=1130/1131/1138 on HDMI after switch_root
grep -q 'audit=0' "$SYNC" || bad "sync.swift logs bootargs missing audit=0"
grep -q 'audit:\*)' "$BLOG" || bad "boot-log replay must drop audit:* lines"
grep -q 'auditctl -e 0' "$BLOG" || bad "boot-log quiet_raw must mute auditctl"
ok "audit type=113x muted (cmdline + replay drop + auditctl)"

SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
HUSH="$REPO/scripts/linux-postinstall/ps4-hush-console.sh"
PRE="$REPO/scripts/linux-postinstall/ps4-desktop-pre.sh"
grep -q 'ps4-printk-quiet.service' "$SNIP" || bad "init snippet missing ps4-printk-quiet.service"
grep -q 'ps4-switch-root-mono' "$SNIP" || bad "init snippet missing switch-root mono stamp"
grep -q 'ps4_blog_cliff_catchup' "$BLOG" || bad "boot-log missing cliff catch-up"
grep -q 'ExecStart=/usr/local/sbin/ps4-hush-console.sh logs' "$SNIP" || bad "hush unit must not use sudo"
grep -q 'sudo -n /usr/local/sbin/ps4-hush-console' "$SNIP" && bad "hush unit still uses sudo (PAM audit spam)"
grep -q '_skip_vtcon' "$HUSH" || bad "hush must skip vtcon rebind after continue"
grep -q 'ps4-arch-blog-hello' "$PRE" || bad "desktop-pre reclaim must skip rebind after continue"
ok "switch_root cliff + no black-flash rebind covered"

CPIO="$REPO/downloads/ps4-linux-baikal/initramfs.cpio.gz"
if [[ -f "$CPIO" ]]; then
  if python3 -c "import gzip,sys; d=gzip.open(sys.argv[1],'rb').read(); sys.exit(0 if b'_ps4_einfo_logs' in d else 1)" "$CPIO"; then
    ok "packed initramfs has _ps4_einfo_logs"
  else
    bad "packed initramfs missing _ps4_einfo_logs (run prepare)"
  fi
  if python3 -c "import gzip,sys; d=gzip.open(sys.argv[1],'rb').read(); sys.exit(0 if b'ps4-logger-only' in d else 1)" "$CPIO"; then
    ok "packed initramfs has ps4-logger-only"
  else
    bad "packed initramfs missing ps4-logger-only stamp"
  fi
fi

if ((fail)); then
  echo "check-logger-only: FAILED"
  exit 1
fi
echo "check-logger-only: OK"
exit 0
