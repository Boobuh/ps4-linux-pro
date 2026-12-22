# CurseForge on PS4 Arch: native Linux app, WoW Forever addons in the Wine prefix

**Proven 2026-12-22:** native CurseForge 1.341.0 (AppImage, extracted; no Overwolf, no Wine) opens on JWM.
On first run it scanned the disk and found **WoW: Forever** inside the Battle.net Wine prefix:

```text
/home/psxita/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/   name "Forever", isValid true
```

CurseForge's game data knows the `_forever_` flavor and its `.toc` naming, so addons install straight into
`_forever_/Interface/AddOns`. Wine WoW reads them from there. No CurseForge inside Wine is needed.

| Piece | Path |
|---|---|
| Install | `bash scripts/linux-postinstall/install-curseforge-ps4.sh` (copies a staged AppImage from `~/Downloads`, or downloads one) |
| App | `~/Games/curseforge/CurseForge.AppImage` + extracted `squashfs-root/` (no FUSE needed) |
| Launcher | `~/.local/bin/curseforge`; Desktop → CurseForge (SwiftShader GL, `ps4-run-heavy 2560M`) |
| Game instance | `~/.config/CurseForge/agent/GameInstances/AddonGameInstance.json` |
| Log | `/tmp/curseforge.log` |

## "Boot loop": the Mods Agent kept restarting (fixed)

CurseForge starts a .NET helper, the **Mods Agent** (`Curse.Agent.Host`), and kills it unless it reports ready within
**30 s** (hard-coded `3e4` in `app.asar`). On this console the agent needs ~27 s cold, and more than 30 s while
Battle.net loads. Log: `Mods Agent startup failed: Timed out starting the Mods Agent process … elapsed: 30026ms`,
then a restart, sometimes several in a row.

- **Fix:** the installer patches the timeout to 90 s with a same-length byte patch (`"3e4"` → `"9e4"`).
  Electron accepted it: no asar integrity failure; tested start, agent up, WoW found.
- **Wrapper:** `Curse.Agent.Host` → `Curse.Agent.Host.real`. A small Python wrapper re-emits the "Server started at
  ws://…" line once the port answers, because soft-GL Electron starved the agent's stdout. It repeats the line for
  up to 2 min, so `/tmp/curseforge.log` shows it many times. Harmless.

## Self-update: no update loop

electron-updater overwrites `$APPIMAGE`, which the launcher exports as `~/Games/curseforge/CurseForge.AppImage`.
The launcher compares it with `squashfs-root/.ps4-extracted`. If the AppImage is newer, it runs
`~/Games/curseforge/ps4-install-curseforge.sh --refresh` before starting: extract next to the old tree and swap,
then re-apply both patches. Without this, an update would restart into the old extract and update again on every start.
Tested by touching the AppImage: one refresh (~30 s), then a normal start.

## Memory

CurseForge uses ~480 MB (Electron, SwiftShader + agent). With Battle.net open as well, the console swaps hard
(load ~18, first start 3–4 min). **Close CurseForge before pressing Play in WoW.**
Install or update addons first, then play.
