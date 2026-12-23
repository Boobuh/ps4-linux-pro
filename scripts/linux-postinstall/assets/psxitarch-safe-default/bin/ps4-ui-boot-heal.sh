#!/usr/bin/env bash
# Fast boot UI heal — desktop / Start / tray files + helpers.
# Hard deadline 10s. File-size cache + golden restore. No NM/USB/HDMI thrash.
#
# Usage:
#   ps4-ui-boot-heal.sh          # boot heal (default)
#   ps4-ui-boot-heal.sh cache    # refresh size cache from current good live files
#   ps4-ui-boot-heal.sh check    # check only (exit 1 if would restore)
#
# NEVER-AGAIN: wrap→py symlink / tiny shell-as-.py (clock/lang vanish after reboot).
set -eu
[[ "$(id -u)" -eq 0 ]] || exec /usr/bin/sudo -n /bin/bash "$0" "$@"

U=psxita
H=/home/psxita
HDD=/ps4hdd/system/boot
DATA=/data/linux/boot
SAFE=/usr/local/share/ps4-linux-pro
SAFE_ICONS="$SAFE/tray-icons"
SAFE_HOME="$H/.ps4-linux-pro-ui-safe"
CACHE_DIR=/var/lib/ps4
CACHE="$CACHE_DIR/ui-boot-heal.sizes"
CACHE_HDD="$HDD/ps4-ui-boot-heal.sizes"
LOG=/tmp/ps4-ui-boot-heal.log
DEADLINE_S=${PS4_UI_HEAL_DEADLINE:-10}
MODE="${1:-boot}"

mkdir -p "$CACHE_DIR" /tmp 2>/dev/null || true
: >>"$LOG" 2>/dev/null || true
exec >>"$LOG" 2>&1

STARTED=$SECONDS
log() { echo "ui-heal[$((SECONDS - STARTED))s]: $*"; }
time_left() { echo $(( DEADLINE_S - (SECONDS - STARTED) )); }
expired() { [[ $((SECONDS - STARTED)) -ge $DEADLINE_S ]]; }

# path|min_bytes|golden1|golden2|...
# shellcheck disable=SC2034
MANIFEST=$(cat <<'EOF'
/usr/local/bin/ps4-tray-clock.py|500|/ps4hdd/system/boot/ps4-tray-clock.py|/data/linux/boot/ps4-tray-clock.py
/usr/local/bin/ps4-tray-clock|200|/ps4hdd/system/boot/ps4-tray-clock|/data/linux/boot/ps4-tray-clock.sh|/ps4hdd/system/boot/ps4-tray-clock.sh
/usr/local/bin/ps4-kb-tray-applet.py|500|/ps4hdd/system/boot/ps4-kb-tray-applet.py|/data/linux/boot/ps4-kb-tray-applet.py
/usr/local/bin/ps4-kb-tray|200|/ps4hdd/system/boot/ps4-kb-tray|/data/linux/boot/ps4-kb-tray.sh|/ps4hdd/system/boot/ps4-kb-tray.sh
/usr/local/bin/ps4-start-easter-egg.py|500|/ps4hdd/system/boot/ps4-start-easter-egg.py|/data/linux/boot/ps4-start-easter-egg.py
/usr/local/bin/ps4-start-easter-egg|200|/ps4hdd/system/boot/ps4-start-easter-egg|/data/linux/boot/ps4-start-easter-egg.sh
/usr/local/sbin/ps4-tray-order-lock.sh|500|/ps4hdd/system/boot/ps4-tray-order-lock.sh|/data/linux/boot/ps4-tray-order-lock.sh
/usr/local/share/ps4/ps4-tray.conf|80|/usr/local/share/ps4-linux-pro/ps4-tray.conf|/ps4hdd/system/boot/ps4-tray.conf|/home/psxita/.ps4-linux-pro-ui-safe/ps4-tray.conf
# Language glyphs: min 250B (bold solid PNGs compress small; crush = shape not size)
/home/psxita/.icons/jwm/ps4-kb-tray-en.png|250|/usr/local/share/ps4-linux-pro/tray-icons/ps4-kb-tray-en.png|/ps4hdd/system/boot/ps4-kb-tray-en.png|/data/linux/boot/ps4-kb-tray-en.png|/usr/local/share/icons/ps4-kb-tray-en.png
/home/psxita/.icons/jwm/ps4-kb-tray-ua.png|250|/usr/local/share/ps4-linux-pro/tray-icons/ps4-kb-tray-ua.png|/ps4hdd/system/boot/ps4-kb-tray-ua.png|/data/linux/boot/ps4-kb-tray-ua.png|/usr/local/share/icons/ps4-kb-tray-ua.png
/home/psxita/.icons/jwm/psxita-tray-start-active.png|200|/usr/local/share/ps4-linux-pro/tray-icons/psxita-tray-start-active.png|/ps4hdd/system/boot/psxita-tray-start-active.png|/usr/local/share/ps4/psxita-tray-start-active.png
/home/psxita/.config/pcmanfm/default/desktop-items-0.conf|40|/usr/local/share/ps4-linux-pro/desktop-ui/desktop-items-0.conf|/home/psxita/.ps4-linux-pro-ui-safe/desktop-ui/desktop-items-0.conf|/ps4hdd/system/boot/desktop-items-0.conf
# 2026-12-22 golden (user: "make sure this never happens again after reboot"): BT pad reconnect guard,
# stock-applet-safe polish, tray order lock, HDMI wake bounce, battery tray.
/usr/local/sbin/ps4-bt-input-conf.sh|300|/ps4hdd/system/boot/ps4-bt-input-conf.sh|/usr/local/share/ps4-linux-pro/bluetooth-golden/bin/ps4-bt-input-conf.sh
/etc/systemd/system/bluetooth.service.d/ps4-input-conf.conf|40|/ps4hdd/system/boot/bluetooth-ps4-input-conf.conf
/etc/bluetooth/input.conf|50|/ps4hdd/system/boot/bluetooth-input.conf
/usr/local/sbin/ps4-desktop-polish.sh|4000|/ps4hdd/system/boot/ps4-desktop-polish.sh
/usr/local/sbin/ps4-hdmi-mode-bounce.sh|1000|/ps4hdd/system/boot/ps4-hdmi-mode-bounce.sh
/usr/local/sbin/ps4-hdmi-wake-bounce.py|1500|/ps4hdd/system/boot/ps4-hdmi-wake-bounce.py
/etc/systemd/system/ps4-hdmi-wake-bounce.service|200|/ps4hdd/system/boot/ps4-hdmi-wake-bounce.service
/usr/local/sbin/ps4-bt-battery-tray.py|1500|/ps4hdd/system/boot/ps4-bt-battery-tray.py
/usr/local/sbin/ps4_pad_input.py|2000|/ps4hdd/system/boot/ps4_pad_input.py
/usr/local/sbin/ps4_uhid_proxy.py|3000|/ps4hdd/system/boot/ps4_uhid_proxy.py
/etc/systemd/system/ps4-dualsense-audio@.service|300|/ps4hdd/system/boot/ps4-dualsense-audio@.service
/usr/local/sbin/ps4-mic-tray.py|3000|/ps4hdd/system/boot/ps4-mic-tray.py
/usr/local/sbin/ps4-pad-desktop-keys.py|1200|/ps4hdd/system/boot/ps4-pad-desktop-keys.py
/usr/local/sbin/ps4-dualsense-touchpad.py|4000|/ps4hdd/system/boot/ps4-dualsense-touchpad.py
/usr/local/sbin/ps4-dualsense-audio.py|10000|/ps4hdd/system/boot/ps4-dualsense-audio.py
/etc/systemd/system/ps4-pad-desktop-keys@.service|200|/ps4hdd/system/boot/ps4-pad-desktop-keys@.service
/etc/systemd/system/ps4-dualsense-touchpad@.service|200|/ps4hdd/system/boot/ps4-dualsense-touchpad@.service
/etc/udev/rules.d/72-ps4-dualsense.rules|800|/ps4hdd/system/boot/72-ps4-dualsense.rules
/usr/local/sbin/ps4-bt-autoreconnect.sh|3800|/ps4hdd/system/boot/ps4-bt-autoreconnect.sh
/etc/systemd/system/ps4-bt-trust.service|450|/ps4hdd/system/boot/ps4-bt-trust.service
/etc/udev/rules.d/99-ps4-bt-heal.rules|820|/ps4hdd/system/boot/99-ps4-bt-heal.rules
/usr/local/sbin/ps4-stability-guard.sh|1800|/ps4hdd/system/boot/ps4-stability-guard.sh
/home/psxita/.local/bin/spotify|2500|/ps4hdd/system/boot/spotify-launcher
EOF
)

file_size() {
  local f=$1
  [[ -f "$f" ]] || { echo 0; return; }
  wc -c <"$f" 2>/dev/null | tr -d ' ' || echo 0
}

cache_get() {
  local path=$1 c=$CACHE
  [[ -f "$c" ]] || c=$CACHE_HDD
  [[ -f "$c" ]] || return 1
  awk -F'|' -v p="$path" '$1==p {print $2; exit}' "$c" 2>/dev/null
}

cache_write_line() {
  local path=$1 sz=$2
  mkdir -p "$CACHE_DIR" 2>/dev/null || true
  local tmp
  tmp=$(mktemp)
  if [[ -f "$CACHE" ]]; then
    grep -v "^${path}|" "$CACHE" >"$tmp" 2>/dev/null || true
  fi
  echo "${path}|${sz}" >>"$tmp"
  mv -f "$tmp" "$CACHE"
  cp -f "$CACHE" "$CACHE_HDD" 2>/dev/null || true
}

pick_golden() {
  local g
  for g in "$@"; do
    [[ -n "$g" && -f "$g" && -s "$g" ]] || continue
    echo "$g"
    return 0
  done
  return 1
}

# Restore live from first good golden. Never write through a symlink to .py.
restore_file() {
  local live=$1 min=$2
  shift 2
  local gold sz_live sz_gold sz_cache
  gold=$(pick_golden "$@") || { log "NO_GOLDEN $live"; return 1; }
  sz_live=$(file_size "$live")
  sz_gold=$(file_size "$gold")
  sz_cache=$(cache_get "$live" || true)

  local need=0
  if [[ ! -f "$live" ]]; then
    need=1
  elif [[ "$sz_live" -lt "$min" ]]; then
    need=1
  elif [[ -n "$sz_cache" && "$sz_live" != "$sz_cache" ]]; then
    # Cached good size exists and live drifted (corrupt/truncated/wrong install)
    need=1
  elif [[ "$sz_gold" -gt 0 && "$sz_live" -lt $((sz_gold / 4)) ]]; then
    # Live is tiny vs golden (classic wrap-overwrote-.py)
    need=1
  fi

  # Symlink wrap→py is poison for later printf installs
  if [[ -L "$live" ]]; then
    need=1
  fi

  if [[ "$need" -eq 0 ]]; then
    return 0
  fi

  log "RESTORE $live (${sz_live}B) ← $gold (${sz_gold}B) cache=${sz_cache:-none}"
  mkdir -p "$(dirname "$live")" 2>/dev/null || true
  rm -f "$live"
  install -m755 "$gold" "$live" 2>/dev/null || cp -f "$gold" "$live"
  # Icons / conf not executable
  case "$live" in
    *.png|*.conf|*.xml) chmod 644 "$live" 2>/dev/null || true ;;
  esac
  case "$live" in
    /home/psxita/*) chown "$U:$U" "$live" 2>/dev/null || true ;;
  esac
  cache_write_line "$live" "$(file_size "$live")"
  return 0
}

heal_helpers() {
  local line live min rest
  while IFS= read -r line; do
    expired && { log "DEADLINE during helpers"; return 0; }
    [[ -z "$line" || "$line" == \#* ]] && continue
    live=${line%%|*}
    rest=${line#*|}
    min=${rest%%|*}
    rest=${rest#*|}
    # shellcheck disable=SC2086
    IFS='|' read -r -a golds <<<"$rest"
    restore_file "$live" "$min" "${golds[@]}" || true
  done <<<"$MANIFEST"

  # NEVER-AGAIN: refuse crushed EN/UA (FILL-normalize leftovers). Prefer golden.
  lang_bad() {
    local f=$1
    [[ -f "$f" ]] || return 0
    # Shape SoT (not byte size): FILL-crush → short bh / low bright / squashed aspect.
    # Bold solid glyphs can be <600B and still good.
    python3 - "$f" <<'PY' 2>/dev/null || return 1
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA")
xs, ys = [], []
bright = 0
for y in range(im.height):
    for x in range(im.width):
        r, g, b, a = im.getpixel((x, y))
        if a > 40 and r + g + b > 180:
            xs.append(x); ys.append(y); bright += 1
if not xs:
    raise SystemExit(0)  # empty = bad
bw = max(xs) - min(xs) + 1
bh = max(ys) - min(ys) + 1
aspect = bw / max(1, bh)
bad = bh < 18 or bw < 24 or bright < 180 or aspect < 1.15 or aspect > 2.6
raise SystemExit(0 if bad else 1)
PY
  }
  if command -v timeout >/dev/null 2>&1 && [[ -x /usr/local/sbin/ps4-kb-tray-boot-prep.sh ]]; then
    for _lab in en ua; do
      if lang_bad "$H/.icons/jwm/ps4-kb-tray-${_lab}.png"; then
        log "glyphs bad — boot-prep prerender"
        timeout 20 /usr/local/sbin/ps4-kb-tray-boot-prep.sh >/dev/null 2>&1 || true
        break
      fi
    done
  fi
  for lab in en ua; do
    live="$H/.icons/jwm/ps4-kb-tray-${lab}.png"
    if lang_bad "$live"; then
      gold=$(pick_golden \
        "$SAFE_ICONS/ps4-kb-tray-${lab}.png" \
        "$HDD/ps4-kb-tray-${lab}.png" \
        "/usr/local/share/icons/ps4-kb-tray-${lab}.png") || true
      if [[ -n "${gold:-}" ]]; then
        log "RESTORE crushed language glyph $live ← $gold"
        cp -f "$gold" "$live"
        chown "$U:$U" "$live" 2>/dev/null || true
      fi
    fi
  done
  # Default EN glyph for StatusIcon
  if [[ -f "$H/.icons/jwm/ps4-kb-tray-en.png" ]]; then
    cp -f "$H/.icons/jwm/ps4-kb-tray-en.png" "$H/.icons/jwm/ps4-kb-tray.png" 2>/dev/null || true
    cp -f "$H/.icons/jwm/ps4-kb-tray-en.png" "$H/.icons/jwm/ps4-lang-tray.png" 2>/dev/null || true
    chown "$U:$U" "$H/.icons/jwm/ps4-kb-tray.png" "$H/.icons/jwm/ps4-lang-tray.png" 2>/dev/null || true
  fi
  # System icon copies for resolve paths
  if [[ -f "$H/.icons/jwm/ps4-kb-tray-en.png" ]]; then
    mkdir -p /usr/local/share/icons
    cp -f "$H/.icons/jwm/ps4-kb-tray-en.png" /usr/local/share/icons/ps4-kb-tray-en.png 2>/dev/null || true
    cp -f "$H/.icons/jwm/ps4-kb-tray-ua.png" /usr/local/share/icons/ps4-kb-tray-ua.png 2>/dev/null || true
  fi
  if [[ -f "$H/.icons/jwm/psxita-tray-start-active.png" ]]; then
    mkdir -p /usr/local/share/ps4 /usr/local/share/icons
    cp -f "$H/.icons/jwm/psxita-tray-start-active.png" /usr/local/share/ps4/psxita-tray-start-active.png 2>/dev/null || true
    cp -f "$H/.icons/jwm/psxita-tray-start-active.png" /usr/local/share/icons/psxita-tray-start-active.png 2>/dev/null || true
  fi
}

# mtime+size of the manifest. A matching stamp means this boot already
# proved the files, so skip the PIL walk and the jwmrc python pass.
UI_STAMP=/var/lib/ps4/ui-boot-heal.ok
UI_STAMP_HDD=$HDD/ps4-ui-boot-heal.ok

ui_fingerprint() {
  local line live mt sz
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    live=${line%%|*}
    [[ -f "$live" && ! -L "$live" ]] || return 1
    mt=$(stat -c %Y "$live" 2>/dev/null || stat -f %m "$live" 2>/dev/null) || return 1
    sz=$(stat -c %s "$live" 2>/dev/null || stat -f %z "$live" 2>/dev/null) || return 1
    printf '%s|%s|%s\n' "$live" "$mt" "$sz"
  done <<<"$MANIFEST"
}

ui_stamp_matches() {
  local cur stamp
  cur=$(ui_fingerprint) || return 1
  [[ -n "$cur" ]] || return 1
  for stamp in "$UI_STAMP" "$UI_STAMP_HDD"; do
    [[ -f "$stamp" ]] || continue
    [[ "$(cat "$stamp" 2>/dev/null)" == "$cur" ]] && return 0
  done
  return 1
}

ui_stamp_write() {
  local cur
  cur=$(ui_fingerprint) || return 0
  [[ -n "$cur" ]] || return 0
  mkdir -p "$CACHE_DIR" 2>/dev/null || true
  printf '%s\n' "$cur" >"$UI_STAMP" 2>/dev/null || true
  printf '%s\n' "$cur" >"$UI_STAMP_HDD" 2>/dev/null || true
}

heal_jwmrc() {
  expired && return 0
  [[ -x /usr/local/sbin/ps4-jwmrc-failsafe.sh ]] || return 0
  # No stamp yet: a full check is ~10s and blows this deadline. desktop-pre
  # runs the unbounded check before X and writes the stamp.
  if [[ ! -f /var/lib/ps4/jwmrc-ok.stamp && ! -f "$HDD/ps4-jwmrc-ok.stamp" ]]; then
    log "jwmrc not stamped — desktop-pre validates before X"
    return 0
  fi
  if /usr/local/sbin/ps4-jwmrc-failsafe.sh check "$U" >/dev/null 2>&1; then
    log "jwmrc OK"
    return 0
  fi
  local left
  left=$(time_left)
  [[ "$left" -ge 3 ]] || { log "jwmrc BAD — defer restore (budget ${left}s)"; return 0; }
  log "jwmrc BAD → failsafe restore"
  timeout "$left" /usr/local/sbin/ps4-jwmrc-failsafe.sh "$U" >/dev/null 2>&1 || true
}

# After X/jwm: restart missing applets (bounded leftover budget)
heal_live_applets() {
  expired && return 0
  pgrep -u "$(id -u "$U" 2>/dev/null || echo 1000)" -x jwm >/dev/null 2>&1 || {
    log "jwm not up — skip live applets"
    return 0
  }
  local left
  left=$(time_left)
  [[ "$left" -gt 1 ]] || return 0

  if [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
    log "order-lock once (budget ${left}s)"
    timeout "$left" /usr/local/sbin/ps4-tray-order-lock.sh once >/tmp/ps4-tray-order-once.log 2>&1 || true
  fi
}

cmd_cache() {
  log "refresh size cache from live"
  local line live
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    live=${line%%|*}
    [[ -f "$live" ]] || continue
    cache_write_line "$live" "$(file_size "$live")"
    log "cache $live=$(file_size "$live")"
  done <<<"$MANIFEST"
  if [[ -f "$H/.jwmrc" ]]; then
    cache_write_line "$H/.jwmrc" "$(file_size "$H/.jwmrc")"
  fi
  log "cache written $CACHE"
}

cmd_check() {
  local bad=0 line live min rest sz
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    live=${line%%|*}
    rest=${line#*|}
    min=${rest%%|*}
    sz=$(file_size "$live")
    if [[ ! -f "$live" || "$sz" -lt "$min" || -L "$live" ]]; then
      log "BAD $live size=$sz min=$min symlink=$([[ -L $live ]] && echo y || echo n)"
      bad=1
    fi
  done <<<"$MANIFEST"
  return "$bad"
}

cmd_boot() {
  log "START deadline=${DEADLINE_S}s"
  if ui_stamp_matches; then
    log "SKIP unchanged (stamp)"
    return 0
  fi
  heal_helpers
  heal_jwmrc
  heal_live_applets
  if ! expired; then
    ui_stamp_write
  fi
  log "DONE elapsed=$((SECONDS - STARTED))s"
}

case "$MODE" in
  cache) cmd_cache ;;
  check) cmd_check ;;
  boot|*) cmd_boot ;;
esac
exit 0
