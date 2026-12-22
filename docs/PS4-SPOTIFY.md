# PS4 Spotify — snap --devmode logs in and plays (Baikal)

**Proven 2026-12-22 14:21** on the TV: snap Spotify **1.2.95.453** (`--devmode`), QR login → library,
playlists and playback. The Flatpak build of the same version never got past the login page (below).

## What actually works

| Piece | Value |
|--------|--------|
| Client | snap **`spotify`** installed with **`--devmode`** (`/var/lib/snapd/snap/bin/spotify`) |
| Install (one command) | `sudo bash scripts/linux-postinstall/install-spotify-snap-ps4.sh [--keep-flatpak] [user]` |
| Network fix (called by install) | `fix-spotify-login-ps4.sh` — IPv6 off, IPv4 first in `gai.conf`, `spotify:` handler |
| Desktop | `~/Desktop/Spotify.desktop` + menu `~/.local/share/applications/spotify.desktop` → `~/.local/bin/spotify` |
| Launcher | raises the open window; no second start while launching; clears stale `Singleton*` |
| Profile | `~/snap/spotify/common/.cache/spotify/` |
| Log | `/tmp/ps4-spotify-launch.log` |
| Full restore | `ps4-restore-desktop-all-ps4.sh` runs the snap installer first, Flatpak/VLC as fallback |

Why each piece:

* **`--devmode`** — a strict snap dies in snap-confine with `cannot attach cgroup program: Operation not
  permitted` (the PS4 5.4 kernel refuses the device-cgroup BPF program). Devmode skips that step.
  That error is why "snap Spotify will not open" earlier; installing it again changes nothing.
* **Not Flatpak** — `com.spotify.Client` 1.2.95 and 1.2.89 both log `Login succeeded: method: qr_login`, then stall
  after `DeviceCapabilityMap::fetchCapabilities` and the UI stays on the login page (sections below).
  The installer removes it (`--keep-flatpak` to keep). Same Spotify build in the snap does not stall.
* **IPv6 off** — upstream IPv6 is dead here; without it the window stays black with "…".
* snapd is a local AUR build (`snapd 2.78`); `/snap` does not exist on Arch — the path is `/var/lib/snapd/snap`.
  Devmode snaps still auto-refresh (`snap refresh --time`).

## Now vs before — what makes it work, what we got wrong (2026-12-22)

| | Before (Flatpak, never logged in) | Now (snap, logs in) |
|---|---|---|
| Package | Flatpak `com.spotify.Client` 1.2.95, later downgraded to 1.2.89 | snap `spotify` 1.2.95.453, `--devmode` |
| Spotify build | same 1.2.95 binary | same 1.2.95 binary — **the build was never the problem** |
| Runtime / libs | Flatpak runtime `org.freedesktop.Platform 25.08`, bwrap sandbox, `/dev/dri` hidden, `--disable-gpu` | snap `core24` + `gnome-46-2404`, devmode (no device cgroup, no seccomp kill), GPU flags left default |
| Login result | core: `Login succeeded: method: qr_login` → stall at `DeviceCapabilityMap::fetchCapabilities`, UI stuck on login page | QR scan → library, playlists, playback within seconds |
| Network | IPv6 off + IPv4 first (needed, but not sufficient) | same fix, kept |
| Link handler | `spotify:` → chromium, then → `com.spotify.Client.desktop` | `spotify:` → `spotify.desktop` (our launcher) |

**What makes it work:** the Spotify client running in the snap's environment instead of the Flatpak sandbox,
with `--devmode` so snap-confine can start on the 5.4 kernel, plus the dead-IPv6 fix.
Exactly which Flatpak difference causes the stall (runtime 25.08 libs, bwrap namespace, `--nodevice=dri` /
`--disable-gpu`, portal) is **not isolated** — the snap simply does not hit it. Don't spend more time there.

**What we did wrong before:**

1. Kept debugging the Flatpak for ~a day (network, keyring, QUIC, profile, version) when the cheap test —
   the same build in a different package — would have answered it in 5 minutes.
2. Concluded "snap does not work here" from the first failed start and blamed AppArmor / Mesa. The real error
   (`cannot attach cgroup program: Operation not permitted`) was only seen on 2026-12-22, and `--devmode` fixes it.
3. Wrote "QR login WORKS" in the docs from a painted QR screen — a painted login page is not a login.
4. Assumed the login itself failed. It never did: the server side said `Login succeeded` every time; the client
   stalled **after** login.

**Clearly does NOT work on this console (don't retry):**

| Thing | Result |
|---|---|
| Flatpak `com.spotify.Client` 1.2.95 / 1.2.89, QR / phone / Facebook / browser login | logs in, then stalls; UI never leaves login page |
| Strict snap (`snap install spotify` without `--devmode`) | never opens: `cannot attach cgroup program` |
| Current `.deb` on the host | glibc 2.33 too old |
| Chromium web wrapper (open.spotify.com) | not the desktop client; was replaced |
| `--disable-quic`, fresh profile, keyring reset, Flatpak downgrade | no change to the Flatpak stall |
| Blocking UDP 443 system-wide | impossible: kernel has no netfilter (`ip_tables` missing) |
| Copying Mac auth (`sync-spotify-auth-from-mac.sh`) | `autologin.*` rejected on every start |
| Wrapping the launcher in `ps4-run-heavy` | silent no-op (`OOMScoreAdjust` rejected) |

Old Flatpak notes (kept for history) follow.

| Piece (Flatpak, legacy) | Value |
|--------|--------|
| Install | `sudo bash scripts/linux-postinstall/install-spotify-native-ps4.sh` |
| Auth copy | `bash scripts/linux-postinstall/sync-spotify-auth-from-mac.sh [host]` |
| Gate | `bash scripts/check-run-heavy-no-oomscore.sh` |

## Why the icon did nothing (NEVER-AGAIN 2026-12-20)

Desktop click ran `ps4-run-heavy`, which did:

```text
systemd-run --user --scope … -p OOMScoreAdjust=800
```

This systemd rejects that property:

```text
Unknown assignment: OOMScoreAdjust=800
```

`exec systemd-run` meant **no fallback** → click, no process, no window.  
`ps4-restore-desktop-all-ps4.sh base` runs `harden-psxitarch-stability-ps4.sh`, which **used to rewrite** `/usr/local/bin/ps4-run-heavy` with that broken snippet.

**Fix forever:**

1. `ps4-run-heavy.sh` — **never** `OOMScoreAdjust` on `systemd-run`. If scope fails, fall back to `nice`/`ionice` (do **not** `exec systemd-run`).
2. `harden-psxitarch-stability-ps4.sh` — **install** `ps4-run-heavy.sh` from the repo; do **not** heredoc the old wrapper.
3. Spotify launcher — **do not** wrap `ps4-run-heavy`. Direct `flatpak run --user com.spotify.Client`. No `nice -n 10` / `ionice -c3` (those delay first paint). Raise an existing Spotify window if already running.

## Repair (console)

```bash
sudo install -m755 /path/to/ps4-run-heavy.sh /usr/local/bin/ps4-run-heavy
sudo bash /path/to/install-spotify-native-ps4.sh
# must NOT print OOMScoreAdjust:
grep OOMScore /usr/local/bin/ps4-run-heavy && echo BROKEN
# must exec flatpak directly:
grep 'flatpak run' /home/psxita/.local/bin/spotify
```

If click still silent: `tail /tmp/ps4-spotify-launch.log` and `pgrep -a spotify`.

## Speed (honest)

| Action | Time (2026-12-20) |
|--------|-------------------|
| Cold click → window mapped | ~21 s |
| Window black, then login UI | a few more seconds (`KMS: DRM_IOCTL_MODE_CREATE_DUMB failed` in log is normal under Flatpak) |
| App already running, click again | &lt;1 s (launcher raises the window) |

**Fast path for the user:** open Spotify once and leave it running. Do not expect 5 s from a cold Flatpak/Electron start on PS4.

## Do not

- Put `OOMScoreAdjust=` on `systemd-run --user --scope` (unknown assignment → silent launch fail for Spotify, Discord, Battle.net, …).
- Wrap Spotify in `ps4-run-heavy 1536M`.
- Treat Chromium `--app=open.spotify.com` as the product client when Flatpak is installed.
- Claim 5 s cold start without a new hardware timing + Lightshot.

## Graphify / agent

Memory: `graphify-out/memory/spotify-flatpak-launch-2026-12-20.md`  
Seeds: `install-spotify-native-ps4.sh`, `ps4-run-heavy.sh`, `harden-psxitarch-stability-ps4.sh`

## Update 2026-12-20 — cold start 37 s → 2 s window, login UI ~12 s

Cause of the slow start: the Flatpak runtime's Mesa wants amdgpu DRM >= 3.54 (kernel 6.6+); this
console is 3.35, so Spotify spun on `KMS: DRM_IOCTL_MODE_CREATE_DUMB failed` / GPU-process restarts.

- `flatpak override --user --nodevice=dri com.spotify.Client` (sandbox no longer probes /dev/dri)
- launcher passes `--disable-gpu --disable-gpu-compositing` (CEF software path, no GPU process churn)
- both are applied by `install-spotify-native-ps4.sh`

Slow DNS (router 10.0.1.1 took 3-6 s for uncached names, incl. `dealer.spotify.com` which delivers the
QR-login confirmation): eth0 NetworkManager profile now uses `1.1.1.1 8.8.8.8 10.0.1.1`
(ignore-auto-dns, IPv6 DNS ignored — the router's IPv6 resolver is unreachable from the console).
Lookups: 3000-6000 ms → 20-50 ms. Wi-Fi profile not changed.

Also seen: `ps4-start-easter-egg.py` polls the X root every 25 ms and uses ~40% of one core all day.

## Login fix 2026-12-20 — "Redirecting to browser" did nothing / QR approved on phone, desktop never logs in

- **Root cause found:** xdg-desktop-portal 1.8 only loads its gtk backend when `XDG_CURRENT_DESKTOP` matches
  `UseIn=gnome`. Under JWM it is unset → portal had **no OpenURI / FileChooser** → Flatpak Spotify could not
  open the login browser tab (and any Flatpak "open link" silently failed).
- **Fix:** systemd user drop-ins `~/.config/systemd/user/xdg-desktop-portal{,-gtk}.service.d/ps4-jwm.conf`
  (`XDG_CURRENT_DESKTOP=GNOME`, `DISPLAY=:0`) — written by `install-spotify-native-ps4.sh`.
  Verified: Spotify **Log in** → Chromium opens `accounts.spotify.com/…utm_medium=desktop-linux` in 2 s.
- QR path: phone approval succeeded twice but the desktop never advanced (before the portal fix); not re-tested after.
- Launcher: `xdotool search --class spotify` returns a 10×10 helper first — pick the big window, `windowmap` it
  (Spotify hides to tray on close; no SNI host in this tray).
- Chromium from the 2021 snapshot: web player says "browser not supported" — irrelevant, only the accounts login page is used.
- Never `pkill -f xdg-desktop-portal…` from SSH: the pattern matches the SSH command line and kills the session.

## Blank white window + one-command repair over SSH (2026-12-20)

**Symptom:** Spotify window opens instantly but is all white.
**Cause:** on X Spotify sometimes "closes to tray"; JWM has no StatusNotifier host, so the window is
unreachable, and re-showing it from outside (`xdotool windowmap`, MPRIS `Raise`, a second
`flatpak run`) leaves CEF unpainted. Resize and `--disable-renderer-backgrounding` do not help.
**Fix (launcher `~/.local/bin/spotify`):** visible → raise; starting (<45 s, no window) → no-op;
running but hidden → `flatpak kill` + clean relaunch (~2–3 s to window).

From the Mac:

```bash
bash scripts/macos-ps4-spotify.sh            # push installer, portal/keyring check, clean restart, screenshot
bash scripts/macos-ps4-spotify.sh restart    # just a clean restart
bash scripts/macos-ps4-spotify.sh status
```

## QR login does not complete (2026-12-20, still open 2026-12-22 — see dead-IPv6 section)

Tested 3× (iPhone + iPad approve successfully; desktop stays on the QR panel).

| Check | Result |
|-------|--------|
| Clock / TLS | PS4 UTC matches Google `Date:` header; AP `104.199.65.9:4070` + spclient HTTPS connected |
| Login page (CDP `--remote-debugging-port=9222`) | `login.app.spotify.com` makes **no** network requests while the QR is shown — QR issue + approval poll are **native**, not in the page |
| Native main process (`strace -e connect`) | No new connections at approval time; QR stays identical within a run (regenerates per launch) |
| Keyring | Default collection exists (created 06:22); no Secret writes seen at approval |
| Stale creds | `prefs` had `autologin.*` copied from the Mac (rejected every start). Moved to `config/spotify.bak-qr-0642*`; QR still fails on a clean profile |
| Browser login | 06:19: Log in → portal OpenURI → Chromium opened `accounts.spotify.com` (works). Later runs: "Redirecting to browser" but **no OpenURI call**; host-side `gdbus … OpenURI` still opens Chromium. Spotify listens on `0.0.0.0:49123` for the OAuth callback |

Caveats: unprivileged `dbus-monitor` was blind (4 lines) — repeat with `sudo dbus-monitor --address unix:path=/run/user/1000/bus`.
`strace -f` on the main pid does not cover the CEF **network utility** process.

**Next idea (cleanest):** capture the OAuth URL (sudo dbus-monitor on OpenURI), `ssh -L 49123:127.0.0.1:49123`
from the Mac, open the URL in the Mac browser → the `127.0.0.1:49123` callback reaches the PS4 client.

## Snap Spotify — first attempt failed, devmode works (2026-12-22)

First try (strict snap) never opened. The real error is from snap-confine:
`cannot attach cgroup program: Operation not permitted` (not AppArmor, not Mesa). `snap install spotify --devmode`
starts and logs in — see the top of this page.

## Dead IPv6 = blank "…" window and logins that never complete (2026-12-22)

**Found:** the router advertises an IPv6 default route (RA via `eth0`/`mlan0`) but upstream IPv6 is dead:
`ping -6 2001:4860:4860::8888` 100 % loss, `curl -6` to google/spclient times out. DNS answers AAAA first,
so the client sat on `SYN-SENT [2a12:…]:… → [2a00:1450:…]:443` and the window stayed black with "…" forever.
Also `x-scheme-handler/spotify` defaulted to **chromium.desktop** (a `spotify:` callback looped in the browser).

**Fix:** `sudo bash scripts/linux-postinstall/fix-spotify-login-ps4.sh` →
`/etc/sysctl.d/98-ps4-no-ipv6.conf` (disable_ipv6), `/etc/gai.conf` IPv4 precedence,
`spotify:` → `com.spotify.Client.desktop`, stale `Singleton*` removed when no client runs.
Network-failsafe safe: no NetworkManager restart, IPv4 untouched (SSH stayed up).

**Result:** login screen (Log in + QR) paints in < 40 s after restart instead of never.
**QR login: NOT fixed yet (2026-12-22).** The native core logs `Login succeeded: method: qr_login`
(07:51 and 08:00, `--show-console`), but the window never leaves the login page. A CDP logger on
`login.app.spotify.com` (`--remote-debugging-port=9222`, websocket-client with `suppress_origin=True`)
saw **no** console message, exception or navigation at login time. The core's last line is
`DeviceCapabilityMap::fetchCapabilities Fetching from DeviceCapabilities`, then silence until the window is
closed; on restart `No auto-login details found`. Ruled out: IPv6 (off), keyring (unlocked, writes OK),
RAM (3 GB free, no OOM), renderer (alive), `xpui.spa` (intact), sandbox `faccessat2` (ENOSYS → fallback OK).
The **Log in** (browser) button does not call OpenURI (strace: no execve; no portal call), though `xdg-open`
from inside the sandbox opens Chromium fine.

Silent-exit gotcha: a launch that exits at once with rc 0 and no output = Chromium singleton
forwarded to an instance that is still starting (or a stale `SingletonLock -> psxitarch-4`, pid 4 exists in every sandbox).

### 2026-12-22 14:00 — socket recording at QR login

`ss -tunp` every 2 s: no SYN-SENT; at `Login succeeded` (13:57:50) a **UDP 443 (QUIC)** flow to
35.186.224.24 (spclient) opened and was gone within 4 s while `fetchCapabilities` never completed.
Kernel has no netfilter (`ip_tables` missing), so UDP 443 cannot be blocked system-wide; next test runs
Spotify with Chromium's `--disable-quic` (no UDP sockets afterwards). Result: still stalled (TCP only).
Downgrade to Flatpak 1.2.89: same stall. **Resolution:** snap `--devmode` (top of page).

## No sound from the snap (fixed 2026-12-22, verified by ear)

Symptom: Spotify shows the track playing and the position advances, but nothing on the TV or the
DualSense/DualShock speaker; `pactl list sink-inputs` has no Spotify stream.

**Root cause: PipeWire.** `spotify --show-console` logs `Using Pipewire` whenever
`$XDG_RUNTIME_DIR/pipewire-0` exists. Arch socket-activates a bare `pipewire` (`pipewire.socket`,
no wireplumber/media-session → no sinks), so Spotify renders audio into nothing. PulseAudio is the
real sound server here (HDMI sink + DualSense/DualShock null sinks).

Fix (launcher, `install-spotify-snap-ps4.sh`): `export PIPEWIRE_REMOTE=ps4-no-pipewire-use-pulse` before
`exec spotify`. Spotify then logs `Using PulseAudio` (libpulse 16.1 from the gnome-46-2404 platform snap)
and its stream lands on the default sink, i.e. the **selected output** (TV, DualSense, DualShock 4).
The snap's own menu entry (`spotify_spotify.desktop`) is hidden per user, since it bypasses the launcher.
Guarded by `scripts/check-golden-tray-bt-2026-12-22.sh`; launcher golden copy is
`/ps4hdd/system/boot/spotify-launcher` (boot heal manifest).

**Wrong theory (do not repeat):** a private ALSA config plus Ubuntu noble `libasound2-plugins` pulse
plugins (`ALSA_CONFIG_PATH`/`ALSA_PLUGIN_DIR`). Spotify never opened ALSA, so it changed nothing;
removed. Debug tip: `--show-console` prints the chosen driver; `strace` of openat/connect is quiet
because playback goes to PipeWire's socket.

Also seen the same day: PulseAudio had `dualsense_speaker` saved as default sink (left by a speaker test),
so it became default each time the pad connected. Reset with `pactl set-default-sink <hdmi sink>`; the
sound tray choice is otherwise respected.
