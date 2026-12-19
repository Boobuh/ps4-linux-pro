#!/usr/bin/env bash
# Cover the fresh X session with the boot animation for ~2s while jwm / Start /
# pcmanfm finish rendering. X11 overlay only — never paint fb0 while X owns DRM.
#
# Usage:
#   ps4-desktop-startup-splash.sh        # run in foreground (~2s then exit)
#   ps4-desktop-startup-splash.sh bg     # fork and return immediately
set -euo pipefail

SECS="${PS4_DESKTOP_STARTUP_SPLASH_SECS:-4}"
SPLASH_DIR="${PS4_BOOT_SPLASH_DIR:-/usr/share/ps4-linux/boot-splash}"
MODE="${1:-}"
# Per-uid log — never /tmp/... shared with root (Permission denied aborts set -e before mpv)
if [[ -n "${PS4_DESKTOP_STARTUP_SPLASH_LOG:-}" ]]; then
  LOG="$PS4_DESKTOP_STARTUP_SPLASH_LOG"
elif [[ -n "${XDG_RUNTIME_DIR:-}" && -d "${XDG_RUNTIME_DIR}" ]]; then
  LOG="$XDG_RUNTIME_DIR/ps4-desktop-startup-splash.log"
else
  LOG="/tmp/ps4-desktop-startup-splash-$(id -u).log"
fi

if [[ "${PS4_DESKTOP_STARTUP_SPLASH:-1}" == "0" ]]; then
  exit 0
fi
# Opt-out only for THIS cover (do NOT honor ps4-no-boot-anim / boot-display=logs —
# those kill the initramfs fb splash; desktop-pre always stamps no-boot-anim).
if [[ -f /ps4hdd/system/boot/ps4-no-desktop-startup-splash ]] \
  || [[ -f /data/linux/boot/ps4-no-desktop-startup-splash ]]; then
  exit 0
fi

export DISPLAY="${DISPLAY:-:0}"
export XAUTHORITY="${XAUTHORITY:-/home/psxita/.Xauthority}"
export HOME="${HOME:-/home/psxita}"

slog() { printf '%s\n' "$*" >>"$LOG" 2>/dev/null || true; }

play_boot_sound_once() {
  [[ -x /usr/local/sbin/ps4-desktop-boot-sound.sh ]] || return 0
  /usr/local/sbin/ps4-desktop-boot-sound.sh once >>"$LOG" 2>&1 &
}

if [[ "$MODE" == "bg" ]]; then
  # Always fork; never fail the parent launch if the log path is unwritable.
  set +e
  nohup /bin/bash "$0" run >>"$LOG" 2>&1 &
  _pid=$!
  if ! kill -0 "$_pid" 2>/dev/null; then
    nohup /bin/bash "$0" run >/dev/null 2>&1 &
    _pid=$!
  fi
  set -e
  if [[ -n "${XDG_RUNTIME_DIR:-}" && -d "${XDG_RUNTIME_DIR}" ]]; then
    echo "$_pid" >"$XDG_RUNTIME_DIR/ps4-desktop-startup-splash.pid" 2>/dev/null || true
  else
    echo "$_pid" >"/tmp/ps4-desktop-startup-splash-$(id -u).pid" 2>/dev/null || true
  fi
  exit 0
fi

slog "startup-splash: begin $(date -Is 2>/dev/null || date) secs=$SECS display=$DISPLAY log=$LOG"

# Wait briefly for the X socket (caller usually already has it)
for _i in 1 2 3 4 5 6 7 8 9 10; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.1
done
[[ -S /tmp/.X11-unix/X0 ]] || {
  slog "startup-splash: no X0 — skip"
  exit 0
}

pick_media() {
  local c
  for c in \
    "$SPLASH_DIR/ps4-arch-boot-splash-1080p.gif" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-1080p.gif" \
    "/home/psxita/dev/ps4-linux-pro/assets/boot-splash/ps4-arch-boot-splash-1080p.gif" \
    "$SPLASH_DIR/ps4-arch-boot-splash.gif" \
    "/home/psxita/dev/ps4-linux-pro/assets/boot-splash/ps4-arch-boot-splash.gif" \
    "$SPLASH_DIR/ps4-arch-boot-splash-1080p.png" \
    "$SPLASH_DIR/ps4-arch-boot-splash.png" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash-1080p.png" \
    "/ps4hdd/system/boot/ps4-arch-boot-splash.png"
  do
    [[ -r "$c" ]] || continue
    echo "$c"
    return 0
  done
  return 1
}

MEDIA=
MEDIA=$(pick_media) || {
  slog "startup-splash: no splash media — skip"
  play_boot_sound_once
  exit 0
}
slog "startup-splash: media=$MEDIA"

PID=""
START_TS=$SECONDS

cleanup() {
  if [[ -n "${PID:-}" ]] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null || true
    sleep 0.05
    kill -9 "$PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

run_mpv() {
  command -v mpv >/dev/null 2>&1 || return 1
  # Fullscreen + ontop covers jwm tray/Start while they map underneath.
  # vo=x11: stay in the X session (do not grab DRM/fb0).
  mpv --no-config --fullscreen --ontop --no-border --really-quiet \
    --no-audio --no-input-default-bindings --input-vo-keyboard=no \
    --osc=no --cursor-autohide=always --keep-open=no \
    --loop-file=inf \
    --vo=x11 \
    "$MEDIA" >>"$LOG" 2>&1 &
  PID=$!
  return 0
}

run_tk() {
  command -v python3 >/dev/null 2>&1 || return 1
  SECS="$SECS" MEDIA="$MEDIA" python3 - >>"$LOG" 2>&1 <<'PY' &
import os, sys, time
secs = float(os.environ.get("SECS", "2"))
media = os.environ["MEDIA"]
try:
    from PIL import Image, ImageTk
    import tkinter as tk
except Exception as e:
    print("tk fallback import fail:", e, file=sys.stderr)
    sys.exit(1)

root = tk.Tk()
root.attributes("-fullscreen", True)
root.attributes("-topmost", True)
root.configure(background="#0070D1")
root.overrideredirect(True)
label = tk.Label(root, background="#0070D1")
label.pack(fill="both", expand=True)

frames = []
delays = []
try:
    im = Image.open(media)
    w = root.winfo_screenwidth()
    h = root.winfo_screenheight()
    idx = 0
    while True:
        try:
            im.seek(idx)
        except EOFError:
            break
        fr = im.convert("RGB").resize((w, h), Image.LANCZOS)
        frames.append(ImageTk.PhotoImage(fr))
        delays.append(max(im.info.get("duration", 80), 40))
        idx += 1
        if idx > 64:
            break
except Exception as e:
    print("frame load fail:", e, file=sys.stderr)
    sys.exit(1)

if not frames:
    sys.exit(1)

state = {"i": 0, "t0": time.monotonic()}

def tick():
    if time.monotonic() - state["t0"] >= secs:
        root.destroy()
        return
    i = state["i"] % len(frames)
    label.configure(image=frames[i])
    state["i"] = i + 1
    root.after(delays[i] if i < len(delays) else 80, tick)

root.after(0, tick)
root.mainloop()
PY
  PID=$!
  return 0
}

if ! run_mpv; then
  slog "startup-splash: mpv unavailable — tk fallback"
  run_tk || {
    slog "startup-splash: no player — skip"
    exit 0
  }
fi
# Arm after player is up — fb spinner stops only when X can cover HDMI.
touch /run/ps4-desktop-startup-splash-armed 2>/dev/null || true

# Hold cover for SECS (raise periodically so jwm/tray cannot steal focus mid-map).
# After minimum time, keep splash until EN/UA is embedded so the tray is not shown
# shortcuts-only (NEVER-AGAIN 2026-12-18).
while true; do
  elapsed=$((SECONDS - START_TS))
  if (( elapsed >= SECS )); then
    if [[ "${PS4_SPLASH_WAIT_LANGUAGE:-1}" == "1" ]] \
      && [[ -x /usr/local/sbin/ps4-tray-order-lock.sh ]]; then
      if /usr/local/sbin/ps4-tray-order-lock.sh language-wait 3 2>/dev/null \
        | grep -q 'language=kb-tray-embedded'; then
        slog "startup-splash: language embedded — uncover desktop"
        break
      fi
      if (( elapsed < SECS + 8 )); then
        sleep 0.25
        continue
      fi
      slog "startup-splash: language wait timeout — uncover anyway"
    fi
    break
  fi
  if ! kill -0 "$PID" 2>/dev/null; then
    # Player died early — keep black/blue cover? Better to stop and show desktop.
    slog "startup-splash: player exited early at ${elapsed}s"
    break
  fi
  if command -v xdotool >/dev/null 2>&1; then
    xdotool search --classname mpv windowraise %@ >/dev/null 2>&1 || true
    xdotool search --name mpv windowraise %@ >/dev/null 2>&1 || true
  fi
  sleep 0.2
done

cleanup
trap - EXIT
rm -f /run/ps4-desktop-startup-splash-armed 2>/dev/null || true
touch /run/ps4-boot-success 2>/dev/null || true
if [[ -x /usr/local/sbin/ps4-boot-splash.sh ]]; then
  /usr/local/sbin/ps4-boot-splash.sh stop-ok >/dev/null 2>&1 || true
fi
rm -f /run/ps4-anim-product-active 2>/dev/null || true
slog "startup-splash: done after $((SECONDS - START_TS))s"
play_boot_sound_once
exit 0
