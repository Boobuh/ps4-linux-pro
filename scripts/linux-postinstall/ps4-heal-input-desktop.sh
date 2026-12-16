#!/bin/bash
# Heal Linux desktop + HID seat. No USB reset — Orbis proves hardware OK.
# Also undoes persistent getty masks that caused tty1 log-only boots.
# PS4_SUDO_ELEVATE
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"
set +e
umask 022
HDD=/ps4hdd/system/boot

systemctl unmask getty@tty1.service getty@tty2.service getty@tty3.service 2>/dev/null || true
rm -f /etc/systemd/system/getty@tty1.service /etc/systemd/system/getty@tty2.service /etc/systemd/system/getty@tty3.service 2>/dev/null || true
systemctl stop getty@tty1 getty@tty2 getty@tty3 2>/dev/null || true

rm -f /etc/libinput/local-overrides.quirks
rm -f /usr/local/sbin/fix-ps4-mouse-ghost.sh /usr/local/sbin/fix-ps4-mouse-ghost.sh.off
rm -f /etc/udev/rules.d/99-ps4-usb-hid-nosuspend.rules

# Install ensure helper from boot slot if present
for f in ps4-desktop-ensure.sh ps4-desktop-ensure.service ps4-desktop-ensure.timer ps4-desktop-pre.sh ps4-desktop-launch.sh; do
  if [ -f "$HDD/$f" ]; then
    case "$f" in
      *.sh)
        cp -f "$HDD/$f" /usr/local/sbin/"$f"
        chmod 755 /usr/local/sbin/"$f"
        ;;
      *.service|*.timer)
        cp -f "$HDD/$f" /etc/systemd/system/"$f"
        ;;
    esac
  fi
done
systemctl daemon-reload 2>/dev/null || true
systemctl enable ps4-desktop-ensure.service ps4-desktop-ensure.timer 2>/dev/null || true
systemctl start ps4-desktop-ensure.timer 2>/dev/null || true

ps -eo pid,cmd | awk '/ps4-desktop-launch/ && !/awk/{print $1}' | while read p; do kill -9 "$p"; done
for p in $(pgrep -x Xorg) $(pgrep -x jwm) $(pgrep -x startx); do kill -9 $p 2>/dev/null; done
sleep 1
chvt 1 2>/dev/null || true

if [ -x /usr/local/sbin/ps4-desktop-ensure.sh ]; then
  /usr/local/sbin/ps4-desktop-ensure.sh
else
  nohup /usr/local/sbin/ps4-desktop-launch.sh >/tmp/ps4-launch.log 2>&1 &
  sleep 8
fi

pgrep -a Xorg; pgrep -a jwm
DISPLAY=:0 xinput list 2>/dev/null | grep 0513 || true
echo DONE
