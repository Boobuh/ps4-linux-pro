# Remote control PS4 Linux from Mac

Two modes:

| Mode | When | Tool |
|------|------|------|
| **GoldHEN FTP** | PS4 OS, port 2121 | `ps4-linux-console-cycle`, `ps4-linux-sync` |
| **SSH** | Arch Linux desktop, port 22 | `ps4-linux-remote` |

Arch has **no** GoldHEN FTP. Full control from the Mac means **SSH keys**, not passwords.

**Image login (hippie68 psxitarch):** desktop user **`psxita`** / **`changeit`** (for `sudo` in a local terminal). That password works for `ssh psxita@10.0.1.7`, but **`root` SSH password is normally disabled** — use the one-time bootstrap below for passwordless `root@` from the Mac.

**Homebrew:** not required. If you see `command not found: brew`, ignore it or run `source scripts/macos-brew-path.sh` only when Homebrew is installed. One-time Mac deps: `scripts/macos-ps4-dev-deps.sh` (Pillow via `pip`, plus built-in `ssh`/`expect`).

## One-time bootstrap (5 minutes)

```bash
cd /Users/Shared/dev/ps4-linux-pro
swift tools/ps4-linux-remote.swift setup
```

Terminal A:

```bash
swift tools/ps4-linux-remote.swift serve
```

On **PS4 Linux** (Terminal):

```bash
curl -fsSL "http://10.0.1.13:8766/enable-mac-control.sh" | sudo bash -s -- "http://10.0.1.13:8766/ps4-linux.pub"
```

(Use your Mac IP from `setup` output — often `10.0.1.13`.)

Terminal B (Mac):

```bash
swift tools/ps4-linux-remote.swift exec --host 10.0.1.7 -- uname -a
swift tools/ps4-linux-remote.swift exec --host 10.0.1.7 -- pacman -Syu
```

Key file: `~/.ssh/ps4_linux_ed25519`

## Daily commands

```bash
swift tools/ps4-linux-remote.swift probe --host 10.0.1.7
swift tools/ps4-linux-remote.swift exec --host 10.0.1.7 -- systemctl status sshd
swift tools/ps4-linux-remote.swift push --host 10.0.1.7 ./foo.txt /tmp/foo.txt
swift tools/ps4-linux-remote.swift pull --host 10.0.1.7 /etc/hostname ./hostname
swift tools/ps4-linux-remote.swift screenshot --host 10.0.1.7 tmp/ps4-hdmi-screenshot.png
```

`screenshot` prefers Lightshot/X11 PNG on the console (fb0 alone is often black on amdgpudrmfb). Use this to verify desktop changes without guessing.

**HDMI no-signal / black TV (Arch up, SSH works):** auto-find host + 720p→1080p bounce (no cable unplug):

```bash
bash scripts/macos-ps4-hdmi-mode-bounce.sh          # timestamped discovery + full bounce log
bash scripts/macos-ps4-hdmi-mode-bounce.sh -v       # + SSH error detail
bash scripts/macos-ps4-hdmi-mode-bounce.sh --host 10.0.1.11
```

Uses **`~/.ssh/ps4_linux_ed25519`** when the console has your pubkey; otherwise **`expect`** + default **`psxita` / `changeit`** (`PS4_SSH_PASS`). No interactive password prompt.

## Live desktop stream (x11vnc → macOS Screen Sharing)

Watch + control Arch `:0` from the Mac. **Enabled on every boot** (`ps4-x11vnc.service`, waits for X). Stream uses `-noshm` (Baikal X rejects MIT-SHM). If the HDD stamp says OK but the package/unit is missing after a root refresh, polish clears the stamp and reinstalls.

```bash
# Install / re-enable on console (also run from desktop-pre once):
sudo bash /path/to/enable-x11vnc-ps4.sh

# Status:
systemctl status ps4-x11vnc.service
sudo ps4-x11vnc-stream.sh status
```

**Connect from Mac (no SSH tunnel needed):** Screen Sharing → **`vnc://10.0.1.7:5900`** (or your PS4 LAN IP).  
Password: **`ps4linux`** (`PS4_VNC_PASSWORD` to override).

Over SSH (works in localhost-only mode `PS4_VNC_LOCALHOST=1` too):

```bash
bash scripts/macos-ps4-vnc-tunnel.sh            # ensures x11vnc, tunnels 127.0.0.1:5900, checks RFB, opens Screen Sharing
bash scripts/macos-ps4-vnc-tunnel.sh --status
bash scripts/macos-ps4-vnc-tunnel.sh --stop
```

Screen Sharing "Не вдалося з'єднатися з «127.0.0.1»" means no local tunnel — run the script.
If the Mac's own Screen Sharing holds 5900, the script picks 5901+ and opens that URL.

Fallback watch-only clip (heavier CPU):

```bash
bash scripts/macos-ps4-ffmpeg-preview.sh --host 10.0.1.7 --secs 8
```

Expect modest FPS on Jaguar — fine for UI checks, not silky gaming. Home-LAN only; password is weak by design for lab use.

## On PS4 OS (optional)

Upload pubkey + bootstrap script while GoldHEN FTP is up (before booting Linux):

```bash
swift tools/ps4-linux-remote.swift upload-bootstrap --host 10.0.1.7
```

Files land on `/data/linux/boot/` for reference.

## Ubuntu look (after SSH works)

```bash
swift tools/ps4-linux-remote.swift push --host 10.0.1.7 \
  scripts/linux-postinstall/ubuntu-look-arch.sh /tmp/ubuntu-look-arch.sh
swift tools/ps4-linux-remote.swift exec --host 10.0.1.7 -- bash /tmp/ubuntu-look-arch.sh
```

Or pipe via serve + `exec` curl from Linux — see `PS4-LINUX-UBUNTU-DESKTOP-LOOK.md`.