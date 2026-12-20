# PS4 desktop restore — downloads on the console

After a fresh `Arch.img` extract, reinstall the golden desktop from **Arch SSH** (not Mac scp for large files).

## One command

```bash
sudo bash /home/psxita/ps4-restore/linux-postinstall/ps4-restore-desktop-all-ps4.sh
tail -f /tmp/ps4-restore-desktop-all.log
```

Phases: `store` (Arch Software only), `base`, `downloads`, `apps`, `ui`, or `all`.

Log stamp: `/tmp/ps4-restore-desktop-all.stamp`.

## Application market — Software (Arch apps)

| What | How |
|------|-----|
| Packages | `gnome-software`, `packagekit`, `archlinux-appstream-data` |
| Script | `enable-arch-software-store-ps4.sh` |
| Shortcut | Desktop **Software (Arch apps)** + Start → `ps4-arch-software` wrapper (fixes `.desktop` `$(id -u)` not expanding) |
| Mirrors | Frozen `archive.archlinux.org/repos/2021/09/07` only |

## Per-app recipes (what worked on hardware)

| Desktop item | Install path |
|--------------|--------------|
| **Software (Arch apps)** | `enable-arch-software-store-ps4.sh` |
| **Chrome** | `install-lowmem-chrome-desktop-shortcuts-ps4.sh` → `ps4-chrome-lowmem` |
| **Firefox** | pacman `firefox` + desktop shortcut (same script) |
| **Cursor** | `install-cursor-arch.sh` + `/usr/local/bin/ps4-cursor` (`--classic`) |
| **Discord** | Pin **0.0.45** tarball + `install-discord-0.0.45-ps4.sh` + `ps4-run-heavy 2560M` |
| **Spotify** | Flatpak `com.spotify.Client` via `install-spotify-native-ps4.sh` — **not** `ps4-run-heavy`. See [`PS4-SPOTIFY.md`](PS4-SPOTIFY.md) (2026-12-20: OOMScoreAdjust no-op; cold ~21 s) |
| **VLC** | pacman `vlc` |
| **Steam** | pacman `steam` (already in base image) |
| **Docker Desktop** | `install-docker-ps4.sh` + timer (not on boot path) |
| **Battle.net** | Wine `wine-11.23-staging-amd64` + `install-battlenet-wine-ps4.sh` |
| **WoW Forever** | `enable-wow-forever-ps4.sh` + `wow-forever-launch-ps4.sh` |
| **CurseForge** | AppImage download + `install-curseforge-ps4.sh` |
| **DBeaver** | `pacman -S dbeaver-community` (archive) |
| **Task Manager** | `enable-task-manager-ps4.sh` |
| **Sudo Terminal** | `enable-sudo-terminal-ps4.sh` |
| **My PS4 Pro** | `enable-my-ps4-pro-desktop-ps4.sh` |
| **Disk space** | `ps4-disk-space.desktop` |
| Start / tray / wallpaper | `restore-jwm-safe-default-ps4.sh` + HDD golden `desktop-ui/` |

WoW / Battle.net / Mesa closest UI state: [`WOW-FOREVER-PS4-OPT.md`](WOW-FOREVER-PS4-OPT.md), [`PS4-BOOT-STATE.md`](PS4-BOOT-STATE.md).

## Deploy scripts from Mac (small bundle only)

```bash
cd /Users/Shared/dev/ps4-linux-pro
tar -C scripts -czf /tmp/ps4-linux-postinstall.tgz linux-postinstall
scp -i ~/.ssh/ps4_linux_ed25519 /tmp/ps4-linux-postinstall.tgz psxita@10.0.1.7:/tmp/
ssh psxita@10.0.1.7 'mkdir -p ~/ps4-restore && tar -C ~/ps4-restore -xzf /tmp/ps4-linux-postinstall.tgz'
```

Then run `ps4-restore-desktop-all-ps4.sh` on the console.