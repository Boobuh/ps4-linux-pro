#!/usr/bin/env bash
# Windows-key behaviour for the PS4 JWM desktop.
#
#   1st tap of Win : minimize every normal window, then open the Start menu
#   2nd tap of Win : close the Start menu
#   Win + <key>    : left alone (combos are not hijacked)
#
# Why a listener and not a <Key> binding in .jwmrc: while a JWM menu is open it holds
# the keyboard grab, so a JWM key binding never sees the second press. XInput2 raw
# events are delivered regardless of grabs, so this daemon can see both taps.
#
# Installed: /usr/local/bin/ps4-win-key  (run by ps4-win-key.service as psxita)
# Needs: xorg-xinput, xdotool, xprop, xwininfo.   Usage: ps4-win-key [daemon|toggle]
set -uo pipefail

export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" ]]; then
  for a in "$HOME/.Xauthority" /tmp/serverauth.*; do
    [[ -e $a ]] && export XAUTHORITY=$a && break
  done
fi

# Start button centre (TrayButton 48x48 at 0,0 — ps4-tray.conf height=48)
START_X=24
START_Y=24
# evdev: KEY_LEFTMETA=125 / KEY_RIGHTMETA=126, X keycode = +8
SUPER_L=133
SUPER_R=134

# JWM menus are unnamed, class-less, override-redirect windows under the tray.
# Match: unnamed root child, 100..700 px wide, >=40 px tall, top edge at y 40..60.
menu_open() {
  xwininfo -root -tree 2>/dev/null | awk '
    /^ +0x[0-9a-f]+ \(has no name\): \(\)  / {
      if (match($0, /[0-9]+x[0-9]+\+-?[0-9]+\+-?[0-9]+/)) {
        g = substr($0, RSTART, RLENGTH)
        split(g, a, "x"); w = a[1]
        split(a[2], b, "+"); h = b[1]; y = b[3]
        if (w >= 100 && w <= 700 && h >= 40 && y >= 40 && y <= 60) found = 1
      }
    }
    END { exit found ? 0 : 1 }'
}

# Minimize normal top-level windows only (not desktop/dock/menus, not pcmanfm desktop).
minimize_all() {
  local ids wid ty
  ids=$(xprop -root _NET_CLIENT_LIST 2>/dev/null | sed 's/.*# //; s/,//g')
  for wid in $ids; do
    ty=$(xprop -id "$wid" _NET_WM_WINDOW_TYPE _NET_WM_STATE 2>/dev/null)
    case "$ty" in
      *_NET_WM_WINDOW_TYPE_DOCK*|*_NET_WM_WINDOW_TYPE_DESKTOP*|*_NET_WM_WINDOW_TYPE_MENU*|\
      *_NET_WM_WINDOW_TYPE_NOTIFICATION*|*_NET_WM_WINDOW_TYPE_TOOLTIP*|*_NET_WM_STATE_HIDDEN*) continue ;;
    esac
    xdotool windowminimize "$wid" >/dev/null 2>&1 || true
  done
}

toggle() {
  if menu_open; then
    xdotool key --clearmodifiers Escape
    return 0
  fi
  minimize_all
  sleep 0.25
  local loc ox oy
  loc=$(xdotool getmouselocation --shell 2>/dev/null)
  ox=$(sed -n 's/^X=//p' <<<"$loc"); oy=$(sed -n 's/^Y=//p' <<<"$loc")
  xdotool mousemove "$START_X" "$START_Y" click 1
  # put the pointer back where the user had it (menu stays open until clicked away)
  [[ -n "$ox" && -n "$oy" ]] && { sleep 0.15; xdotool mousemove "$ox" "$oy"; }
}

daemon() {
  command -v xinput >/dev/null 2>&1 || { echo "xinput missing (pacman -S xorg-xinput)" >&2; exit 1; }
  local armed=0 kind="" last=0 now
  xinput test-xi2 --root 2>/dev/null | while IFS= read -r line; do
    case "$line" in
      *"(RawKeyPress)"*)   kind=press ;;
      *"(RawKeyRelease)"*) kind=release ;;
      *"detail:"*)
        [[ -n "$kind" ]] || continue
        code="${line##*detail: }"; code="${code//[[:space:]]/}"
        if [[ "$code" == "$SUPER_L" || "$code" == "$SUPER_R" ]]; then
          if [[ $kind == press ]]; then armed=1; else
            if [[ $armed -eq 1 ]]; then
              now=$(date +%s%N); now=$((now/1000000))
              if (( now - last > 400 )); then last=$now; toggle & fi
            fi
            armed=0
          fi
        else
          [[ $kind == press ]] && armed=0     # Win+<key> combo — not a bare tap
        fi
        kind=""
        ;;
    esac
  done
  exit 1   # xinput ended (X restarted) → systemd restarts us
}

case "${1:-daemon}" in
  daemon) daemon ;;
  toggle) toggle ;;
  *) echo "usage: $0 [daemon|toggle]" >&2; exit 2 ;;
esac
