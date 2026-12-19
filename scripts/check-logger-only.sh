#!/usr/bin/env bash
# LOGGER-ONLY contract: Boot SoT + HDMI logs only via ps4-boot-log.sh / ps4_boot_log.
# Ban direct >>ps4-boot.log, raw >>> HDMI, loud printk, sudo hush, etc.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
fail=0
bad() { echo "FAIL: $*"; fail=1; }
ok() { echo "OK: $*"; }

SYNC="$REPO/tools/ps4-linux-sync.swift"
E2="$REPO/scripts/linux-postinstall/ps4-e2fsck-arch.sh"
BLOG="$REPO/scripts/linux-postinstall/ps4-boot-log.sh"
PATHS="$REPO/scripts/linux-postinstall/ps4-boot-paths.sh"
BD="$REPO/ps4-linux-launcher-app/linux-loader/src/BootDisplayMode.cpp"
POST="$REPO/scripts/linux-postinstall"
SNIP="$REPO/downloads/ps4-linux-baikal/overlays/init-auto-install.snippet"
HUSH="$POST/ps4-hush-console.sh"
PRE="$POST/ps4-desktop-pre.sh"
HEAL="$POST/heal-boot-warnings-ps4.sh"
RULE="$REPO/.cursor/rules/ps4-logger-only.mdc"

# --- policy present ---
[[ -f "$RULE" ]] || bad "missing .cursor/rules/ps4-logger-only.mdc"
ok "cursor LOGGER-ONLY rule present"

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

grep -q 'ps4-printk-quiet.service' "$SNIP" || bad "init snippet missing ps4-printk-quiet.service"
grep -q 'ps4-logger-only-quiet' "$SNIP" || bad "init snippet missing printk quiet generator"
grep -q 'zzz-ps4-logger-only.conf' "$SNIP" || bad "init snippet missing zzz printk sysctl"
grep -q 'ps4-switch-root-mono' "$SNIP" || bad "init snippet missing switch-root mono stamp"
grep -q 'ps4_blog_cliff_catchup' "$BLOG" || bad "boot-log missing cliff catch-up"
grep -q 'ExecStart=/usr/local/sbin/ps4-hush-console.sh logs' "$SNIP" || bad "hush unit must not use sudo"
grep -q 'sudo -n /usr/local/sbin/ps4-hush-console' "$SNIP" && bad "hush unit still uses sudo (PAM audit spam)"
grep -q '_skip_vtcon' "$HUSH" || bad "hush must skip vtcon rebind after continue"
DISP="$POST/ps4-boot-display.sh"
grep -q 'ps4-arch-blog-hello' "$DISP" || grep -q 'ps4-arch-blog-hello' "$PRE" \
  || bad "boot-display/desktop-pre reclaim must skip rebind after continue"
grep -q 'zzz-ps4-logger-only.conf' "$HEAL" || bad "heal must install zzz printk quiet"
grep -q 'ps4-logger-only-quiet' "$HEAL" || bad "heal must install quiet generator"
! grep -qE 'kernel\.printk\s*=\s*6' "$POST/fix-jwm-console-ps4.sh" \
  || bad "fix-jwm-console must not set printk=6"
ok "switch_root cliff + no black-flash rebind covered"

# --- BAN: direct >> ps4-boot.log outside emitter stack ---
# Allowed writers: ps4-boot-log.sh (HDMI+SoT), ps4-boot-paths.sh (ps4_boot_log/ps4_append)
ban_append=0
while IFS= read -r hit; do
  [[ -z "$hit" ]] && continue
  f=${hit%%:*}
  base=$(basename "$f")
  case "$base" in
  ps4-boot-log.sh|ps4-boot-paths.sh) continue ;;
  esac
  echo "FAIL: direct SoT append (use ps4_boot_log / ps4-boot-log.sh): $hit"
  ban_append=1
  fail=1
done < <(grep -rnE '>>[^;]*ps4-boot\.log|>>"\$\{?(HDD|HDD_BOOT|DATA_BOOT)[^"]*\}?/ps4-boot\.log"' \
  "$POST" --include='*.sh' 2>/dev/null | grep -vE ':[0-9]+:[[:space:]]*#' || true)
if ((ban_append == 0)); then
  ok "no direct >>ps4-boot.log outside emitter stack"
fi

# --- BAN: loud printk in postinstall (logs mode must stay quiet) ---
# Allow console_loglevel 0/1 only. Ban first field >= 2 (not the "4" in "1 4 1 7").
if grep -rnE 'kernel\.printk\s*=\s*[2-9]|dmesg -n [2-8]|printk[[:space:]]+"[2-9] |printk[[:space:]]+'\''[2-9] |printf[[:space:]]+'\''[2-9] |printf[[:space:]]+"[2-9] |echo[[:space:]]+[2-9][[:space:]]*>/proc/sys/kernel/printk' \
  "$POST" --include='*.sh' --include='*.conf' 2>/dev/null \
  | grep -vE ':[0-9]+:[[:space:]]*#|NEVER printk|was [0-9]' \
  | grep -q .; then
  bad "loud printk / dmesg -n raise found in linux-postinstall"
  grep -rnE 'kernel\.printk\s*=\s*[2-9]|dmesg -n [2-8]|printk[[:space:]]+"[2-9] ' "$POST" --include='*.sh' --include='*.conf' 2>/dev/null \
    | grep -vE ':[0-9]+:[[:space:]]*#|NEVER|was ' | head -15 || true
else
  ok "no loud printk raises in postinstall"
fi

# --- BAN: raw >>> HDMI paint outside sync noisy template ---
if grep -rnE 'echo -ne.*>>>|printf.*>>>.*(/dev/console|/dev/tty)' \
  "$POST" "$SYNC" --include='*.sh' --include='*.swift' 2>/dev/null \
  | grep -vE 'noisy|LOGGER-ONLY|NEVER|check-logger' \
  | grep -q .; then
  bad "raw >>> HDMI paint outside allowed templates"
  grep -rnE 'echo -ne.*>>>' "$POST" "$SYNC" --include='*.sh' --include='*.swift' 2>/dev/null | head -10 || true
else
  ok "no raw >>> HDMI painters in postinstall/sync"
fi

# Emitter must exist + paths API
grep -q 'ps4_boot_log()' "$PATHS" || bad "ps4-boot-paths.sh missing ps4_boot_log()"
ok "ps4_boot_log() is the SoT API"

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
