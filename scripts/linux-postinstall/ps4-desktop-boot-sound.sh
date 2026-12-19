#!/usr/bin/env bash
# Windows-like desktop-ready sound — once per kernel boot (not every ensure/relaunch).
# Usage: ps4-desktop-boot-sound.sh once|status|test
# Opt-out: touch /ps4hdd/system/boot/ps4-no-desktop-boot-sound
set -eu

MODE="${1:-once}"
U="${SUDO_USER:-psxita}"
if [[ "$(id -u)" -eq 0 ]]; then
  H=$(getent passwd "$U" | cut -d: -f6)
  UID_U=$(id -u "$U")
else
  U=$(id -un)
  H=${HOME:-/home/psxita}
  UID_U=$(id -u)
fi
[[ -n "$H" && -d "$H" ]] || H=/home/psxita

HDD=/ps4hdd/system/boot
STAMP=/run/ps4-desktop-boot-sound.done
LOG=/tmp/ps4-desktop-boot-sound.log
VOL="${PS4_DESKTOP_BOOT_SOUND_VOL:-72}"

log() { echo "desktop-boot-sound: $*" >>"$LOG" 2>/dev/null || true; }

boot_id() {
  tr -d '\n' </proc/sys/kernel/random/boot_id 2>/dev/null || echo "unknown"
}

already_played() {
  [[ -f "$STAMP" ]] || return 1
  grep -qF "$(boot_id)" "$STAMP" 2>/dev/null
}

mark_played() {
  mkdir -p /run 2>/dev/null || true
  printf '%s\n' "$(boot_id)" >"$STAMP" 2>/dev/null || true
}

resolve_sound() {
  local f
  for f in \
    /usr/share/ps4-linux/sounds/ps4-desktop-boot.mp3 \
    /usr/local/share/ps4-linux-pro/sounds/ps4-desktop-boot.mp3 \
    "$HDD/ps4-desktop-boot.mp3" \
    /data/linux/boot/ps4-desktop-boot.mp3; do
    [[ -s "$f" ]] || continue
    echo "$f"
    return 0
  done
  return 1
}

play_file() {
  local snd=$1
  export DISPLAY="${DISPLAY:-:0}"
  if [[ -z "${XDG_RUNTIME_DIR:-}" ]]; then
    export XDG_RUNTIME_DIR="/run/user/$UID_U"
  fi
  if [[ -z "${XAUTHORITY:-}" ]]; then
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e "$a" ]] || continue
      export XAUTHORITY=$a
      break
    done
  fi
  if command -v mpv >/dev/null 2>&1; then
    mpv --no-video --really-quiet --no-terminal --volume="$VOL" -- "$snd" \
      >>"$LOG" 2>&1 &
    disown $! 2>/dev/null || true
    return 0
  fi
  if command -v ffplay >/dev/null 2>&1; then
    ffplay -nodisp -autoexit -loglevel quiet -volume "$VOL" -i "$snd" \
      >>"$LOG" 2>&1 &
    disown $! 2>/dev/null || true
    return 0
  fi
  if command -v mpg123 >/dev/null 2>&1; then
    mpg123 -q -o pulse "$snd" >>"$LOG" 2>&1 &
    disown $! 2>/dev/null || true
    return 0
  fi
  log "no player (mpv/ffplay/mpg123)"
  return 1
}

do_once() {
  if [[ -f "$HDD/ps4-no-desktop-boot-sound" ]] \
    || [[ -f /data/linux/boot/ps4-no-desktop-boot-sound ]]; then
    log "opt-out stamp — skip"
    return 0
  fi
  if already_played; then
    log "already played this boot"
    return 0
  fi
  local snd
  snd=$(resolve_sound) || { log "no sound file"; return 0; }
  # Reserve stamp before play so parallel callers do not double-fire.
  mark_played
  log "play $snd vol=$VOL"
  if [[ "$(id -u)" -eq 0 ]]; then
    local auth=
    for a in "$H/.Xauthority" /tmp/serverauth.*; do
      [[ -e "$a" ]] || continue
      auth=$a
      break
    done
    runuser -u "$U" -- env -u SUDO_USER \
      DISPLAY="${DISPLAY:-:0}" \
      XDG_RUNTIME_DIR="/run/user/$UID_U" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
      HOME="$H" USER="$U" LOGNAME="$U" \
      ${auth:+XAUTHORITY="$auth"} \
      /usr/local/sbin/ps4-desktop-boot-sound.sh play-inner "$snd" || true
  else
    play_file "$snd" || true
  fi
}

case "$MODE" in
  play-inner)
    play_file "${2:?}" || exit 1
    exit 0
    ;;
  once) do_once ;;
  test)
    snd=$(resolve_sound) || { echo "no sound"; exit 1; }
    mark_played
    VOL=100 play_file "$snd"
    ;;
  status)
    echo "stamp=$STAMP boot_id=$(boot_id)"
    echo "played=$(already_played && echo yes || echo no)"
    resolve_sound || echo "sound=missing"
    ;;
  *)
    echo "usage: $0 once|test|status" >&2
    exit 2
    ;;
esac
exit 0