#!/usr/bin/env bash
# Install: tray "Free memory" button + ps4-free-memory + Windows-key Start-menu toggle.
#
#   * /usr/local/bin/ps4-free-memory      (tray button id: freemem, left of Lightshot)
#   * /usr/local/bin/ps4-win-key          (+ ps4-win-key.service, runs as the desktop user)
#   * tray SoT patched everywhere it is read: live /usr/local, /ps4hdd/system/boot (boot-prep
#     copies from there every boot), so the button survives reboots.
#
# Frozen Arch mirror: only `pacman -S --needed xorg-xinput` (no -Syu).
# Usage: sudo bash enable-free-memory-ps4.sh [user]
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
SRC="$(cd "$(dirname "$0")" && pwd)"
U="${1:-psxita}"
H=$(getent passwd "$U" | cut -d: -f6); [[ -d "$H" ]] || H=/home/$U

echo "=== enable-free-memory-ps4 $(date -Is) ==="

# --- 1) dependency -----------------------------------------------------------------
command -v xinput >/dev/null 2>&1 || pacman -S --needed --noconfirm xorg-xinput

# --- 2) scripts + config -----------------------------------------------------------
install -m 755 "$SRC/ps4-free-memory.sh" /usr/local/bin/ps4-free-memory
install -m 755 "$SRC/ps4-win-key.sh"     /usr/local/bin/ps4-win-key
if [[ ! -f /etc/ps4-free-memory.conf ]]; then
  cat >/etc/ps4-free-memory.conf <<'EOF'
# Extra process names (exact `comm`, max 15 chars) that ps4-free-memory may stop.
# One per line. Wine / Battle.net / WoW / Xorg / jwm / sshd are protected in the script
# and are ignored even if listed here. Check names with:  ps -u psxita -o comm= | sort -u
EOF
fi

# --- 3) Windows-key service --------------------------------------------------------
cat >/etc/systemd/system/ps4-win-key.service <<EOF
[Unit]
Description=PS4 Windows key: minimize all + Start menu toggle
After=ps4-desktop-prep.service
StartLimitIntervalSec=0

[Service]
User=$U
Environment=DISPLAY=:0
Environment=HOME=$H
ExecStart=/usr/local/bin/ps4-win-key daemon
Restart=always
RestartSec=5
Nice=5

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ps4-win-key.service >/dev/null 2>&1 || true
systemctl restart ps4-win-key.service

# --- 4) tray icon (white glyph, 48x48 canvas, content fitted to FILL=0.82) ----------
H="$H" python3 - <<'PY'
from pathlib import Path
from PIL import Image, ImageDraw
S = 8                                   # supersample
W = 48 * S
im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
d = ImageDraw.Draw(im)
white = (255, 255, 255, 255)
# RAM module: body, 4 chips, pin row, notch
x0, y0, x1, y1 = 4 * S, 14 * S, 44 * S, 32 * S
d.rounded_rectangle((x0, y0, x1, y1), radius=2 * S, outline=white, width=int(1.8 * S))
for i in range(4):
    cx = x0 + 4 * S + i * 9 * S
    d.rectangle((cx, y0 + 4 * S, cx + 6 * S, y1 - 4 * S), fill=white)
for i in range(10):
    px = x0 + 2 * S + i * 3.6 * S
    d.rectangle((px, y1 + 1 * S, px + 2 * S, y1 + 4 * S), fill=white)
d.rectangle((x0 + 17 * S, y1 - 1 * S, x0 + 19 * S, y1 + 5 * S), fill=(0, 0, 0, 0))
# "free" up-arrow above the module
cx = 24 * S
d.polygon([(cx, 4 * S), (cx - 5 * S, 10 * S), (cx + 5 * S, 10 * S)], fill=white)
bb = im.getbbox()
im = im.crop(bb)
target = int(48 * 0.82)
sc = target / max(im.size)
im = im.resize((max(1, round(im.width * sc)), max(1, round(im.height * sc))), Image.LANCZOS)
out = Image.new("RGBA", (48, 48), (0, 0, 0, 0))
out.paste(im, ((48 - im.width) // 2, (48 - im.height) // 2), im)
for d_ in ("/usr/local/share/icons", f"{__import__('os').environ.get('H','/home/psxita')}/.icons/jwm",
           "/ps4hdd/system/boot/assets/tray", "/ps4hdd/data/linux/boot/tray-icons", "/ps4hdd/system/boot"):
    p = Path(d_)
    if p.is_dir():
        out.save(p / "ps4-freemem.png")
        print("icon ->", p / "ps4-freemem.png")
PY
chown "$U:$U" "$H/.icons/jwm/ps4-freemem.png" 2>/dev/null || true

# --- 5) tray SoT: patch every copy that is read (idempotent) -----------------------
python3 - "$SRC" <<'PY'
import sys
from pathlib import Path

def patch(path, old, new, marker="freemem"):
    p = Path(path)
    if not p.is_file():
        return
    t = p.read_text(encoding="utf-8", errors="replace")
    if marker in t:
        print("already", p); return
    if old not in t:
        print("SKIP (pattern missing)", p); return
    p.write_text(t.replace(old, new, 1), encoding="utf-8"); print("patched", p)

for d in ("/usr/local/sbin", "/ps4hdd/system/boot", "/ps4hdd/data/linux/boot"):
    patch(f"{d}/ps4-tray-jwmrc-sot.py",
          '    ("language", "ps4-lang-tray.png", "language"),\n',
          '    ("language", "ps4-lang-tray.png", "language"),\n    ("freemem", "ps4-freemem.png", "freemem"),\n')
    patch(f"{d}/ps4-tray-normalize-shortcut-icons.py",
          '    "ps4-lightshot.png",\n', '    "ps4-lightshot.png",\n    "ps4-freemem.png",\n')
    patch(f"{d}/ps4-tray-sot.py", '    "lightshot": "Lightshot",\n',
          '    "freemem": "Free memory",\n    "lightshot": "Lightshot",\n')
    patch(f"{d}/ps4-tray-sot.py", 'MENU_ORDER = ["language", "lightshot",',
          'MENU_ORDER = ["language", "freemem", "lightshot",', marker='"language", "freemem"')
for f in ("/usr/local/share/ps4/ps4-tray.conf", "/ps4hdd/system/boot/ps4-tray.conf",
          "/ps4hdd/data/linux/boot/ps4-tray.conf"):
    patch(f, "lightshot|shortcut|/usr/local/bin/ps4-tray-shortcut.sh lightshot|1\n",
          "lightshot|shortcut|/usr/local/bin/ps4-tray-shortcut.sh lightshot|1\n"
          "freemem|shortcut|/usr/local/bin/ps4-tray-shortcut.sh freemem|1\n")
for f in ("/usr/local/bin/ps4-tray-shortcut.sh", "/ps4hdd/system/boot/ps4-tray-shortcut.sh",
          "/ps4hdd/data/linux/boot/ps4-tray-shortcut.sh"):
    patch(f, "lightshot)\n  if [[ -x /usr/local/bin/ps4-tray-lightshot.sh ]]",
          "freemem|memory)\n  exec /usr/local/bin/ps4-free-memory\n  ;;\nlightshot)\n"
          "  if [[ -x /usr/local/bin/ps4-tray-lightshot.sh ]]")
PY

# --- 6) rewrite the live .jwmrc from the SoT, validate, reload ---------------------
if [[ -f "$H/.jwmrc" ]]; then
  cp -n "$H/.jwmrc" "$H/.jwmrc.bak-freemem"
  python3 /usr/local/sbin/ps4-tray-jwmrc-sot.py "$H/.jwmrc"
  if runuser -u "$U" -- env HOME="$H" jwm -f "$H/.jwmrc" -p >/dev/null 2>&1; then
    echo "jwmrc parses OK"
    runuser -u "$U" -- env HOME="$H" DISPLAY=:0 jwm -restart || true   # tray buttons need a restart (-reload = menus only)
  else
    echo "jwmrc FAILED validation — restoring backup" >&2
    cp "$H/.jwmrc.bak-freemem" "$H/.jwmrc"
    exit 1
  fi
fi
chown "$U:$U" "$H/.jwmrc" 2>/dev/null || true

systemctl is-active ps4-win-key.service
echo "OK — tray 'Free memory' + ps4-free-memory + Windows key (ps4-win-key.service)"
