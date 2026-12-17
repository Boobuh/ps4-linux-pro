#!/usr/bin/env bash
# Wi-Fi tray GUI: scan SSIDs → pick → connect (zenity + nmcli).
# Tray Wi-Fi icon must NOT open generic nm-connection-editor (Ethernet/Bridge list).
set -euo pipefail
export DISPLAY="${DISPLAY:-:0}"
uid=$(id -u)
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$uid}"
[[ -z "${XAUTHORITY:-}" ]] && for a in "$HOME/.Xauthority" /tmp/serverauth.*; do
  [[ -e $a ]] && export XAUTHORITY=$a && break
done
[[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S /run/user/$uid/bus ]] && \
  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus

if ! command -v nmcli >/dev/null 2>&1; then
  zenity --error --text="NetworkManager (nmcli) not available" 2>/dev/null || true
  exit 1
fi
if ! command -v zenity >/dev/null 2>&1; then
  exec xterm -T "Wi-Fi" -e nmtui-connect
fi

exec python3 - <<'PY'
import os, re, subprocess, sys

def run(cmd, timeout=60):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)

def zenity(args):
    r = run(["zenity", *args], timeout=600)
    return r.returncode, (r.stdout or "").strip(), (r.stderr or "").strip()

# Radio on — never touches Ethernet
run(["nmcli", "radio", "wifi", "on"])
run(["nmcli", "device", "wifi", "rescan"])
import time; time.sleep(1.0)

r = run(["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list"])
best = {}
for line in (r.stdout or "").splitlines():
    parts = line.split(":")
    if len(parts) < 4:
        continue
    in_use, ssid, signal, sec = parts[0], parts[1], parts[2], ":".join(parts[3:])
    if not ssid:
        continue
    try:
        sig = int(signal)
    except ValueError:
        sig = 0
    prev = best.get(ssid)
    if prev is None or sig > prev[0]:
        best[ssid] = (sig, sec, in_use == "*")

if not best:
    zenity(["--warning", "--title=Wi-Fi", "--text=No wireless networks found.\nCheck that mlan0 is up."])
    sys.exit(1)

rows = sorted(best.items(), key=lambda kv: (-kv[1][0], kv[0].lower()))
args = [
    "--list",
    "--title=Wi-Fi networks",
    "--text=Select a wireless network:",
    "--width=520",
    "--height=440",
    "--column=Network",
    "--column=Signal",
    "--column=Security",
    "--print-column=1",
]
for ssid, (sig, sec, used) in rows:
    mark = "● " if used else ""
    args.extend([ssid, f"{mark}{sig}%", sec or "Open"])

code, choice, _ = zenity(args)
if code != 0 or not choice:
    sys.exit(0)

sig, sec, used = best[choice]
if used:
    zenity(["--info", "--title=Wi-Fi", f"--text=Already connected to:\n{choice}"])
    sys.exit(0)

password = ""
if sec and sec not in ("--", "", "Open"):
    code, password, _ = zenity([
        "--password",
        "--title=Wi-Fi password",
        f"--text=Password for {choice}:",
    ])
    if code != 0 or not password:
        sys.exit(0)

cmd = ["nmcli", "device", "wifi", "connect", choice]
if password:
    cmd.extend(["password", password])
# Prefer wifi iface if present
dev = run(["nmcli", "-t", "-f", "DEVICE,TYPE", "device", "status"])
for line in (dev.stdout or "").splitlines():
    d, t = (line.split(":") + [""])[:2]
    if t == "wifi" and d and not d.startswith("p2p-"):
        cmd.extend(["ifname", d])
        break

r = run(cmd, timeout=90)
if r.returncode == 0:
    zenity(["--info", "--title=Wi-Fi", f"--text=Connected to:\n{choice}"])
    sys.exit(0)

err = (r.stderr or r.stdout or "unknown error").strip()
zenity(["--error", "--title=Wi-Fi", f"--text=Failed to connect to {choice}:\n{err}"])
sys.exit(1)
PY
