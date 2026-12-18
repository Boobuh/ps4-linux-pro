#!/usr/bin/env bash
# Mac → Arch: deploy Apple SF language glyphs + pager TrayStyle/PagerStyle.
# Waits for SSH (never reboots). Lightshot before/after when X is up.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=/dev/null
source "$REPO/scripts/lib/repo-path.sh" 2>/dev/null || \
  export PATH="$REPO/tools/bin:$HOME/.local/bin:$PATH"
KEY=${PS4_SSH_KEY:-$HOME/.ssh/ps4_linux_ed25519}
HOSTS=(${PS4_HOSTS:-10.0.1.7 10.0.1.11})
U=psxita

pick_host() {
  local h
  for h in "${HOSTS[@]}"; do
    if ssh -i "$KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=4 -o BatchMode=yes \
      -o IdentitiesOnly=yes "$U@$h" 'echo ok' >/dev/null 2>&1; then
      echo "$h"
      return 0
    fi
  done
  return 1
}

echo "=== macos-deploy-tray-apple-sf waiting for Arch SSH ==="
HOST=
for i in $(seq 1 120); do
  if HOST=$(pick_host); then
    echo "SSH_UP host=$HOST poll=$i"
    break
  fi
  echo "poll=$i waiting…"
  sleep 10
done
[[ -n "$HOST" ]] || { echo "FAIL: no SSH" >&2; exit 1; }
R="$U@$HOST"

# BEFORE shot (best-effort)
swift "$REPO/tools/ps4-linux-remote.swift" screenshot --host "$HOST" \
  "$REPO/tmp/ps4-hdmi-before-apple-sf.png" 2>/dev/null || true

# Ensure SF glyphs rendered
python3 "$REPO/scripts/linux-postinstall/ps4-kb-tray-render-glyphs.py" \
  --out-dir "$REPO/assets/tray"
python3 "$REPO/scripts/linux-postinstall/ps4-kb-tray-render-glyphs.py" \
  --out-dir "$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/tray-icons"

# Push assets + enable script + SFNS + golden jwmrc
scp -i "$KEY" -o StrictHostKeyChecking=no \
  "$REPO/assets/tray/ps4-kb-tray-en.png" \
  "$REPO/assets/tray/ps4-kb-tray-ua.png" \
  "$REPO/scripts/linux-postinstall/enable-tray-apple-sf-ps4.sh" \
  "$REPO/scripts/linux-postinstall/ps4-tray-clock-font.sh" \
  "$REPO/scripts/linux-postinstall/assets/psxitarch-safe-default/jwmrc-default.xml" \
  "$REPO/assets/fonts/tray-clock/SFNS.ttf" \
  "$R:/tmp/"

ssh -i "$KEY" -o StrictHostKeyChecking=no "$R" 'sudo bash -s' <<'REMOTE'
set -euo pipefail
install -m755 /tmp/enable-tray-apple-sf-ps4.sh /usr/local/sbin/enable-tray-apple-sf-ps4.sh
install -m755 /tmp/ps4-tray-clock-font.sh /usr/local/sbin/ps4-tray-clock-font.sh
install -d /usr/local/share/ps4 /usr/local/share/ps4-linux-pro/tray-icons \
  /ps4hdd/system/boot /data/linux/boot 2>/dev/null || true
for f in ps4-kb-tray-en.png ps4-kb-tray-ua.png; do
  install -m644 /tmp/$f /usr/local/share/ps4/$f
  install -m644 /tmp/$f /usr/local/share/ps4-linux-pro/tray-icons/$f
  cp -f /tmp/$f /ps4hdd/system/boot/$f 2>/dev/null || true
  cp -f /tmp/$f /data/linux/boot/$f 2>/dev/null || true
  install -d /home/psxita/.icons/jwm
  install -m644 -o psxita -g psxita /tmp/$f /home/psxita/.icons/jwm/$f
done
# SF font for JWM pager
if [[ -f /tmp/SFNS.ttf ]]; then
  /usr/local/sbin/ps4-tray-clock-font.sh install-apple /tmp/SFNS.ttf || true
fi
# Refresh golden failsafe jwmrc copy if present
if [[ -f /tmp/jwmrc-default.xml ]]; then
  install -d /usr/local/share/ps4-linux-pro
  install -m644 /tmp/jwmrc-default.xml /usr/local/share/ps4-linux-pro/jwmrc-default.xml
  cp -f /tmp/jwmrc-default.xml /ps4hdd/system/boot/jwmrc-default.xml 2>/dev/null || true
fi
# Apply live
bash /usr/local/sbin/enable-tray-apple-sf-ps4.sh
# Also stamp HDD copies of enable for next boot
cp -f /usr/local/sbin/enable-tray-apple-sf-ps4.sh /ps4hdd/system/boot/ 2>/dev/null || true
grep -nE 'TrayStyle|PagerStyle|<Font>SF' /home/psxita/.jwmrc | head -20
fc-list 2>/dev/null | grep -iE 'SF Pro|SFNS|\.SF NS' | head -5 || true
pgrep -a jwm | head -2
timeout 2 xset q >/dev/null && echo xset_ok || echo xset_fail
REMOTE

sleep 2
swift "$REPO/tools/ps4-linux-remote.swift" screenshot --host "$HOST" \
  "$REPO/tmp/ps4-hdmi-after-apple-sf.png"
cp -f "$REPO/tmp/ps4-hdmi-after-apple-sf.png" "$REPO/tmp/ps4-hdmi-screenshot.png"
# crops
python3 - <<PY
from PIL import Image
from pathlib import Path
repo = Path("$REPO")
for tag in ("before", "after"):
    src = repo / f"tmp/ps4-hdmi-{tag}-apple-sf.png"
    if not src.is_file():
        continue
    im = Image.open(src)
    w, h = im.size
    # pager near Start (left); lang near right
    im.crop((0, h - 56, min(320, w), h)).save(repo / f"tmp/ps4-hdmi-{tag}-pager.png")
    im.crop((max(0, w - 320), h - 56, w, h)).save(repo / f"tmp/ps4-hdmi-{tag}-lang.png")
    print("cropped", tag, im.size)
PY
echo "OK deploy done — review tmp/ps4-hdmi-*-apple-sf.png and pager/lang crops"
