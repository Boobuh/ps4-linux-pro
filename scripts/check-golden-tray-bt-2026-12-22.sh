#!/usr/bin/env bash
# Repo gate for the 2026-12-22 golden state (user: "make sure this never happens again after reboot").
# Each rule below is a bug that really happened; see docs/PS4-BOOT-STATE.md.
#  - polish pkilled nm-applet/pasystray/blueman-tray after login → no LAN/sound icons after reboot
#  - ps4-tray.conf enabled lan/wifi/bluetooth/sound TrayButtons → duplicate icons next to the stock applets
#  - `jwm -reload` only reloads menus (JWM 2.3) → tray/clock edits never showed until next login
#  - failsafe rejected %S → clock seconds reverted
#  - missing /etc/bluetooth/input.conf (ClassicBondedOnly) → paired DualSense blinks and turns off
set -euo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"
P="$R/scripts/linux-postinstall"
G="$P/assets/psxitarch-safe-default"
fail=0
bad() { echo "FAIL: $*"; fail=1; }

# polish must not kill stock applets, and must end with a tray pass
grep -v '^[[:space:]]*#' "$P/ps4-desktop-polish.sh" | grep -qE 'pkill[^#]*-x (nm-applet|pasystray|blueman-tray)' \
  && bad "ps4-desktop-polish.sh kills a stock tray applet"
grep -q 'ps4-tray-order-lock.sh once' "$P/ps4-desktop-polish.sh" \
  || bad "ps4-desktop-polish.sh lacks the final tray-applet pass"

# tray conf: ours = freemem + wifi + lightshot + language; stock applets cover lan/bluetooth/sound
# (stock nm-applet draws ONE icon for the primary link — LAN — so Wi-Fi needs our button; user 2026-12-22)
for c in "$P/ps4-tray.conf" "$G/ps4-tray.conf"; do
  for id in freemem wifi lightshot language; do
    grep -qE "^$id\|[^|]*\|[^|]*\|1$" "$c" || bad "$c: $id must be enabled"
  done
  for id in lan bluetooth sound; do
    grep -qE "^$id\|[^|]*\|[^|]*\|0$" "$c" || bad "$c: $id TrayButton must be off (stock applet duplicates it)"
  done
done

# notifications: dunst before blueman, else a "Connected" window on every pad reconnect;
# order-lock runs as the desktop user from StartupCommand, where runuser fails
for f in "$P/ps4-tray-order-lock.sh" "$G/bin/ps4-tray-order-lock.sh"; do
  grep -q 'for name in dunst nm-applet' "$f" || bad "$f: dunst must be ensured first"
  grep -q 'EUID -eq 0' "$f" || bad "$f: applet start must not require root (runuser)"
done

# tray edits must restart JWM (reload = menus only); clock keeps seconds
for f in "$P/ps4-tray-order-lock.sh" "$G/bin/ps4-tray-order-lock.sh"; do
  grep -v '^[[:space:]]*#' "$f" | grep -q 'jwm -reload' && bad "$f uses jwm -reload (menus only in JWM 2.3)"
  grep -q 'jwm -restart' "$f" || bad "$f: jwm_reload must use jwm -restart"
done
for f in "$P/ps4-tray-jwmrc-sot.py" "$G/bin/ps4-tray-jwmrc-sot.py"; do
  grep -q 'CLOCK_XML = .*%H:%M:%S' "$f" || bad "$f: clock must show seconds"
done
for f in "$P/ps4-jwmrc-failsafe.sh" "$G/bin/ps4-jwmrc-failsafe.sh"; do
  grep -q "format=\"\[^\"\]\*%S" "$f" && bad "$f still rejects %S"
done
grep -q '%H:%M:%S' "$G/jwmrc-default.xml" || bad "golden jwmrc-default.xml clock without seconds"

# Bluetooth: input.conf guard before every bluetoothd start, golden + heal
grep -qx 'ClassicBondedOnly=false' "$P/ps4-bt-input-conf.sh" || bad "ps4-bt-input-conf.sh must write ClassicBondedOnly=false"
grep -q 'ExecStartPre=-+/usr/local/sbin/ps4-bt-input-conf.sh' "$P/fix-bluetooth-ps4.sh" \
  || bad "fix-bluetooth-ps4.sh must install the ExecStartPre=-+ drop-in (ProtectSystem=full needs +)"
grep -q 'ps4-bt-input-conf.sh' "$P/restore-bluetooth-golden-ps4.sh" || bad "golden BT restore skips the input.conf guard"
grep -q 'ps4-bt-input-conf.sh' "$P/ps4-bt-heal.sh" || bad "ps4-bt-heal.sh does not re-assert input.conf"
for f in ps4-bt-input-conf.sh fix-bluetooth-ps4.sh restore-bluetooth-golden-ps4.sh; do
  cmp -s "$P/$f" "$G/bluetooth-golden/bin/$f" || bad "bluetooth-golden/bin/$f differs from scripts/linux-postinstall/$f"
done

# Pad desktop buttons (user 2026-12-22): D-pad = arrows, L3/R3 = left/right click, DualSense mic button =
# PS5-style mute with LED; installed by the BT installer, restored by boot heal.
grep -q 'hat_dirs(r\[7\] & 0x0F)' "$P/ps4-dualsense-touchpad.py" || bad "DualSense D-pad → arrows missing"
grep -q 'l3=bool(r\[8\] & 0x40), r3=bool(r\[8\] & 0x80)' "$P/ps4-dualsense-touchpad.py" || bad "DualSense L3/R3 → clicks missing"
grep -q 'mic_down = bool(r\[9\] & 0x04)' "$P/ps4-dualsense-touchpad.py" || bad "DualSense mic button mute missing"
grep -q 'p\[13 + 8\] = 1 if self.muted' "$P/ps4-dualsense-audio.py" || bad "audio daemon would turn the mic LED off while streaming"
grep -q 'BTN_THUMBL' "$P/ps4-pad-desktop-keys.py" || bad "DS4 L3/R3 → clicks missing"
grep -q 'keys.set_sticks((r\[0\] - 128)' "$P/ps4-dualsense-touchpad.py" || bad "DualSense sticks → cursor/window missing"
grep -q 'pad.set_sticks(' "$P/ps4-pad-desktop-keys.py" || bad "DS4 sticks → cursor/window missing"
grep -q '_NET_WM_STATE_FULLSCREEN' "$P/ps4_pad_input.py" || bad "right stick would move fullscreen windows"
grep -q 'parent.id != self.root.id' "$P/ps4_pad_input.py" || bad "window mover lost the JWM frame offset (windows drift down)"
grep -q 'ps4-pad-desktop-keys@%k.service' "$P/72-ps4-dualsense.rules" || bad "udev does not start the DS4 desktop-keys service"
for f in "$P/fix-bluetooth-ps4.sh" "$G/bluetooth-golden/bin/fix-bluetooth-ps4.sh"; do
  grep -q 'ps4_pad_input.py ps4_uhid_proxy.py ps4-pad-desktop-keys.py' "$f" || bad "$f does not install the pad desktop buttons + uhid proxy"
done
for x in ps4_pad_input.py ps4-pad-desktop-keys.py ps4-dualsense-touchpad.py ps4-dualsense-audio.py \
         ps4-pad-desktop-keys@.service 72-ps4-dualsense.rules; do
  grep -q "/$x|" "$P/ps4-ui-boot-heal.sh" || bad "boot heal does not restore $x"
done

# Mic tray (user 2026-12-22): own icon, Windows-style (flyout / menu / "in use by"); on / muted / not connected.
for f in "$P/ps4-tray-order-lock.sh" "$G/bin/ps4-tray-order-lock.sh"; do
  grep -q 'ps4-bt-battery-tray ps4-mic-tray; do' "$f" || bad "$f does not start the mic tray"
done
grep -q 'ps4-mic-tray.py' "$P/fix-bluetooth-ps4.sh" || bad "BT installer does not install the mic tray"
grep -q '/ps4-mic-tray.py|' "$P/ps4-ui-boot-heal.sh" || bad "boot heal does not restore the mic tray"
for f in "$P/ps4-mic-tray.py" "$P/ps4_pad_input.py"; do
  # /run/ps4-pad-mic is sticky 1777: renaming over root's state file is EPERM for the desktop user
  grep -q 'fd = os.open(path, os.O_WRONLY)' "$f" || bad "$f must overwrite the mic state file in place"
done
grep -q 'mic {.MUTED. if muted else .unmuted.} (tray)' "$P/ps4-dualsense-touchpad.py" || bad "touchpad daemon ignores tray mute (LED would not follow)"

# Games get a filtered uhid DualSense (user 2026-12-22: WoW jumped / pinged / walked with the mic on —
# mic audio = input report 0x31 type 2 on the same hidraw node).
grep -q 'vpad.input(data)' "$P/ps4-dualsense-touchpad.py" || bad "touchpad daemon does not feed the filtered uhid pad"
grep -q 'data\[0\] == 0x31 and (data\[1\] & 0x0F) != 1' "$P/ps4_uhid_proxy.py" || bad "uhid proxy lost the mic-audio filter"
grep -q 'GROUP="ps4pad", MODE="0660"' "$P/72-ps4-dualsense.rules" || bad "real DualSense hidraw readable by the desktop user (Wine sees mic audio)"
grep -q 'DEVPATH!="/devices/virtual/\*"' "$P/72-ps4-dualsense.rules" && bad "72 rules exclude /devices/virtual/* — BT pads live there (services died 2026-12-22)"
grep -q 'SupplementaryGroups=ps4pad' "$P/ps4-dualsense-audio@.service" || bad "audio daemon cannot open the real pad (group ps4pad)"
grep -q 'pad.mic = want_mic and not pad.muted' "$P/ps4-dualsense-audio.py" || bad "muted pad still streams mic audio"
grep -q 'set-default-source", pad.MIC_SOURCE' "$P/ps4-dualsense-audio.py" || bad "DualSense mic not made default input on connect"
grep -q 'misc/uhid/" in os.path.realpath' "$P/ps4-mic-tray.py" || bad "mic tray counts the uhid twin as a pad"
grep -q 'safety_refresh' "$P/ps4-mic-tray.py" || bad "mic tray can get stuck on a missed PulseAudio event"
for x in ps4_uhid_proxy.py ps4-dualsense-audio@.service; do
  grep -q "/$x|" "$P/ps4-ui-boot-heal.sh" || bad "boot heal does not restore $x"
done

# Spotify snap audio: it picks PipeWire whenever the socket exists, and the bare PS4 pipewire has no
# outputs → "playing" with no sound. The launcher must hide PipeWire so it uses PulseAudio (selected output).
grep -q '^export PIPEWIRE_REMOTE=' "$P/install-spotify-snap-ps4.sh" || bad "Spotify launcher does not hide PipeWire (silent Spotify)"

# boot heal restores the new critical files
for f in "$P/ps4-ui-boot-heal.sh" "$G/bin/ps4-ui-boot-heal.sh"; do
  for live in /usr/local/sbin/ps4-bt-input-conf.sh /etc/bluetooth/input.conf \
      /etc/systemd/system/bluetooth.service.d/ps4-input-conf.conf /usr/local/sbin/ps4-desktop-polish.sh \
      /usr/local/sbin/ps4-hdmi-wake-bounce.py /usr/local/sbin/ps4-bt-battery-tray.py /home/psxita/.local/bin/spotify; do
    grep -q "^$live|" "$f" || bad "$f manifest lacks $live"
  done
done

# golden copies of shared tray scripts stay identical to canonical
for f in ps4-tray-order-lock.sh ps4-jwmrc-failsafe.sh ps4-tray-jwmrc-sot.py ps4-ui-boot-heal.sh; do
  cmp -s "$P/$f" "$G/bin/$f" || bad "golden bin/$f differs from scripts/linux-postinstall/$f"
done

# Pads must never be host-paged (2026-12-23, btmon: DualSense "connects and disconnects instantly" —
# the pad's own link-up started autoreconnect, whose `bluetoothctl connect` collided with it).
A="$P/ps4-bt-autoreconnect.sh"
grep -q 'never host-paged' "$A" || bad "$A host-pages Sony pads again"
grep -q -- '--trust-only' "$A" || bad "$A lost --trust-only"
grep -q 'start ps4-bt-trust.service' "$P/99-ps4-bt-heal.rules" || bad "link-up rule no longer trust-only"
grep -q 'start ps4-bt-autoreconnect.service' "$P/99-ps4-bt-heal.rules" && bad "link-up rule pages devices again"
grep -q -- 'ps4-bt-autoreconnect.sh --trust-only' "$P/ps4-bt-trust.service" || bad "ps4-bt-trust.service not trust-only"
grep -q '99-ps4-bt-heal.rules' "$P/fix-bluetooth-ps4.sh" || bad "fix-bluetooth-ps4.sh does not install the link-up rule"
for e in ps4-bt-autoreconnect.sh ps4-bt-trust.service 99-ps4-bt-heal.rules; do
  grep -q "/ps4hdd/system/boot/$e" "$P/ps4-ui-boot-heal.sh" || bad "boot heal does not guard $e"
done
cmp -s "$A" "$G/bluetooth-golden/bin/ps4-bt-autoreconnect.sh" || bad "bluetooth-golden autoreconnect differs"

# Face buttons (user 2026-12-23): cross Enter, circle Esc, square Tab, triangle Space — both pads.
grep -q 'e.KEY_ENTER, e.KEY_ESC, e.KEY_TAB, e.KEY_SPACE' "$P/ps4_pad_input.py" || bad "face-button keys missing"
grep -q 'dualsense_face(r\[7\])' "$P/ps4-dualsense-touchpad.py" || bad "DualSense face buttons not wired"
grep -q 'face = DS4_FACE' "$P/ps4-pad-desktop-keys.py" || bad "DualShock 4 face buttons not wired"

# One sound icon (2026-12-23): jwmrc `pasystray &` raced order-lock → 2 pasystray. Same flock everywhere.
grep -q 'flock -n {APPLET_LOCK.format(n)} {n} &amp;' "$P/ps4-tray-jwmrc-sot.py" || bad "jwmrc SoT starts stock applets without the flock"
grep -q 'setsid -f flock -n /tmp/.ps4-applet-$name.lock $cmd' "$P/ps4-tray-order-lock.sh" || bad "order-lock starts applets without the flock"

[[ $fail -eq 0 ]] && echo "OK golden tray + Bluetooth (2026-12-22)"
exit $fail
