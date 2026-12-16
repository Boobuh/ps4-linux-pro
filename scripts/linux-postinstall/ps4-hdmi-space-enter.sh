#!/bin/bash
# Passive Space+Enter chord. Does not grab either key, so typing still works.
# JWM can only bind modifier+key, and Ctrl+Space is already the layout toggle.
# Fires ps4-hdmi-mode-bounce.sh once when both keys are down, in either order.
set -u
export DISPLAY="${DISPLAY:-:0}"
for a in /home/psxita/.Xauthority /root/.Xauthority; do
  [[ -f "$a" ]] && export XAUTHORITY="$a" && break
done

SPACE=65
ENTER=36
space_down=0
enter_down=0
kind=

fire() {
  logger -t ps4-hdmi-chord "Space+Enter — mode bounce"
  /usr/local/sbin/ps4-hdmi-mode-bounce.sh >/tmp/ps4-hdmi-mode-bounce.log 2>&1 &
}

apply() {
  case "$code" in
    "$SPACE")
      if [[ "$kind" == press ]]; then
        space_down=1
        [[ "$enter_down" == 1 ]] && fire
      else
        space_down=0
      fi
      ;;
    "$ENTER")
      if [[ "$kind" == press ]]; then
        enter_down=1
        [[ "$space_down" == 1 ]] && fire
      else
        enter_down=0
      fi
      ;;
  esac
}

if [[ "${1:-}" == --self-test ]]; then
  fired=0
  fire() { fired=$((fired + 1)); }
  kind=press; code=$ENTER; apply
  kind=release; code=$ENTER; apply
  [[ "$fired" == 0 ]] || { echo "FAIL enter alone fired"; exit 1; }
  kind=press; code=$SPACE; apply
  kind=release; code=$SPACE; apply
  [[ "$fired" == 0 ]] || { echo "FAIL space alone fired"; exit 1; }
  kind=press; code=$SPACE; apply
  kind=press; code=$ENTER; apply
  [[ "$fired" == 1 ]] || { echo "FAIL space then enter count=$fired"; exit 1; }
  kind=release; code=$SPACE; apply
  kind=release; code=$ENTER; apply
  kind=press; code=$ENTER; apply
  kind=press; code=$SPACE; apply
  [[ "$fired" == 2 ]] || { echo "FAIL enter then space count=$fired"; exit 1; }
  echo "OK — Space+Enter detector"
  exit 0
fi

logger -t ps4-hdmi-chord "listening for Space+Enter (no grab)"
exec stdbuf -oL xinput test-xi2 --root | while IFS= read -r line; do
  case "$line" in
    *RawKeyPress*) kind=press ;;
    *RawKeyRelease*) kind=release ;;
    *"detail:"*)
      code=${line##*detail: }
      code=${code// /}
      apply
      ;;
  esac
done
