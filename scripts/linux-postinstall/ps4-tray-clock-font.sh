#!/usr/bin/env bash
# Customize mid-tray datetime font/size (Apple SF by default).
#
# Usage:
#   ps4-tray-clock-font.sh get
#   ps4-tray-clock-font.sh set "SF Pro Text" 17
#   ps4-tray-clock-font.sh set "Yeseva One" 21
#   ps4-tray-clock-font.sh list
#   ps4-tray-clock-font.sh install-apple [/path/to/SFNS.ttf]
#
# Config (first existing wins for read; set always writes user conf):
#   ~/.config/ps4/tray-clock.conf
#   /usr/local/share/ps4/tray-clock.conf
# Env overrides: PS4_TRAY_CLOCK_FONT / PS4_TRAY_CLOCK_SIZE / PS4_TRAY_CLOCK_PANGO
set -euo pipefail

U="${SUDO_USER:-psxita}"
if [[ "$(id -u)" -eq 0 ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
else
  U=$(id -un)
  H=${HOME:-/home/psxita}
fi
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

USER_CONF="${PS4_TRAY_CLOCK_CONF:-$H/.config/ps4/tray-clock.conf}"
SYS_CONF=/usr/local/share/ps4/tray-clock.conf
FONT_DIR=/usr/local/share/fonts/ps4-tray-clock
FC_CONF=/etc/fonts/conf.d/59-ps4-sf-pro-text.conf

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

ensure_user_conf_dir() {
  mkdir -p "$(dirname "$USER_CONF")"
  chown "$U:$U" "$(dirname "$USER_CONF")" 2>/dev/null || true
}

read_kv() {
  local key="$1" f
  for f in "${PS4_TRAY_CLOCK_CONF:-}" "$USER_CONF" "$SYS_CONF"; do
    [[ -n "$f" && -f "$f" ]] || continue
    awk -F= -v k="$key" '
      $0 ~ /^[[:space:]]*#/ {next}
      tolower($1)==tolower(k) {
        sub(/^[^=]*=/,""); gsub(/^[[:space:]]+|[[:space:]]+$/,"");
        gsub(/^["'\'']|["'\'']$/,""); print; exit
      }' "$f"
    return 0
  done
  return 1
}

cmd_get() {
  local family size pango
  family=$(read_kv family 2>/dev/null || read_kv font 2>/dev/null || echo "SF Pro Text")
  size=$(read_kv size 2>/dev/null || echo 17)
  pango=$(read_kv pango 2>/dev/null || true)
  echo "conf_user=$USER_CONF"
  echo "conf_sys=$SYS_CONF"
  [[ -f "$USER_CONF" ]] && echo "using=$USER_CONF" || {
    [[ -f "$SYS_CONF" ]] && echo "using=$SYS_CONF" || echo "using=(defaults)"
  }
  echo "family=$family"
  echo "size=$size"
  [[ -n "${pango:-}" ]] && echo "pango=$pango"
  if command -v fc-list >/dev/null 2>&1; then
    if fc-list ":family=$family" family 2>/dev/null | grep -q .; then
      echo "installed=yes"
    else
      echo "installed=no (will fall back until install-apple / font present)"
    fi
  fi
}

cmd_set() {
  local family="${1:-}" size="${2:-}"
  [[ -n "$family" ]] || usage
  [[ -n "$size" ]] || size=17
  if ! [[ "$size" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    echo "FAIL: size must be a number (got $size)" >&2
    exit 1
  fi
  ensure_user_conf_dir
  cat >"$USER_CONF" <<EOF
# ps4-tray-clock — datetime font (edit anytime; clock reloads within ~2s)
# Examples:
#   family=SF Pro Text
#   size=17
#   family=Yeseva One
#   size=21
# Optional full Pango override (ignores family/size):
#   pango=SF Pro Display Bold 16
family=$family
size=$size
EOF
  chown "$U:$U" "$USER_CONF" 2>/dev/null || true
  echo "OK wrote $USER_CONF"
  echo "  family=$family size=$size"
  echo "Clock picks this up within ~2s (no restart needed)."
}

cmd_list() {
  echo "=== installed candidates ==="
  for fam in "SF Pro Text" "SF Pro Display" ".SF NS" "SF NS Text" "Helvetica Neue" "Yeseva One" "Cantarell"; do
    if fc-list ":family=$fam" family 2>/dev/null | grep -q .; then
      echo "  OK  $fam"
    else
      echo "  --  $fam"
    fi
  done
  echo "=== tip ==="
  echo "  $0 set \"SF Pro Text\" 17"
  echo "  $0 set \"Yeseva One\" 21"
  echo "  $0 install-apple   # install SF from a .ttf/.otf path"
}

# Alias .SF NS → SF Pro Text; force normal width + regular weight
# (SFNS.ttf ships many Compressed faces that fontconfig otherwise prefers).
write_fc_alias() {
  install -d "$(dirname "$FC_CONF")"
  cat >"$FC_CONF" <<'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<!-- Map Apple SFNS (.SF NS) to friendly SF Pro Text for ps4-tray-clock -->
<fontconfig>
  <match target="scan">
    <test name="family"><string>.SF NS</string></test>
    <edit name="family" mode="prepend" binding="strong"><string>SF Pro Text</string></edit>
  </match>
  <match target="pattern">
    <test name="family"><string>SF Pro Text</string></test>
    <edit name="family" mode="append" binding="weak"><string>.SF NS</string></edit>
    <edit name="width" mode="assign"><const>normal</const></edit>
    <edit name="weight" mode="assign"><const>regular</const></edit>
  </match>
</fontconfig>
EOF
}

cmd_install_apple() {
  local src="${1:-}"
  install -d "$FONT_DIR"
  if [[ -z "$src" ]]; then
    for c in \
      /tmp/SFNS.ttf \
      /tmp/SF-Pro-Text-Regular.otf \
      /tmp/SFProText.ttf \
      "$FONT_DIR/SFNS.ttf"
    do
      [[ -f "$c" ]] && src=$c && break
    done
  fi
  if [[ -z "$src" || ! -f "$src" ]]; then
    echo "FAIL: pass a font file, e.g.:" >&2
    echo "  scp /System/Library/Fonts/SFNS.ttf psxita@HOST:/tmp/" >&2
    echo "  sudo $0 install-apple /tmp/SFNS.ttf" >&2
    exit 1
  fi
  install -m 644 "$src" "$FONT_DIR/$(basename "$src")"
  write_fc_alias
  fc-cache -f "$FONT_DIR" 2>/dev/null || true
  fc-cache -f 2>/dev/null || true
  echo "OK installed $(basename "$src") → $FONT_DIR"
  if fc-list ":family=SF Pro Text" family 2>/dev/null | grep -q . || \
     fc-list ":family=.SF NS" family 2>/dev/null | grep -q .; then
    echo "OK fontconfig sees SF Pro Text / .SF NS"
  else
    echo "WARN: fontconfig may need a moment; try: fc-list | grep -i 'SF'"
  fi
  # Seed default user conf if missing (pango Regular avoids Compressed faces)
  if [[ ! -f "$USER_CONF" ]]; then
    ensure_user_conf_dir
    cat >"$USER_CONF" <<'EOF'
# ps4-tray-clock — datetime font (edit anytime; clock reloads within ~2s)
family=SF Pro Text
size=17
pango=SF Pro Text Regular 17
EOF
    chown "$U:$U" "$USER_CONF" 2>/dev/null || true
    echo "OK seeded $USER_CONF (SF Pro Text Regular 17)"
  fi
}

# Seed system default conf (does not override user)
cmd_seed_default() {
  install -d /usr/local/share/ps4
  if [[ ! -f "$SYS_CONF" ]]; then
    cat >"$SYS_CONF" <<'EOF'
# System default for ps4-tray-clock (override in ~/.config/ps4/tray-clock.conf)
family=SF Pro Text
size=17
EOF
    echo "OK wrote $SYS_CONF"
  else
    echo "OK $SYS_CONF already present"
  fi
}

case "${1:-}" in
  get) cmd_get ;;
  set) shift; cmd_set "${1:-}" "${2:-}" ;;
  list) cmd_list ;;
  install-apple) shift; cmd_install_apple "${1:-}" ;;
  seed-default) cmd_seed_default ;;
  -h|--help|help|"") usage ;;
  *) usage ;;
esac
