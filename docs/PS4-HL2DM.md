# PS4 — Half-Life 2: Deathmatch (and other 2024+ Source games)

**Proven 2026-12-22 on HDMI (user confirmed "works perfectly"):** HL2DM (Steam app 320) runs on the PS4
GPU through host OpenGL (`radeonsi_dri.so`, AMD LIVERPOOL), ~520 MB RSS.

## Why Steam's Play button fails

| Symptom | Cause |
|---------|-------|
| Game process starts, no window, segfault after ~2 min (`hl2mp.sh: line 121 … Segmentation fault`) | Steam runs 2024+ Source games inside the **sniper pressure-vessel container**; it does not get the PS4 GPU driver → `llvmpipe` software threads |
| (Even with a GPU) | The 2024 update renders through **DXVK → Vulkan** (`bin/linux64/libdxvk_d3d9.so`); stock Vulkan on this GPU hangs (see WoW notes), only our patched sidecar RADV is safe |
| `./hl2mp.sh` outside Steam: `FATAL: … not launched within the Steam for Linux sniper runtime` | The script only checks `/etc/os-release` `VERSION_CODENAME=sniper` |

## Fix (permanent, reusable)

`scripts/linux-postinstall/source-game-launch-ps4.sh` → `/usr/local/bin/source-game-launch-ps4`:

1. Starts Steam with `-silent` if it is not running, waits for `steamwebhelper` (SteamAPI login).
2. Runs the game binary **directly on the host** with `LD_LIBRARY_PATH=<game>/bin/linux64`,
   `SteamAppId/SteamGameId=<appid>`, `-game <mod> -steam -gl -novid`.
   - `-gl` = ToGL (`libtogl.so`) → host radeonsi OpenGL (same driver as the desktop).
   - All libs resolve on the host; the game needs GLIBC 2.29 (host 2.33).
3. Single instance: a second click raises the running game.

Install: `sudo bash scripts/linux-postinstall/install-hl2dm-ps4.sh` (desktop icon + app menu entry).
Log: `/tmp/source-game-320.log`.

Other Source games: `source-game-launch-ps4 <appid> "<steamapps/common folder>" <mod>`
(e.g. TF2 `440 "Team Fortress 2" tf`) — same container/DXVK problem, untested here.

## Do not

- Use Steam's **Play** for these games on the PS4 (container → llvmpipe → crash).
- Force DXVK/Vulkan (`-vulkan`) with stock Mesa — GPU hang risk.
