#!/usr/bin/env bash
# Close Battle.net once WoW Forever has signed in (frees ~0.8–1.4 GiB of CEF for the game).
# Started by wow-forever-bnet-autoclose.path (inotify on Wow's Logs/gx.log, written at every Wow
# start) → runs only between Wow start and sign-in, then exits. No resident watcher, no timer that
# can expire before you press Play (2026-12-22: the old 1 h launcher watcher had expired after 7 h).
# Signal: Wow holds an ESTAB TCP to a realm/world server on :3724, which only exists after the BN
# SSO handshake (closing BN earlier breaks the login). Opt out: touch ~/.config/ps4-wow-keep-bnet
set -uo pipefail
H="${HOME:-/home/psxita}"
LOG=/tmp/wow-launch.log
[[ -e "$H/.config/ps4-wow-keep-bnet" ]] && exit 0
pgrep -f '^[A-Za-z]:.*Battle\.net\.exe' >/dev/null 2>&1 || exit 0   # BN not open (or already closed)
command -v ss >/dev/null 2>&1 || exit 0
end=$((SECONDS + 900))   # sign-in under heavy swap took ~10 min on 2026-12-22
while ((SECONDS < end)); do
  pgrep -f '_forever_.Wow\.exe' >/dev/null 2>&1 || exit 0   # Wow quit before sign-in: keep BN for retry
  if ss -tnpH state established 2>/dev/null | grep -i 'wow' | grep -q ':3724 '; then
    sleep 5
    pkill -f '^[A-Za-z]:.*Battle\.net\.exe' 2>/dev/null || true
    echo "$(date '+%F %T') bnet-autoclose: Wow signed in (:3724) → closed Battle.net" >>"$LOG"
    exit 0
  fi
  sleep 5
done
exit 0
