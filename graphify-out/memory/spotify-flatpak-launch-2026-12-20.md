# Spotify Flatpak launch — graphify memory (2026-12-20)

## Symptom

Desktop Spotify click, 3+ minutes, nothing. No `spotify` process.

## Cause

`harden-psxitarch-stability-ps4.sh` (via restore `base`) rewrote `/usr/local/bin/ps4-run-heavy` with `systemd-run … OOMScoreAdjust=800`. systemd: `Unknown assignment: OOMScoreAdjust=800`. `exec` → no fallback.

## Fix

- `ps4-run-heavy.sh`: no OOMScoreAdjust; fallback nice/ionice; never exec systemd-run
- harden: `install` repo `ps4-run-heavy.sh`
- `~/.local/bin/spotify`: direct `flatpak run --user com.spotify.Client`; raise if already up
- Gate: `scripts/check-run-heavy-no-oomscore.sh`

## HDMI proof

2026-12-20 01:43 Lightshot: Spotify window + Log in / QR. Cold map ~21 s; warm click &lt;1 s. 5 s cold is not realistic.

## Seeds

`install-spotify-native-ps4.sh`, `ps4-run-heavy.sh`, `harden-psxitarch-stability-ps4.sh`, `sync-spotify-auth-from-mac.sh`

Docs: `docs/PS4-SPOTIFY.md`
