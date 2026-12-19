#!/bin/bash
# Install DualShock 4 + DualSense dark icons and teach blueman to pick them by Alias/Modalias.
# Root. Does not change pairing — see ps4-dualshock-fix.sh / Pair DualShock menu.
set -euo pipefail
[[ "$(id -u)" -eq 0 ]] || { echo "Run as root" >&2; exit 1; }

U="${1:-${SUDO_USER:-psxita}}"
HOME_DIR="$(getent passwd "$U" | cut -d: -f6)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ICON_DIR="${PS4_BT_ICON_DIR:-${PS4_BT_GOLDEN_ICONS:-$SCRIPT_DIR/icons}}"
[[ -d "$ICON_DIR" ]] || ICON_DIR="$SCRIPT_DIR/../icons"
[[ -d "$ICON_DIR" ]] || ICON_DIR=/usr/local/share/ps4-linux/icons

echo "=== ps4-playstation-bt-icons $(date) ==="

install -d /usr/local/share/ps4-linux/icons \
  /usr/local/share/icons/hicolor/48x48/devices \
  /usr/local/share/icons/hicolor/64x64/devices \
  "$HOME_DIR/.local/share/icons/hicolor/48x48/devices" \
  "$HOME_DIR/.local/share/icons/hicolor/64x64/devices" \
  /usr/local/sbin

# Ship masters
for name in dualshock4-dark dualsense-dark dualshock4 dualsense; do
  [[ -f "$ICON_DIR/${name}.png" ]] || continue
  cp -f "$ICON_DIR/${name}.png" /usr/local/share/ps4-linux/icons/
done
# Canonical names
[[ -f "$ICON_DIR/dualshock4-dark.png" ]] && cp -f "$ICON_DIR/dualshock4-dark.png" /usr/local/share/ps4-linux/icons/dualshock4.png
[[ -f "$ICON_DIR/dualsense-dark.png" ]] && cp -f "$ICON_DIR/dualsense-dark.png" /usr/local/share/ps4-linux/icons/dualsense.png

# Do NOT overwrite generic input-gaming with one pad — blueman patch selects dualshock4/dualsense.
# Still install named icons into theme + hicolor.
for theme in Papirus Papirus-Dark; do
  for sz in 16 22 24 32 48 64; do
    d=/usr/share/icons/"$theme"/${sz}x${sz}/devices
    [[ -d "$d" ]] || continue
    for key in dualshock4 dualsense; do
      src="$ICON_DIR/${key}-dark-${sz}.png"
      [[ -f "$src" ]] || src="$ICON_DIR/${key}-${sz}.png"
      [[ -f "$src" ]] || continue
      cp -f "$src" "$d/${key}.png"
      rm -f "$d/${key}.svg" 2>/dev/null || true
    done
  done
  gtk-update-icon-cache -f /usr/share/icons/"$theme" 2>/dev/null || true
done

for sz in 48 64; do
  for key in dualshock4 dualsense; do
    src="$ICON_DIR/${key}-dark-${sz}.png"
    [[ -f "$src" ]] || continue
    cp -f "$src" /usr/local/share/icons/hicolor/${sz}x${sz}/devices/${key}.png
    cp -f "$src" "$HOME_DIR/.local/share/icons/hicolor/${sz}x${sz}/devices/${key}.png"
  done
done
chown -R "$U:$U" "$HOME_DIR/.local/share/icons" 2>/dev/null || true

# Alias helper by Sony USB product id in Modalias (and Name when disconnected)
cat >/usr/local/sbin/ps4-bt-alias-playstation.sh <<'ALIAS'
#!/bin/bash
# Set Alias DualShock 4 / DualSense from BlueZ Modalias/Name (Sony 054c).
# When disconnected, Modalias is often empty — keep Alias from Name / info file.
set -euo pipefail
alias_mac() {
  local mac="$1" name="$2" path info adp
  path="/org/bluez/hci0/dev_${mac//:/_}"
  busctl call org.bluez "$path" org.freedesktop.DBus.Properties Set \
    ssv org.bluez.Device1 Alias s "$name" 2>/dev/null || true
  adp="$(ls /var/lib/bluetooth 2>/dev/null | head -1 || true)"
  info="/var/lib/bluetooth/$adp/$mac/info"
  if [[ -f "$info" ]]; then
    if grep -q '^Alias=' "$info"; then
      sed -i "s/^Alias=.*/Alias=$name/" "$info"
    else
      sed -i "/^\[General\]/a Alias=$name" "$info"
    fi
    # Persist product id so reconnect/disconnect still maps correctly
    if grep -q '^Ps4LinuxProduct=' "$info"; then
      sed -i "s/^Ps4LinuxProduct=.*/Ps4LinuxProduct=$name/" "$info"
    else
      sed -i "/^\[General\]/a Ps4LinuxProduct=$name" "$info"
    fi
  fi
}
decide_name() {
  local mac="$1" info moda prod btname btalias stored
  info="$(bluetoothctl info "$mac" 2>/dev/null || true)"
  moda="$(echo "$info" | awk -F': ' '/Modalias:/{print $2; exit}')"
  btname="$(echo "$info" | awk -F': ' '/^[[:space:]]*Name:/{print $2; exit}')"
  btalias="$(echo "$info" | awk -F': ' '/^[[:space:]]*Alias:/{print $2; exit}')"
  adp="$(ls /var/lib/bluetooth 2>/dev/null | head -1 || true)"
  stored=""
  if [[ -f "/var/lib/bluetooth/$adp/$mac/info" ]]; then
    stored="$(awk -F= '/^Ps4LinuxProduct=/{print $2; exit}' "/var/lib/bluetooth/$adp/$mac/info" 2>/dev/null || true)"
    [[ -n "$stored" ]] || stored="$(awk -F= '/^Alias=/{print $2; exit}' "/var/lib/bluetooth/$adp/$mac/info" 2>/dev/null || true)"
  fi
  prod=""
  if [[ -n "$moda" ]]; then
    prod="$(echo "$moda" | sed -n 's/.*[pP]\([0-9A-Fa-f]\{4\}\).*/\1/p' | tr 'A-F' 'a-f')"
  fi
  case "$prod" in
    0ce6|0df2) echo "DualSense"; return ;;
    05c4|09cc|0ba0) echo "DualShock 4"; return ;;
  esac
  # Disconnected: Modalias gone — trust Name / stored product / Alias
  case "${btname} ${btalias} ${stored}" in
    *[Dd]ual[Ss]ense*) echo "DualSense"; return ;;
    *[Dd]ual[Ss]hock*) echo "DualShock 4"; return ;;
  esac
  case "$stored" in
    DualSense) echo "DualSense"; return ;;
    "DualShock 4") echo "DualShock 4"; return ;;
  esac
  echo ""
}
bluetoothctl devices 2>/dev/null | awk '{print $2}' | while read -r mac; do
  [[ -n "$mac" ]] || continue
  name="$(decide_name "$mac")"
  [[ -n "$name" ]] || continue
  alias_mac "$mac" "$name"
done
ALIAS
chmod 755 /usr/local/sbin/ps4-bt-alias-playstation.sh

# Patch blueman ManagerDeviceList to resolve PlayStation icons
MDL=/usr/lib/python3.9/site-packages/blueman/gui/manager/ManagerDeviceList.py
PATCH_PY=/usr/local/share/ps4-linux/patch-blueman-playstation-icons.py
install -d /usr/local/share/ps4-linux
cat >"$PATCH_PY" <<'PY'
from pathlib import Path
import re
p = Path("/usr/lib/python3.9/site-packages/blueman/gui/manager/ManagerDeviceList.py")
text = p.read_text()
helper = '''
def ps4_linux_gamepad_icon(icon_name, alias="", modalias="", name=""):
    """Map Sony pads to dualshock4 / dualsense theme icons (ps4-linux-pro).
    DualSense must win over DualShock. When disconnected Modalias is often empty;
    Alias/Name (DualSense Wireless Controller) still identify the pad.
    """
    blob = " ".join(
        str(x or "") for x in (alias, name, modalias, icon_name)
    ).lower()
    # DualSense first (0CE6 / 0DF2 / name contains dualsense)
    if (
        "dualsense" in blob
        or "0ce6" in blob
        or "0df2" in blob
        or "p0ce6" in blob
        or "p0df2" in blob
    ):
        return "dualsense"
    if (
        "dualshock" in blob
        or "09cc" in blob
        or "05c4" in blob
        or "0ba0" in blob
        or "p09cc" in blob
        or "p05c4" in blob
        or "p0ba0" in blob
    ):
        return "dualshock4"
    return icon_name

'''
# Always refresh helper so fixes re-apply on reinstall
text = re.sub(
    r"\ndef ps4_linux_gamepad_icon\(.*?\n    return icon_name\n\n",
    "\n" + helper,
    text,
    count=1,
    flags=re.S,
)
if "def ps4_linux_gamepad_icon" not in text:
    idx = text.find("\nclass ")
    if idx < 0:
        raise SystemExit("no class in ManagerDeviceList")
    text = text[:idx] + "\n" + helper + text[idx:]
# Prefer call site that also passes Name
old_calls = [
    '''try:
            _alias = device["Alias"] or ""
        except Exception:
            _alias = ""
        try:
            _modalias = device["Modalias"] or ""
        except Exception:
            _modalias = ""
        icon_info = self.get_icon_info(
            ps4_linux_gamepad_icon(device["Icon"], _alias, _modalias), 48, False)''',
    'icon_info = self.get_icon_info(\n            ps4_linux_gamepad_icon(device["Icon"], _alias, _modalias), 48, False)',
    'icon_info = self.get_icon_info(device["Icon"], 48, False)',
]
new = '''try:
            _alias = device["Alias"] or ""
        except Exception:
            _alias = ""
        try:
            _modalias = device["Modalias"] or ""
        except Exception:
            _modalias = ""
        try:
            _name = device["Name"] or ""
        except Exception:
            _name = ""
        icon_info = self.get_icon_info(
            ps4_linux_gamepad_icon(device["Icon"], _alias, _modalias, _name), 48, False)'''
if "ps4_linux_gamepad_icon(device[\"Icon\"], _alias, _modalias, _name)" not in text:
    replaced = False
    for old in old_calls:
        if old in text:
            text = text.replace(old, new, 1)
            replaced = True
            break
    if not replaced and "ps4_linux_gamepad_icon(device" in text:
        text = re.sub(
            r"ps4_linux_gamepad_icon\(device\[\"Icon\"\], _alias, _modalias\)",
            'ps4_linux_gamepad_icon(device["Icon"], _alias, _modalias, _name)',
            text,
            count=1,
        )
        if "try:\n            _name = device" not in text:
            text = text.replace(
                '''try:
            _modalias = device["Modalias"] or ""
        except Exception:
            _modalias = ""
''',
                '''try:
            _modalias = device["Modalias"] or ""
        except Exception:
            _modalias = ""
        try:
            _name = device["Name"] or ""
        except Exception:
            _name = ""
''',
                1,
            )
    elif "ps4_linux_gamepad_icon(device[\"Icon\"], _alias, _modalias, _name)" not in text:
        if 'icon_info = self.get_icon_info(device["Icon"], 48, False)' not in text:
            raise SystemExit("icon_info line not found for patch")
        text = text.replace(
            'icon_info = self.get_icon_info(device["Icon"], 48, False)', new, 1
        )
p.write_text(text)
print("patched", p)
PY
if [[ -f "$MDL" ]]; then
  if ! grep -q 'ps4_linux_gamepad_icon' "$MDL"; then
    cp -a "$MDL" "$MDL.ps4bak"
  fi
  python3 "$PATCH_PY"
  python3 -m compileall -q "$(dirname "$MDL")" 2>/dev/null || true
fi

# Alias any currently known Sony pads
/usr/local/sbin/ps4-bt-alias-playstation.sh || true

# Refresh blueman if session up
AUTH="$(ls -t /tmp/serverauth.* 2>/dev/null | head -1 || true)"
if [[ -n "$AUTH" ]] && pgrep -u "$U" -x jwm >/dev/null 2>&1; then
  uid="$(id -u "$U")"
  pkill -u "$U" -f blueman-manager 2>/dev/null || true
  runuser -u "$U" -- env DISPLAY=:0 XAUTHORITY="$AUTH" \
    XDG_RUNTIME_DIR=/run/user/"$uid" \
    DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"$uid"/bus \
    /usr/local/bin/ps4-bluetooth-gui >/dev/null 2>&1 || true
fi

echo "OK — icons: dualshock4 + dualsense; blueman maps by Alias/Modalias"
echo "Alias pass: /usr/local/sbin/ps4-bt-alias-playstation.sh"
