# Graph Report - ps4-linux-pro  (2026-12-23)

## Corpus Check
- 499 files · ~496,500 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 151 file(s) not represented in the graph (top: .mdc 42, (none) 23, .service 20)
- WARNING: 151 of 742 files seen (20%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 5374 nodes · 9695 edges · 511 communities (333 shown, 178 thin omitted)
- Extraction: 97% EXTRACTED · 3% INFERRED · 0% AMBIGUOUS · INFERRED: 260 edges (avg confidence: 0.83)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `0272797e`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- Application
- ps4_gbe.c
- InitramfsOption
- LinuxLoaderView
- JUnitReporter
- ps4-linux-sync.swift
- GuestPlainLoader.c
- Graphics
- LinuxInstallDetect.cpp
- Controller
- ps4-linux-cursor-chats-migrate.swift
- ps4-boot-paths.sh
- object
- Utility
- ps4-lan-tray-applet.py
- LinuxBootConfig
- Language
- repo-path.sh
- KernelCatalogEntry
- Foundation
- ps4-init-splash.sh
- ps4-linux-console-cycle.swift
- doctest.h
- PayloadsView
- patch-mesa-ps4-sidecar.py
- Enum
- ps4-linux-remote.swift
- Controller.cpp
- os
- ps4-ui-boot-heal.sh
- HttpsDownload.cpp
- SettingsView
- BootStackStatus
- FailSafe.c
- AssertData
- ps4-wifi-tray-applet.py
- psxitarch-safe-default/bin/ps4-bluetooth-tray-menu.py
- Color
- wow-forever-launch-ps4.sh
- ps4-desktop-refresh-ui.sh
- check-initramfs-no-sys-spam.sh script
- apply-pending-after-freeze-ps4.sh script
- ps4-desktop-icons-failsafe.sh
- ps4-mic-tray.py
- subprocess
- .runE2E
- ps4-dualsense-audio.py
- String
- test_pad_input.py
- ps4-linux-make-fself.py
- KernelDownload.cpp
- ps4-tray-scale-panel-icons.py
- ps4-linux-launcher-build.swift
- DesktopPad
- ps4-desktop-startup-splash.sh
- ps4-boot-log.sh
- json
- KernelDetect.cpp
- FselfShipGate
- PkgLayoutGuard
- ps4-jwmrc-failsafe.sh
- PlatformInfo
- ps4-boot-failsafe.sh
- JUnitTestCaseData
- ps4-linux-slot.sh
- bluetooth-golden/bin/ps4-bluetooth-tray-menu.py
- gi
- AppFileLog
- ubuntu-xfce-polish-ps4.sh script
- ps4-linux-cursor-hydrate-composers.py
- arch_grow_test.cpp
- enable-desktop-startup-splash-ps4.sh
- InitramfsSelect.cpp
- LinuxMainMenuAction
- Approx
- PS4 psxitarch Bluetooth tray — what works / what does not
- heal-boot-warnings-ps4.sh script
- ps4-tray-order-lock.sh
- bin/ps4-jwmrc-failsafe.sh
- SubScreen
- bin/enable-tray-apple-sf-ps4.sh
- PS4 Pro Baikal — HDMI CEC (Bravia Sync under Linux)
- install-battlenet-wine-ps4.sh
- InstallHddScriptGuard
- ps4-arch-grow-online.sh
- GrowState
- ps4-shutdown-with-splash.sh
- ps4-desktop-launch.sh
- ps4-discord-ds4-audio.sh
- ps4-x11vnc-stream.sh
- Controller::ApplyPadSample
- Controller::MergeStandardPadRead
- Graphics.cpp
- ps4-boot-opt.sh
- install-curseforge-ps4.sh
- ps4-boot-display.sh
- ps4-boot-splash.sh
- ps4-e2fsck-arch.sh
- ps4-fbstatus.sh
- bin/ps4-tray-order-lock.sh
- SignedElfEntry
- bin/snapshot-jwm-tray-safe-ps4.sh
- ps4-desktop-icon-snap.sh
- ps4-kb-layout.sh
- ps4-linux-fself.sh
- .runIntegration
- check-unified-log.sh
- Ps4KeyboardState
- enable-desktop-refresh-ui-ps4.sh
- check-logger-only.sh
- ContextOptions
- ps4-bluetooth-gui.sh
- ps4-dualshock-fix.sh
- ps4-xinit-xfce-ubuntu.sh
- ps4-linux-legacy-titles.swift
- Ps4Log
- ps4-orbis-capture-pull.sh
- lib/ps4-net-failsafe.sh
- fix-desktop-rightclick-ps4.sh script
- ensure-ps4hdd-rw.sh script
- ps4-desktop-ensure.sh
- ps4-desktop-pre.sh
- linux-postinstall/ps4-net-failsafe.sh
- PS4 Spotify — snap --devmode logs in and plays (Baikal)
- enable-tray-apple-sf-ps4.sh
- generate-boot-splash.py
- ps4-blueman-backend.sh
- ps4-bt-autoreconnect.sh
- ps4-cursor.sh
- ps4-hdmi-space-enter.sh
- ps4-tray-lightshot.sh
- ps4-tray-shortcut.sh
- restore-jwm-safe-default-ps4.sh
- Equatable
- ps4-fix-permissions.sh script
- install-llvm-oldctor-shim-ps4.sh
- AssertData
- check-baikal-screenshot-never-again.sh
- check-boot-order.sh
- enable-desktop-icon-align-ps4.sh
- enable-kb-tray-ps4.sh
- enable-tray-order-ps4.sh
- enable-tray-uniform-lightshot-ps4.sh
- harden-psxitarch-stability-ps4.sh script
- ps4-blueman-manager-wrap.sh
- ps4-blueman-tray.sh
- ps4-hdmi-mode-bounce.sh
- ps4-hdmi-screenshot.sh
- ps4-kb-tray.sh
- ps4-lan-tray.sh
- ps4-lightshot-tray.sh
- ps4-native-ubuntu-rootfs-build.sh
- ps4-orbis-reboot.sh
- ps4-tray-apply.sh
- ps4-wifi-gui.sh
- ps4-wifi-tray.sh
- restore-jwm-start-menu-ps4.sh
- github
- check-kb-tray-glyphs.sh
- activate-neocine-mts-bzimage.sh
- check-baikal-acpi-off.sh
- fix-mac-worktree-perms.sh
- enable-desktop-icon-snap-ps4.sh
- enable-tray-clock-uk-gothic-ps4.sh
- check-xorg-no-llvm-preload.sh
- install-lowmem-chrome-desktop-shortcuts-ps4.sh
- ps4-align-desktop-icons.sh
- ps4-boot-watchdog-arch.sh
- ps4-boot-watchdog-initramfs.sh
- ps4-hush-console.sh
- ps4-jwm-xdgmenu.sh
- ps4-run-heavy.sh
- ps4-startx-once.sh
- snapshot-jwm-tray-safe-ps4.sh
- ubuntu-baikal-firstboot-ps4.sh
- macos-install-docker-cli.sh
- test-boot-paths-ensure.sh
- PackageDescription
- build-neocine-mts-gbe.sh
- build-ubuntu-baikal-on-ps4.sh
- build-ubuntu-baikal-rootfs.sh
- check-failsafe-warn-never-fail-banner.sh
- check-init-no-orphan-splash.sh
- check-pkg-single.sh
- ftp-activate-neocine-mts.sh
- repo-git.sh
- apply-psxitarch-best-practices-ps4.sh
- bundle-to-ps4-console.sh
- deploy-lan-tray-now.sh
- display-stay-on-ps4.sh
- enable-arch-software-store-ps4.sh
- enable-early-ssh-ps4.sh
- enable-lan-tray-ps4.sh
- enable-mac-control.sh
- enable-my-ps4-pro-desktop-ps4.sh
- enable-ntp-timezone-ps4.sh
- enable-onscreen-keyboard-ps4.sh
- enable-recovery-ttys-ps4.sh
- enable-task-manager-ps4.sh
- fix-systemd-modules-load-ps4.sh
- fsck-archimg-ps4.sh
- hw-validate-ubuntu-new-slot.sh
- init-reboot-psxitarch.sh
- install-cursor-arch.sh
- install-discord-arch.sh
- install-discord-from-tarball.sh
- install-missing-packages-ps4.sh
- install-spotify-vlc-ps4.sh
- install-ukrainian-locale-ps4.sh
- ps4-baikal-lan-status.sh
- ps4-desktop-mark-success.sh
- ps4-desktop-start.sh
- ps4-early-ssh.sh
- ps4-heal-input-desktop.sh
- ps4-initramfs-ssh.sh
- ps4-nm-applet.sh
- ps4-pasystray.sh
- ps4-patch-blueman-devices-menu.sh
- ps4-xorg-log-prep.sh
- recover-black-screen-ps4.sh
- repair-openssl-psxitarch.sh
- restore-hdmi-ps4-arch.sh
- restore-psxitarch-ui-stock-ps4.sh
- rollback-psxitarch-ui-defaults-ps4.sh
- ubuntu-jwm-look-ps4.sh
- ubuntu-look-one-liner.sh
- macos-brew-path.sh
- macos-docker-fix-buildx-perms.sh
- macos-mount-ps4-linux.sh
- macos-setup-shell-path.sh
- push-curseforge-ps4.sh
- test-failsafe-need-repair.sh
- test-no-bare-sysrq.sh
- watch-neocine-mts-build.sh
- create-fself-linux-docker.sh
- ps4-linux-serve-scripts.sh
- ps4-tray-clock.sh script
- ArchGrowLogic.h
- ps4-disk-space.sh script
- OrbisSystemServiceStatusLite
- LinuxDiskCache
- ps4-x-input-watchdog.sh
- build-mesa-ps4-sidecar.sh
- sys
- LinuxInstallState
- InitramfsCatalogEntry
- ps4-mac-ssh.sh
- ps4-desktop-boot-sound.sh
- ConsoleReporter
- enable-shutdown-splash-ps4.sh
- macos-ps4-vnc-tunnel.sh
- macos-ps4-ffmpeg-preview.sh
- ps4-boot-handler.sh
- fcntl
- .swiftlint.yml
- build-neocine-mts-cec-inner.sh
- ps4-desktop-polish.sh
- check-tray-dock-forbid.sh
- ArchGrowLogic
- check-ps4-cec-prebuild.sh script
- Graphics::DrawText
- TestCase
- PS4 tray — source of truth
- ps4-linux-cursor-export-auth.py
- ps4-boot-watchdog.sh
- LinuxBootConfigLite.cpp
- ._prepare
- IsNaN
- ps4-hdmi-wake-bounce.py
- enable-x11vnc-ps4.sh
- check-arch-grow-contract.sh
- ps4-kb-tray-boot-prep.sh
- Utility::ReadTextFile
- ps4-restore-desktop-all-ps4.sh
- check-desktop-refresh-heal.sh script
- run-cpp-unit-tests.sh
- ps4-blueman-divert-tray.sh
- ps4-blueman-tray-noop.sh
- bin/ps4-ui-boot-heal.sh
- macos-ps4-hdmi-mode-bounce.sh
- check-boot-log-sot.sh
- LinuxBootConfigLogic
- bin/ps4-desktop-refresh-ui.sh
- SovereigntyReport
- PS4 Arch boot speed map
- BootDisplayMode
- check-arch-grow-status.sh
- SubcaseSignature
- ps4-hdmi-recover-now.sh
- ps4-tray-clock-font.sh
- ps4-disk-space.py
- bin/ps4-kb-layout.sh
- apply-fluent-tray-icons-ps4.sh
- PS4-BOOT-STATE.md
- ps4-disk-space.py
- ps4-start-menu-easter.sh
- enable-wow-forever-ps4.sh script
- LinuxLoaderView::UpdateSubScreen
- ps4-start-easter-egg.sh
- ps4-start-tray.sh
- bin/restore-jwm-safe-default-ps4.sh
- ps4-pcmanfm-desktop-keepalive.sh
- check-ps4-cec-build.sh
- PS4 Boot logs (HDMI console) — how it works
- bin/ps4-tray-shortcut.sh
- .detect
- wow-forever-potato-config.sh
- MN864729 CEC TX — guess map (no UART)
- ps4-tray-dock-forbid.sh
- ps4-cec-instigate-safe.sh script
- check-desktop-refresh-no-move.sh
- enable-sudo-terminal-ps4.sh
- ps4-start-tray-applet.py
- check-x-input-watchdog-no-boot-reboot.sh
- KernelDownload.cpp
- RemoteCheck
- ps4-cec-tv-switch.sh
- ps4-tray-sot.py
- check-hdmi-no-modeset-boot.sh
- WoW Forever → playable 30+ FPS on PS4 Arch (Baikal Pro)
- check-root-image-unfinished.sh
- fix-jwm-console-ps4.sh script
- check-boot-speed-skip.sh
- check-boot-anim-no-log-leak.sh
- Graphics::Graphics
- check-pcmanfm-desktop-keepalive.sh
- MainMenuAction
- Image
- lint-all.sh script
- check-boot-display-two-products.sh
- ps4-kb-tray-keepalive.sh
- check-boot-env-hdmi-always.sh
- check-desktop-align-grid.sh
- check-desktop-shortcuts-render.sh
- check-ps4-cec-fill-variant.sh
- enable-desktop-boot-sound-ps4.sh
- ps4-anim-hdmi-guard.sh
- ps4-cec-smbus-ro-window.sh
- ps4-install-power-binaries.sh
- How it **exactly works** (animation boot path)
- SettingKind
- ps4-graphify-mcp.sh
- source-game-launch-ps4.sh
- ps4-mesa-sidecar-install.sh
- Controller::Update
- Controller::ReadKeyboardIntoState
- argparse
- PS4 Baikal Pro — agent never-break guidelines
- PS4 Arch — safe performance improvements (Baikal Pro)
- PS4 Baikal initramfs (`initramfs.cpio.gz`)
- PS4 Linux — standalone homebrew PKG
- .MenuConfirmButton
- Ubuntu for Baikal (multi-slot)
- drawMenuRow
- LinuxInstallState
- PS4 Arch optimize playbook (Baikal Pro)
- PS4 Linux — “failed to launch payload” (0x1) / instant power-off
- ps4-start-easter-egg.c
- Ubuntu-style desktop on Arch (psxitarch)
- PS4 Pro (Baikal) “no signal” postmortem — 2026-12-15
- wow-forever-fixup.sh
- macos-ps4-spotify.sh
- PS4 UI — screenshot, then validate (internal hard rule)
- Repair corrupted `Arch.img` (psxitarch)
- PS4 Linux — testing
- bin/ps4-bluetooth-gui.sh
- .c_str
- psxitarch best practices (this project)
- ps4-lightshot-tray-applet.py
- Lightshot — always double-check results (hard gate)
- Tiered plan (after download finishes)
- Controller::Controller
- PS4 Pro Baikal — built-in Ethernet (LAN SSH)
- PS4 Baikal Pro — WORKS / BREAKS (live scoreboard)
- DualSense speaker + microphone (and DualShock 4 speaker) over Bluetooth (PS4 Arch, kernel 5.4)
- ps4-win-key.sh
- kb-query.sh script
- ps4-wifi-heal.sh
- DualShock Bluetooth mic / chat audio — goal (Orbis → Arch)
- PS4 HDMI — TV input switch (PS5 → PS4) recovery
- PS4 homebrew loader patterns
- Baikal internal Linux — assets and payloads
- PS4 Linux launcher — ProsperoEden (Switch UI) inspiration
- Session status — 2026-12-19 (works / breaks / results)
- int64_t
- bin/ps4-blueman-backend.sh
- ps4-bt-input-conf.sh
- SettingsView::SettingsView
- .validateBundledAssets
- install-hl2dm-ps4.sh
- PS4 agent live heal — discipline (NEVER-AGAIN 2026-12-19)
- PS4 HDD / Arch root — always full read-write
- Lightshot — before AND after (instruction fidelity)
- Lightshot / HDMI — record motion, don’t guess snappiness
- ps4-free-memory.sh
- PS4 network fail-safe (never-again)
- PS4 Linux — never leave input blocked
- PS4 Linux — never freeze (internal hard rule)
- Tray icons — uniform render (hard)
- Safe wins (ranked)
- view
- PS4 internal Linux — automated (no rescue shell typing)
- Remote control PS4 Linux from Mac
- SyncArchPreserveDecision
- PS4 Arch kernel panic — 2026-12-15 (swap / OOM)
- PS4 tray — back to stock (2026-12-22)
- Unified logging (Ps4Log)
- Shared Mac git (`oleh` + `Apple`)
- Ranked levers (do in this order)
- fix-bluetooth-ps4.sh script
- "Your 3D accelerator card is not supported" from the WoW Forever icon (2026-12-20)
- ps4-arch-software.sh
- bin/ps4-bt-autoreconnect.sh
- bluetooth-golden/bin/ps4-tray-shortcut.sh
- ElfError
- bin/restore-bluetooth-golden-ps4.sh
- linux-postinstall/restore-bluetooth-golden-ps4.sh
- MenuItem
- ElfPHdr
- Arch grow ↔ install meta — NEVER-AGAIN (2026-12-18)
- Boot display — two HDMI products, one log stack (NEVER-AGAIN)
- Boot env + HDMI output (NEVER-AGAIN 2026-12-19)
- Desktop Refresh UI — heal language/clock/RMB (NEVER-AGAIN)
- Desktop icons — Refresh must not move them (NEVER-AGAIN)
- HDMI no-signal — NEVER ask to unplug the cable
- Initramfs `/proc` `/sys` + splash order (never-again)
- Language tray (EN/UA) — never lost (NEVER-AGAIN)
- Knowledge base — use it every turn
- Never change the PS4 desktop wallpaper
- ps4-bt-heal.sh
- Resource
- enable-dual-net-ps4.sh script
- NEVER reboot without explicit allow (hard)
- PkgInspector
- No blind mkdir / create
- Orbis soft-reboot when rootfs is sick (NEVER-AGAIN recipe)
- PS4 tray clock — viewable, not pgrep (NEVER-AGAIN)
- Errors you might still see here
- Unified HDMI logs — how we got there (2026-12-18)
- SyncInstallGbLogic
- ps4-bt-adapter.sh
- ps4-bt-device.sh
- install-spotify-native-ps4.sh
- CurseForge on PS4 Arch: native Linux app, WoW Forever addons in the Wine prefix
- PS4 — Half-Life 2: Deathmatch (and other 2024+ Source games)
- PS4 Linux boot slots (never split again)
- Where we are (stop the layout loop)
- CPU-bound, not GPU-bound (2026-12-22, measured)
- SettingsView::Update
- InitramfsSovereigntyLogic
- ps4-hdmi-screenshot-user.sh
- PS4 Linux Pro — agent router
- install-hdmi-screenshot-deps-ps4.sh
- Never ignore user lines
- macos-ps4-dev-deps.sh script
- Boot races (never-again)
- Display-first (never blank HDMI)
- check-bluetooth-golden.sh
- bin/ps4-bt-adapter.sh
- bin/ps4-bt-device.sh
- DualShock Bluetooth mic (goal)
- Initramfs / HDMI logger — remember
- check-run-heavy-no-oomscore.sh
- macos-extract-steam-login-handoff.sh
- create-disk-swap-ps4.sh
- LOGGER-ONLY (NEVER-AGAIN)
- PS4 safe-boot (durable)
- PS4 tray — shortcuts only (NEVER-AGAIN)
- FlagDecision
- install-start-easter-fast-ps4.sh
- Xorg — NEVER auto-preload `libllvm_oldctor.so` (NEVER-AGAIN)
- fix-spotify-login-ps4.sh script
- PS4 boot display — logs vs animation
- PS4 Arch — Free memory button, Windows key, bounded disk swap (2026-12-20)
- enable-free-memory-ps4.sh
- Launch PS4 Linux from the home screen (no Mac, no USB)
- Controller::SampleInputsLocked
- ErrnoGuard
- ps4-stability-guard.sh
- .isKexecLoaderBin
- Mac agent — FTP vs SSH (NEVER-AGAIN 2026-12-19)
- DualShock 4 / DualSense icons + names
- wow-forever-bnet-autoclose.sh
- SettingsScreen
- LinuxLoaderView::LaunchLinuxPayload
- Resource::Resource
- ConsoleLaunchE2E
- SignedElfMetaBlock
- GitHub MCP
- check-golden-tray-bt-2026-12-22.sh
- bin/ps4-bt-input-conf.sh
- ps4-boot-state-scoreboard.mdc
- registerExceptionTranslatorImpl
- CEC experiment memory (NEVER-AGAIN)
- KernelSbMask
- Lightshot — always check yourself
- Chat history archive
- ps4-linux-internal-runbook.mdc
- Dev PATH in this repo
- ps4-pkg-single.mdc
- Canonical layout (unified eboot)

## God Nodes (most connected - your core abstractions)
1. `LinuxLoaderView` - 130 edges
2. `Controller` - 116 edges
3. `Graphics` - 101 edges
4. `ContextOptions` - 48 edges
5. `SettingsView` - 43 edges
6. `Utility` - 43 edges
7. `PayloadsView` - 38 edges
8. `LinuxBootConfig` - 36 edges
9. `ConsoleReporter` - 36 edges
10. `LinuxDiskCache` - 35 edges

## Surprising Connections (you probably didn't know these)
- `stamp_now()` --calls--> `time`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/Ps4Log.c → tools/cpp-tests/third_party/doctest.h
- `ProbeLinuxDiskCache()` --calls--> `time`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxInstallDetect.cpp → tools/cpp-tests/third_party/doctest.h
- `Controller::ApplyPadSample()` --calls--> `SystemServiceNoteTvRemoteHomeIgnored()`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/Controller.cpp → ps4-linux-launcher-app/linux-loader/src/SystemServiceRuntime.cpp
- `applyDurableArchImageGb()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxInstallDetect.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h
- `DetectLinuxInstallOnHdd()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxInstallDetect.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h

## Import Cycles
- None detected.

## Communities (511 total, 178 thin omitted)

### Community 0 - "Application"
Cohesion: 0.07
Nodes (21): Application, Ctrl, Graph, Lang, m_CurrentView, m_FlipArgs, m_IsRunning, m_SystemUiOverlay (+13 more)

### Community 1 - "ps4_gbe.c"
Cohesion: 0.08
Nodes (54): eth_hw_addr_set(), gbe_alloc_dma(), gbe_bar0_dump(), gbe_carrier_update(), gbe_cl45_read(), gbe_cl45_rmw(), gbe_cl45_write(), gbe_doorbell() (+46 more)

### Community 2 - "InitramfsOption"
Cohesion: 0.15
Nodes (22): InitramfsOption, bytes, canDownload, expectedBytes, id, isActive, maxBytes, minBytes (+14 more)

### Community 3 - "LinuxLoaderView"
Cohesion: 0.04
Nodes (54): Application, LinuxLoaderView, m_App, m_BootAnyway, m_BootCheckLine, m_BootInProgress, m_Config, m_FailChoice (+46 more)

### Community 4 - "JUnitReporter"
Cohesion: 0.05
Nodes (22): JUnitReporter, deepestSubcaseStackNames, tc, testCaseData, timer, xml, TestCaseData, m_description (+14 more)

### Community 5 - "ps4-linux-sync.swift"
Cohesion: 0.13
Nodes (40): CryptoKit, applyResolvedInstallGB(), assertBaikalHdmiBootargs(), assertBootSlotsMirrored(), assertInitAshSyntax(), buildAutoInitramfs(), Config, deleteInstallMarkers() (+32 more)

### Community 6 - "GuestPlainLoader.c"
Cohesion: 0.11
Nodes (13): fileSeekSize(), guestPlainLoaderRun(), readAt(), ps4_shim_atomicrmw(), ps4_shim_changeColor(), ps4_shim_cmpxchg(), ps4_shim_die(), clear_band() (+5 more)

### Community 7 - "Graphics"
Cohesion: 0.05
Nodes (21): Graphics, m_ActiveFrameBufferIdx, m_Attr, m_Depth, m_DirectMemAllocationSize, m_DirectMemOff, m_FlipArgLog, m_FlipQueue (+13 more)

### Community 8 - "LinuxInstallDetect.cpp"
Cohesion: 0.15
Nodes (18): bytesToGbFloor(), endsWithImg(), fileExists(), fileHasExt2Superblock(), fileSizeBytes(), formatBytesAsGb(), LinuxDiskCache::FormatDiskLine(), LinuxDiskCache::FreeGbFloor() (+10 more)

### Community 9 - "Controller"
Cohesion: 0.04
Nodes (33): Controller, m_ButtonsHold, m_ButtonsPressed, m_ButtonsReleased, m_CurrentButtons, m_EnterIsCross, m_FrameCurrent, m_FrameHold (+25 more)

### Community 10 - "ps4-linux-cursor-chats-migrate.swift"
Cohesion: 0.17
Nodes (27): appleProjectTranscripts(), canReadAppleTranscripts(), cmdCopyWorkspaceFromSetup(), cmdExportFromApple(), cmdExportSqliteFromApple(), cmdHydrateComposers(), cmdImportFromAppleStaging(), cmdImportSqliteFromAppleStaging() (+19 more)

### Community 11 - "ps4-boot-paths.sh"
Cohesion: 0.09
Nodes (43): ps4_append(), ps4_boot_is_anim(), ps4_boot_is_logs(), ps4_boot_log(), ps4_boot_log_alias_dir(), ps4_boot_log_aliases(), ps4_boot_log_begin_linux(), ps4_boot_log_ensure() (+35 more)

### Community 12 - "object"
Cohesion: 0.21
Nodes (4): ElfEHdr, ElfFile, ElfSHdr, sha256()

### Community 13 - "Utility"
Cohesion: 0.07
Nodes (19): MemoryProtected, Utility, PayloadsView::ParseFiles(), PayloadsView::ParseJson(), PayloadsView::Update(), Utility::EnsureBootSequenceFullPermissions(), Utility::EnsureDirTreeFullPerms(), Utility::IsPS5() (+11 more)

### Community 14 - "ps4-lan-tray-applet.py"
Cohesion: 0.14
Nodes (12): already_running(), ensure_profile(), ethernet_devices(), first_icon(), ipv4_for(), lan_status(), LanTray, _job() (+4 more)

### Community 15 - "LinuxBootConfig"
Cohesion: 0.07
Nodes (29): InstallModeKind, NewSlot, Replace, InstallTarget, InternalHdd, UsbStick, LinuxBootConfig, activeSlot (+21 more)

### Community 16 - "Language"
Cohesion: 0.11
Nodes (16): Language, m_Code, m_Name, m_TypefacePaths, Language::Fallback(), Language::Get(), Language::GetCode(), Language::GetData() (+8 more)

### Community 17 - "repo-path.sh"
Cohesion: 0.13
Nodes (10): PATH, repo-path.sh script, sync-cursor-auth-from-mac.sh script, sync-cursor-settings-from-mac.sh script, sync-spotify-auth-from-mac.sh script, sync-steam-auth-from-mac.sh script, pick_host(), macos-deploy-tray-apple-sf.sh script (+2 more)

### Community 18 - "KernelCatalogEntry"
Cohesion: 0.12
Nodes (27): KernelCatalogEntry, destPath, expectedBytes, id, maxBytes, minBytes, recommended, releasedYmd (+19 more)

### Community 19 - "Foundation"
Cohesion: 0.12
Nodes (5): Foundation, PS4LinuxCore, InstallGuardCLI, LayoutCheck, TitleConstants

### Community 20 - "ps4-init-splash.sh"
Cohesion: 0.22
Nodes (27): bind_vtcon(), ensure_fs(), fast_paint(), fb_geom(), fill_blue(), halt_error(), hush(), now_us() (+19 more)

### Community 21 - "ps4-linux-console-cycle.swift"
Cohesion: 0.22
Nodes (22): cleanupStaleMenuCaches(), cleanupStalePs4LinuxPkgs(), Config, .repoRoot, cycle(), discoverHost(), ftpDelete(), ftpListNames() (+14 more)

### Community 22 - "doctest.h"
Cohesion: 0.02
Nodes (80): allocator, basic_istream, basic_ostream, basic_string, can_use_op, char_traits, char_traits<char>, consume() (+72 more)

### Community 23 - "PayloadsView"
Cohesion: 0.07
Nodes (22): Payload, PayloadsView, m_ActiveColor, m_App, m_BackgroundColor, m_DividerColor, m_ErrorMessage, m_FetchStepAnim (+14 more)

### Community 24 - "patch-mesa-ps4-sidecar.py"
Cohesion: 0.11
Nodes (34): bt_tray_rootmenu_xml(), buttons_xml(), ensure_bt_tray_menu(), language_enabled(), load_enabled_lr(), main(), normalize_startup_tray_order(), patch() (+26 more)

### Community 25 - "Enum"
Cohesion: 0.03
Nodes (77): Enum, Blue, Bright, BrightGreen, BrightRed, BrightWhite, Cyan, DT_CHECK (+69 more)

### Community 26 - "ps4-linux-remote.swift"
Cohesion: 0.20
Nodes (24): captureScreenshot(), Cfg, .repoRoot, .scriptsDir, .sshKey, ensureSSHKey(), execSSH(), lanIP() (+16 more)

### Community 27 - "Controller.cpp"
Cohesion: 0.09
Nodes (18): Controller::AdjustFaceButtonFilter(), Controller::EnsureUserServiceReady(), Controller::GetButtonHold(), Controller::GetButtonPressed(), Controller::GetButtonReleased(), Controller::GetCurrentButtonsPressed(), Controller::GetCurrentButtonsReleased(), Controller::HasAnyInputDevice() (+10 more)

### Community 28 - "os"
Cohesion: 0.09
Nodes (18): hid_info(), hidiocgfeature(), log(), main(), mic_led_report(), pad_mac(), publish_battery(), set_mic_led() (+10 more)

### Community 29 - "ps4-ui-boot-heal.sh"
Cohesion: 0.27
Nodes (19): cache_get(), cache_write_line(), cmd_boot(), cmd_cache(), cmd_check(), expired(), file_size(), heal_helpers() (+11 more)

### Community 30 - "HttpsDownload.cpp"
Cohesion: 0.09
Nodes (20): HttpsDownloadResult, bytesWritten, error, ok, Application::Run(), CloseRequest(), HttpSession, conn (+12 more)

### Community 31 - "SettingsView"
Cohesion: 0.09
Nodes (16): Application, SettingsView, m_App, m_Config, m_MainItems, m_MainSelected, m_PickerKind, m_PickerLabels (+8 more)

### Community 32 - "BootStackStatus"
Cohesion: 0.11
Nodes (16): BootStackStatus, initramfsBytes, initramfsPresent, initramfsSizeOk, kBzImagePath, kernelBytes, kernelId, kernelLabel (+8 more)

### Community 33 - "FailSafe.c"
Cohesion: 0.10
Nodes (23): Application::Application(), Application::Render(), Application::ShowFatalReason(), bootTrace(), bootTraceProcessStart(), bootTraceStep(), logEbootOnDiskSize(), main() (+15 more)

### Community 34 - "AssertData"
Cohesion: 0.08
Nodes (20): AssertData, m_at, m_decomp, m_exception, m_exception_string, m_exception_type, m_expr, m_failed (+12 more)

### Community 35 - "ps4-wifi-tray-applet.py"
Cohesion: 0.16
Nodes (13): already_running(), icon_path(), list_wifi_connections(), main(), notify(), _run(), signal_level(), wifi_radio_on() (+5 more)

### Community 36 - "psxitarch-safe-default/bin/ps4-bluetooth-tray-menu.py"
Cohesion: 0.18
Nodes (18): adapter_power(), job(), _adapter_powered_dbus(), adapter_status(), _bt_field(), build_menu(), device_action(), job() (+10 more)

### Community 37 - "Color"
Cohesion: 0.13
Nodes (23): Color, a, b, g, r, Graphics::FrameBufferFill(), chipWidth(), drawBrand() (+15 more)

### Community 38 - "wow-forever-launch-ps4.sh"
Cohesion: 0.16
Nodes (15): DISPLAY, DXVK_CONFIG_FILE, DXVK_FRAME_RATE, DXVK_HUD, _end_wine_session(), LD_LIBRARY_PATH, MESA_VK_WSI_PRESENT_MODE, _notify() (+7 more)

### Community 39 - "ps4-desktop-refresh-ui.sh"
Cohesion: 0.25
Nodes (17): desktop_mapped(), ensure_xenv(), force_sort_none(), hard_recycle_pcmanfm_desktop(), items_xy_fingerprint(), light_refresh_desktop(), log(), main() (+9 more)

### Community 40 - "check-initramfs-no-sys-spam.sh script"
Cohesion: 0.14
Nodes (14): forbid(), need(), check-boot-races.sh script, forbid_code(), need(), check-boot-watchdog-handoff.sh script, CHECK_INIT_TMP, check-initramfs-no-sys-spam.sh script (+6 more)

### Community 41 - "apply-pending-after-freeze-ps4.sh script"
Cohesion: 0.11
Nodes (11): apply-pending-after-freeze-ps4.sh script, break-xorg-bootloop-ps4.sh script, enable-bluetooth-ps4.sh script, enable-us-ua-keyboard-ps4.sh script, ensure-never-again-xorg-ps4.sh script, fix-xauth-ps4.sh script, fix-xorg-log-perms-ps4.sh script, install-boot-splash-failsafe-ps4.sh script (+3 more)

### Community 42 - "ps4-desktop-icons-failsafe.sh"
Cohesion: 0.18
Nodes (28): bump_pcmanfm_priority(), DBUS_SESSION_BUS_ADDRESS, desktop_mapped(), DISPLAY, do_status(), do_watch(), ensure_conf(), ensure_env() (+20 more)

### Community 43 - "ps4-mic-tray.py"
Cohesion: 0.07
Nodes (16): mac_of(), main(), pad_file_battery(), pad_icon(), sysfs_battery(), Tray, apps_using(), connected_pads() (+8 more)

### Community 44 - "subprocess"
Cohesion: 0.17
Nodes (18): adapter_power(), job(), _adapter_powered_dbus(), adapter_status(), _bt_field(), build_menu(), device_action(), job() (+10 more)

### Community 46 - "ps4-dualsense-audio.py"
Cohesion: 0.07
Nodes (19): crc_bt(), detect(), DualSense, DualShock4, log(), main(), mic_muted(), null_sink() (+11 more)

### Community 48 - "test_pad_input.py"
Cohesion: 0.07
Nodes (8): _Codes, FaceButtons, FakeUInput, GameGate, MicState, PadTest, Parsing, UhidFilter

### Community 49 - "ps4-linux-make-fself.py"
Cohesion: 0.16
Nodes (4): auth_info_type(), ensure_hex_string(), hmac_sha256(), MyParser

### Community 50 - "KernelDownload.cpp"
Cohesion: 0.11
Nodes (18): KernelDownloadResult, bytesWritten, error, ok, KernelOption, bytes, canDownload, expectedBytes (+10 more)

### Community 51 - "ps4-tray-scale-panel-icons.py"
Cohesion: 0.25
Nodes (10): chown_tree(), content_bbox(), gtk_update_cache(), install_tree(), iter_source_svgs(), main(), _match_name(), render_svg() (+2 more)

### Community 52 - "ps4-linux-launcher-build.swift"
Cohesion: 0.22
Nodes (10): bumpPkgVersion(), canonicalContentPkgName(), ensureLLVM(), ensureToolchain(), publishVersionedPkg(), resolveFselfWrapper(), run(), sfoVal() (+2 more)

### Community 53 - "DesktopPad"
Cohesion: 0.15
Nodes (4): log(), main(), DesktopPad, WindowMover

### Community 54 - "ps4-desktop-startup-splash.sh"
Cohesion: 0.29
Nodes (10): cleanup(), DISPLAY, HOME, pick_media(), play_boot_sound_once(), run_mpv(), run_tk(), ps4-desktop-startup-splash.sh script (+2 more)

### Community 55 - "ps4-boot-log.sh"
Cohesion: 0.26
Nodes (25): ps4_blog_apply_orbis_clock(), ps4_blog_await_video(), ps4_blog_classify(), ps4_blog_clear_screen(), ps4_blog_cliff_catchup(), ps4_blog_console_loud(), ps4_blog_console_quiet_raw(), ps4_blog_continue_logs() (+17 more)

### Community 56 - "json"
Cohesion: 0.33
Nodes (12): cmd_export(), cmd_import(), composer_ids_from_transcripts(), connect(), discover_composer_ids(), export_kv(), export_workspace_items(), find_workspace_db() (+4 more)

### Community 57 - "KernelDetect.cpp"
Cohesion: 0.16
Nodes (15): DetectedKernel, bytes, id, name, present, title, version, DetectedKernel::MenuLabel() (+7 more)

### Community 60 - "ps4-jwmrc-failsafe.sh"
Cohesion: 0.27
Nodes (22): _blog(), cmd_check(), cmd_install(), describe_start_menu(), heal_jwmrcs_from_any_good(), heal_locale_jwmrcs_from_main(), is_good_jwmrc(), is_good_tray_conf() (+14 more)

### Community 61 - "PlatformInfo"
Cohesion: 0.19
Nodes (12): PlatformInfo, consoleLine, detectSource, firmwareLine, likelyPro, southbridge, southbridgeId, southbridgeName (+4 more)

### Community 62 - "ps4-boot-failsafe.sh"
Cohesion: 0.33
Nodes (15): cmd_boot(), cmd_mark_failed(), cmd_repair(), cmd_snapshot(), cmd_success(), _fs_blog(), hash_tree(), health_get() (+7 more)

### Community 63 - "JUnitTestCaseData"
Cohesion: 0.05
Nodes (31): JUnitTestCaseData, JUnitTestCase, classname, errors, failures, name, time, JUnitTestMessage (+23 more)

### Community 64 - "ps4-linux-slot.sh"
Cohesion: 0.16
Nodes (20): need(), check-boot-handler.sh script, ps4_slot_archive_for(), ps4_slot_extend_image_gb(), ps4_slot_image_bytes(), ps4_slot_image_for(), ps4_slot_image_has_ext_magic(), ps4_slot_image_magic_state() (+12 more)

### Community 65 - "bluetooth-golden/bin/ps4-bluetooth-tray-menu.py"
Cohesion: 0.17
Nodes (18): adapter_power(), job(), _adapter_powered_dbus(), adapter_status(), _bt_field(), build_menu(), device_action(), job() (+10 more)

### Community 66 - "gi"
Cohesion: 0.21
Nodes (5): already_running(), current_label(), KbTray, main(), resolve_icon()

### Community 67 - "AppFileLog"
Cohesion: 0.09
Nodes (23): AppFileLog, Ps4LogLevel, AppFileLog::Error(), AppFileLog::ErrorErrno(), AppFileLog::Info(), AppFileLog::InitSession(), AppFileLog::LogPath(), AppFileLog::Warn() (+15 more)

### Community 68 - "ubuntu-xfce-polish-ps4.sh script"
Cohesion: 0.18
Nodes (7): install-ubuntu-gui-staged-ps4.sh script, restart-xfce-session-ps4.sh script, restore-xfce-light-ps4.sh script, ubuntu-gui-ps4.sh script, ubuntu-look-arch.sh script, install_pkg(), ubuntu-xfce-polish-ps4.sh script

### Community 69 - "ps4-linux-cursor-hydrate-composers.py"
Cohesion: 0.14
Nodes (28): bubble_has_display_text(), build_thread(), collect_bubbles_from_kv(), connect(), conv_header_entry(), hydrate_composer(), load_bubble_templates(), load_head_template() (+20 more)

### Community 70 - "arch_grow_test.cpp"
Cohesion: 0.12
Nodes (16): "AddMb and free-space headroom for 100->150", "Clamp ImageSize UFS seek edge bands", "ClampArchGb min/max/default band", "DesiredArchGbFromPending adopts grow-gb over stale config", "Dual flag path tables", "EffectiveCurrentGb edge probes and SoT", "EffectiveCurrentGb trusts DONE over Orbis sparse under-report", "FormatGrowStatusBody NEEDED for re-arm" (+8 more)

### Community 72 - "InitramfsSelect.cpp"
Cohesion: 0.19
Nodes (21): Activate(), ActiveId(), catalogById(), copyFile(), Count(), EnsureForSelection(), Entry(), fileReadable() (+13 more)

### Community 73 - "LinuxMainMenuAction"
Cohesion: 0.14
Nodes (10): LinuxMainMenuAction, advanced, bootSlot, distro, installGb, installMode, newInstallWipe, primaryLaunch (+2 more)

### Community 74 - "Approx"
Cohesion: 0.07
Nodes (17): Approx, friend, m_epsilon, m_scale, m_value, color_to_stream(), Context::setCout(), DOCTEST_INTERFACE (+9 more)

### Community 75 - "PS4 psxitarch Bluetooth tray — what works / what does not"
Cohesion: 0.11
Nodes (18): Apply / repair, Battery tray icon per connected device (2026-12-22), Bluetooth Devices window would not open (2026-12-22), Bluetooth dies hours after boot → self-heal (2026-12-22, proven on HW), DualSense info over Bluetooth (read-only, `HIDIOCGFEATURE` report 0x20), Every paired device: trust + auto-reconnect (2026-12-22, proven), Goal: DualShock BT mic / chat audio, Golden restore (known-good stack) (+10 more)

### Community 76 - "heal-boot-warnings-ps4.sh script"
Cohesion: 0.20
Nodes (18): fix_benign_systemd_red_failed(), fix_dev_null_mode(), fix_dhcpcd_unit_file_only(), fix_dual_net_files_only(), fix_hdmi_unit_no_cycle(), fix_hidepid(), fix_journal_soft(), fix_logger_sot_from_data() (+10 more)

### Community 77 - "ps4-tray-order-lock.sh"
Cohesion: 0.20
Nodes (21): clear_dock_plugs(), DBUS_SESSION_BUS_ADDRESS, DISPLAY, ensure_kb_tray(), ensure_shortcuts_jwmrc(), ensure_start_easter(), ensure_start_easter_icon(), ensure_stock_applets() (+13 more)

### Community 78 - "bin/ps4-jwmrc-failsafe.sh"
Cohesion: 0.27
Nodes (22): _blog(), cmd_check(), cmd_install(), describe_start_menu(), heal_jwmrcs_from_any_good(), heal_locale_jwmrcs_from_main(), is_good_jwmrc(), is_good_tray_conf() (+14 more)

### Community 79 - "SubScreen"
Cohesion: 0.17
Nodes (12): SubScreen, AdjustInstallGb, AdvancedMenu, ConfirmReinstall, None, PickBootSlot, PickDistro, PickInitramfs (+4 more)

### Community 81 - "PS4 Pro Baikal — HDMI CEC (Bravia Sync under Linux)"
Cohesion: 0.11
Nodes (17): Analogy to LAN (`ps4_gbe`), Blocked without hardware / keys (this console = **Baikal**), Current status, Do not, Experiment log (2026-12-18) — keep / do not re-run banned paths, Guess map without UART, Hardware path under Linux, How Orbis handles CEC (this is the SoT) (+9 more)

### Community 82 - "install-battlenet-wine-ps4.sh"
Cohesion: 0.20
Nodes (10): DISPLAY, LD_LIBRARY_PATH, PATH, install-battlenet-wine-ps4.sh script, WINE_SIMULATE_WRITECOPY, WINEARCH, WINEDEBUG, WINEDLLOVERRIDES (+2 more)

### Community 84 - "ps4-arch-grow-online.sh"
Cohesion: 0.80
Nodes (4): blog(), read_gb(), ps4-arch-grow-online.sh script, write_grow_status()

### Community 85 - "GrowState"
Cohesion: 0.14
Nodes (15): GrowState, Done, Failed, Needed, Running, SkipAlready, Unknown, GrowStateIsComplete() (+7 more)

### Community 86 - "ps4-shutdown-with-splash.sh"
Cohesion: 0.40
Nodes (8): fbstatus_bin(), paint_frame(), paint_raw(), ps4-shutdown-with-splash.sh script, sleep_frame(), status_line_blit(), status_line_setup(), unblank_fb()

### Community 87 - "ps4-desktop-launch.sh"
Cohesion: 0.19
Nodes (23): ensure_desktop_icons(), ensure_user_runtime(), ensure_wallpaper(), _hdmi_step(), lock_cloexec(), lock_release(), play_desktop_boot_sound_once(), ps4_mark_health_success() (+15 more)

### Community 88 - "ps4-discord-ds4-audio.sh"
Cohesion: 0.51
Nodes (9): cmd_status(), cmd_usb_check(), cmd_use_bt_headset(), cmd_use_hdmi(), die(), ds4_info(), have(), need_pulse() (+1 more)

### Community 89 - "ps4-x11vnc-stream.sh"
Cohesion: 0.36
Nodes (11): build_args(), DISPLAY, ensure_passfile(), foreground_x11vnc(), have_x11vnc(), ps4-x11vnc-stream.sh script, start_x11vnc(), status_x11vnc() (+3 more)

### Community 90 - "Controller::ApplyPadSample"
Cohesion: 0.48
Nodes (5): ps4linuxIsInterceptedOnly(), ps4linuxIsTvRemoteHomeRaw(), ps4linuxNormalizePadButtons(), Controller::ApplyPadSample(), mapTvRemoteButtons()

### Community 91 - "Controller::MergeStandardPadRead"
Cohesion: 0.33
Nodes (4): Controller::ButtonsWithStickAsDpad(), Controller::MergePadRead(), Controller::MergeStandardPadRead(), isPadHandle()

### Community 92 - "Graphics.cpp"
Cohesion: 0.12
Nodes (14): Graphics::AllocateVideoMem(), Graphics::AllocDisplayMemBump(), Graphics::DeallocateVideoMem(), Graphics::DrawPixel(), Graphics::FrameBufferGetLastFlip(), Graphics::FrameBufferSaveFlip(), Graphics::FrameBufferSwap(), Graphics::FrameWait() (+6 more)

### Community 93 - "ps4-boot-opt.sh"
Cohesion: 0.39
Nodes (8): ps4_boot_mono(), ps4_boot_step(), ps4_boot_timeline_start(), ps4_run_enable_once(), ps4_script_fp(), ps4_stamp_clear(), ps4_stamp_path(), ps4-boot-opt.sh script

### Community 94 - "install-curseforge-ps4.sh"
Cohesion: 0.35
Nodes (10): apply_ps4_patches(), extract_appimage(), fetch_appimage(), hint_wow_path(), install_icon(), need_fuse(), patch_agent_timeout(), install-curseforge-ps4.sh script (+2 more)

### Community 95 - "ps4-boot-display.sh"
Cohesion: 0.36
Nodes (12): apply_anim(), apply_logs(), arch_pre_anim(), arch_pre_logs(), _bdisp_sysw(), handoff_anim(), handoff_logs(), persist_mode() (+4 more)

### Community 96 - "ps4-boot-splash.sh"
Cohesion: 0.36
Nodes (8): paint_raw(), paint_splash(), pick_splash_img(), ps4-boot-splash.sh script, show_error_console(), spin_paint(), spin_usleep(), unblank_fb()

### Community 97 - "ps4-e2fsck-arch.sh"
Cohesion: 0.18
Nodes (29): e2_hex(), e2fsck_decide(), e2fsck_probe_fs(), e2fsck_read_prev_health(), e2fsck_splash(), grow_arm_watchdog(), grow_banner(), grow_e2fsck_budget_sec() (+21 more)

### Community 98 - "ps4-fbstatus.sh"
Cohesion: 0.42
Nodes (8): _blit_strip(), _is_splash_noise(), _lock_acquire(), _lock_release(), _pick_from_logs(), _pick_latest_msg(), ps4-fbstatus.sh script, _tail_line()

### Community 99 - "bin/ps4-tray-order-lock.sh"
Cohesion: 0.20
Nodes (21): clear_dock_plugs(), DBUS_SESSION_BUS_ADDRESS, DISPLAY, ensure_kb_tray(), ensure_shortcuts_jwmrc(), ensure_start_easter(), ensure_start_easter_icon(), ensure_stock_applets() (+13 more)

### Community 102 - "ps4-desktop-icon-snap.sh"
Cohesion: 0.42
Nodes (14): do_align_grid(), do_once(), do_status(), do_watch(), ensure_manual_sort(), ensure_xenv(), log(), pointer_busy() (+6 more)

### Community 103 - "ps4-kb-layout.sh"
Cohesion: 0.57
Nodes (7): cmd_set(), cmd_status(), cmd_toggle(), DISPLAY, ensure_kb_tray(), set_tray_icon(), ps4-kb-layout.sh script

### Community 104 - "ps4-linux-fself.sh"
Cohesion: 0.50
Nodes (7): finish(), maybe_eight_entry_fallback(), read_self_u18(), run_create_fself(), run_python_eight_entry_fself(), ps4-linux-fself.sh script, write_stamp()

### Community 106 - "check-unified-log.sh"
Cohesion: 0.83
Nodes (3): bad(), need(), check-unified-log.sh script

### Community 107 - "Ps4KeyboardState"
Cohesion: 0.18
Nodes (11): Ps4KeyboardState, connected, count, intercepted, keys, lights, mods, reserved1 (+3 more)

### Community 109 - "check-logger-only.sh"
Cohesion: 0.60
Nodes (4): bad(), ok(), PATH, check-logger-only.sh script

### Community 110 - "ContextOptions"
Cohesion: 0.05
Nodes (40): ContextOptions, abort_after, binary_name, case_sensitive, count, cout, currentTest, duration (+32 more)

### Community 111 - "ps4-bluetooth-gui.sh"
Cohesion: 0.48
Nodes (6): DISPLAY, ensure_applet(), raise_devices(), ps4-bluetooth-gui.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 112 - "ps4-dualshock-fix.sh"
Cohesion: 0.27
Nodes (7): install_if_src(), fix-bluetooth-ps4.sh script, apply_alias(), DISPLAY, ps4-dualshock-fix.sh script, tv_msg(), ps4-playstation-bt-icons.sh script

### Community 113 - "ps4-xinit-xfce-ubuntu.sh"
Cohesion: 0.29
Nodes (6): DESKTOP_SESSION, GTK_THEME, ps4-xinit-xfce-ubuntu.sh script, XCURSOR_THEME, XDG_CURRENT_DESKTOP, XDG_MENU_PREFIX

### Community 114 - "ps4-linux-legacy-titles.swift"
Cohesion: 0.57
Nodes (6): Config, ftpList(), ftpQuote(), pruneAllLinuxPkgs(), removeTitleDir(), runCurl()

### Community 115 - "Ps4Log"
Cohesion: 0.22
Nodes (5): Ps4Log, Ps4LogLevel, error, info, warn

### Community 116 - "ps4-orbis-capture-pull.sh"
Cohesion: 0.70
Nodes (4): finalize_out(), pull_via_ftp(), pull_via_ssh(), ps4-orbis-capture-pull.sh script

### Community 117 - "lib/ps4-net-failsafe.sh"
Cohesion: 0.40
Nodes (3): ps4_net_has_global_v4(), ps4_net_online_guard(), ps4-net-failsafe.sh script

### Community 118 - "fix-desktop-rightclick-ps4.sh script"
Cohesion: 0.29
Nodes (5): DISPLAY, enable-desktop-icons-failsafe-ps4.sh script, enable-pcmanfm-desktop-keepalive-ps4.sh script, patch_jwmrc(), fix-desktop-rightclick-ps4.sh script

### Community 119 - "ensure-ps4hdd-rw.sh script"
Cohesion: 0.47
Nodes (4): ensure_ps4hdd_rw(), ensure_root_rw(), ensure-ps4hdd-rw.sh script, fix-fstab-remount-ps4.sh script

### Community 120 - "ps4-desktop-ensure.sh"
Cohesion: 0.44
Nodes (10): desktop_procs_up(), desktop_up(), ensure_getty_guardrail(), ensure_language_tray(), gfx_hang_now(), hold_gettys(), machine_overloaded(), ps4-desktop-ensure.sh script (+2 more)

### Community 121 - "ps4-desktop-pre.sh"
Cohesion: 0.52
Nodes (6): _perms_fp(), ps4_boot_prefetch_bg(), _ps4_ensure_tty1_getty_once(), sctl(), ps4-desktop-pre.sh script, step()

### Community 122 - "linux-postinstall/ps4-net-failsafe.sh"
Cohesion: 0.40
Nodes (3): ps4_net_has_global_v4(), ps4_net_online_guard(), ps4-net-failsafe.sh script

### Community 123 - "PS4 Spotify — snap --devmode logs in and plays (Baikal)"
Cohesion: 0.12
Nodes (16): 2026-12-22 14:00 — socket recording at QR login, Blank white window + one-command repair over SSH (2026-12-20), Dead IPv6 = blank "…" window and logins that never complete (2026-12-22), Do not, Graphify / agent, Login fix 2026-12-20 — "Redirecting to browser" did nothing / QR approved on phone, desktop never logs in, No sound from the snap (fixed 2026-12-22, verified by ear), Now vs before — what makes it work, what we got wrong (2026-12-22) (+8 more)

### Community 125 - "generate-boot-splash.py"
Cohesion: 0.30
Nodes (9): _bg_ref(), compose(), fit_w(), load_logo(), main(), save_animated_gif(), soft_key_to_white(), spinner_frame() (+1 more)

### Community 126 - "ps4-blueman-backend.sh"
Cohesion: 0.47
Nodes (5): DISPLAY, ensure_no_dock_tray(), ps4-blueman-backend.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 127 - "ps4-bt-autoreconnect.sh"
Cohesion: 0.70
Nodes (4): bond_ok(), is_sony_pad(), log(), ps4-bt-autoreconnect.sh script

### Community 128 - "ps4-cursor.sh"
Cohesion: 0.40
Nodes (5): DISPLAY, ELECTRON_OZONE_PLATFORM_HINT, heal_cursor_state_db(), ps4-cursor.sh script, XDG_RUNTIME_DIR

### Community 129 - "ps4-hdmi-space-enter.sh"
Cohesion: 0.60
Nodes (4): apply(), DISPLAY, fire(), ps4-hdmi-space-enter.sh script

### Community 130 - "ps4-tray-lightshot.sh"
Cohesion: 0.40
Nodes (4): DBUS_SESSION_BUS_ADDRESS, DISPLAY, ps4-tray-lightshot.sh script, XDG_RUNTIME_DIR

### Community 131 - "ps4-tray-shortcut.sh"
Cohesion: 0.50
Nodes (4): _bg(), DISPLAY, ps4-tray-shortcut.sh script, XDG_RUNTIME_DIR

### Community 132 - "restore-jwm-safe-default-ps4.sh"
Cohesion: 0.57
Nodes (6): is_good_jwmrc(), pick_source(), restore_desktop_ui(), restore_tray_icons(), safe_cp(), restore-jwm-safe-default-ps4.sh script

### Community 133 - "Equatable"
Cohesion: 0.15
Nodes (10): GrowState, done, failed, needed, running, skipAlready, unknown, GrowStatusInfo (+2 more)

### Community 134 - "ps4-fix-permissions.sh script"
Cohesion: 0.39
Nodes (6): fix-psxita-permissions-ps4.sh script, ensure_dir(), log(), own(), ps4-fix-permissions.sh script, write_xserverrc()

### Community 136 - "AssertData"
Cohesion: 0.14
Nodes (13): addAssert(), addFailedAssert(), AssertData::AssertData(), StringContains, content, isContains, Contains, string (+5 more)

### Community 137 - "check-baikal-screenshot-never-again.sh"
Cohesion: 0.83
Nodes (3): die(), ok(), check-baikal-screenshot-never-again.sh script

### Community 138 - "check-boot-order.sh"
Cohesion: 0.83
Nodes (3): die(), ok(), check-boot-order.sh script

### Community 139 - "enable-desktop-icon-align-ps4.sh"
Cohesion: 0.83
Nodes (3): install_fm_actions(), patch_jwmrc(), enable-desktop-icon-align-ps4.sh script

### Community 140 - "enable-kb-tray-ps4.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_jwmrc(), enable-kb-tray-ps4.sh script

### Community 141 - "enable-tray-order-ps4.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_jwmrc(), enable-tray-order-ps4.sh script

### Community 142 - "enable-tray-uniform-lightshot-ps4.sh"
Cohesion: 0.83
Nodes (3): _cpsame(), mk48(), enable-tray-uniform-lightshot-ps4.sh script

### Community 143 - "harden-psxitarch-stability-ps4.sh script"
Cohesion: 0.33
Nodes (3): harden-psxitarch-stability-ps4.sh script, install-discord-0.0.45-ps4.sh script, install-discord-safe-ps4.sh script

### Community 144 - "ps4-blueman-manager-wrap.sh"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-blueman-manager-wrap.sh script, XDG_RUNTIME_DIR

### Community 146 - "ps4-hdmi-mode-bounce.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, log(), ps4-hdmi-mode-bounce.sh script

### Community 148 - "ps4-kb-tray.sh"
Cohesion: 0.50
Nodes (4): alive(), DISPLAY, ps4-kb-tray.sh script, XDG_RUNTIME_DIR

### Community 149 - "ps4-lan-tray.sh"
Cohesion: 0.67
Nodes (3): alive(), ps4-lan-tray.sh script, XDG_RUNTIME_DIR

### Community 150 - "ps4-lightshot-tray.sh"
Cohesion: 0.67
Nodes (3): alive(), ps4-lightshot-tray.sh script, XDG_RUNTIME_DIR

### Community 152 - "ps4-orbis-reboot.sh"
Cohesion: 0.83
Nodes (3): _log(), ps4-orbis-reboot.sh script, sysw()

### Community 153 - "ps4-tray-apply.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_one(), ps4-tray-apply.sh script

### Community 154 - "ps4-wifi-gui.sh"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-wifi-gui.sh script, XDG_RUNTIME_DIR

### Community 155 - "ps4-wifi-tray.sh"
Cohesion: 0.67
Nodes (3): alive(), ps4-wifi-tray.sh script, XDG_RUNTIME_DIR

### Community 156 - "restore-jwm-start-menu-ps4.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_one(), restore-jwm-start-menu-ps4.sh script

### Community 157 - "github"
Cohesion: 0.40
Nodes (4): github, graphify, /home/psxita/.cursor/mcp-wrappers/ps4-github-mcp.sh, /Users/Shared/dev/ps4-linux-pro/scripts/ps4-graphify-mcp.sh

### Community 158 - "check-kb-tray-glyphs.sh"
Cohesion: 0.83
Nodes (3): check_applet(), check_normalizer(), check-kb-tray-glyphs.sh script

### Community 167 - "ps4-boot-watchdog-arch.sh"
Cohesion: 1.00
Nodes (3): hard_reboot_orbis(), ps4-boot-watchdog-arch.sh script, wlog()

### Community 176 - "test-boot-paths-ensure.sh"
Cohesion: 0.24
Nodes (8): bad(), ok(), check-boot-health-write.sh script, PS4_BOOT_LOG, PS4_BOOT_LOG_DATA, PS4_BOOT_LOG_HDD, PS4_LOCK_DIR, test-boot-paths-ensure.sh script

### Community 241 - "ArchGrowLogic.h"
Cohesion: 0.21
Nodes (6): ClampArchGb(), DesiredArchGbFromPending(), FormatGrowStatusBody(), GrowFlagAction(), ShouldArmGrow(), SizeSoTGbToWrite()

### Community 243 - "OrbisSystemServiceStatusLite"
Cohesion: 0.29
Nodes (7): OrbisSystemServiceStatusLite, event_num, is_cpu_mode7_cpu_normal, is_game_live_streaming_on_air, is_in_background_execution, is_out_of_vr_play_area, is_system_ui_overlaid

### Community 244 - "LinuxDiskCache"
Cohesion: 0.10
Nodes (18): LinuxDiskCache, activeSlot, archLogicalBytes, archOnDiskBytes, archSlotReady, fsProbeOk, kPath, loadedFromCache (+10 more)

### Community 245 - "ps4-x-input-watchdog.sh"
Cohesion: 0.51
Nodes (10): gfx_hang_seen(), kill_wine_heavy(), log(), machine_overloaded(), recover_once(), request_soft_reboot(), ps4-x-input-watchdog.sh script, soft_reboot_allowed() (+2 more)

### Community 247 - "sys"
Cohesion: 0.18
Nodes (9): _doc_paths(), _ensure_graphify(), main(), merge_markdown_graph(), rebuild_fts(), _rel(), _title(), main() (+1 more)

### Community 248 - "LinuxInstallState"
Cohesion: 0.11
Nodes (17): LinuxInstallLevel, None, Partial, Ready, LinuxInstallState, activeSlot, archImgPath, archImgSizeGb (+9 more)

### Community 249 - "InitramfsCatalogEntry"
Cohesion: 0.14
Nodes (14): InitramfsCatalogEntry, expectedBytes, fileName, id, kernelIds, maxBytes, minBytes, recommended (+6 more)

### Community 250 - "ps4-mac-ssh.sh"
Cohesion: 0.30
Nodes (14): ps4_scp_to(), ps4_ssh_bash_stdin(), ps4_ssh_control_sock(), ps4_ssh__key_opts(), ps4_ssh_master_check(), ps4_ssh_master_close(), ps4_ssh_master_ensure(), ps4_ssh__parse_linux_uptime() (+6 more)

### Community 251 - "ps4-desktop-boot-sound.sh"
Cohesion: 0.61
Nodes (8): already_played(), boot_id(), do_once(), log(), mark_played(), play_file(), resolve_sound(), ps4-desktop-boot-sound.sh script

### Community 252 - "ConsoleReporter"
Cohesion: 0.11
Nodes (7): ConsoleReporter, currentSubcaseLevel, hasLoggedCurrentTestStart, subcasesStack, tc, Whitespace, nrSpaces

### Community 254 - "macos-ps4-vnc-tunnel.sh"
Cohesion: 0.52
Nodes (6): port_busy(), rfb_ok(), rsh(), macos-ps4-vnc-tunnel.sh script, tunnel_port(), tunnel_up()

### Community 256 - "ps4-boot-handler.sh"
Cohesion: 0.26
Nodes (22): ps4_boot_archive_ready(), ps4_boot_catch(), ps4_boot_classify(), ps4_boot_fail(), ps4_boot_fail_halt(), ps4_boot_find_archive(), ps4_boot_handler_health(), ps4_boot_handler_log() (+14 more)

### Community 257 - "fcntl"
Cohesion: 0.23
Nodes (9): build_cq_read_req(), cq_exec(), ensure_icc_node(), I2cSmbusData, I2cSmbusIoctlData, IccCmd, main(), read_one() (+1 more)

### Community 258 - ".swiftlint.yml"
Cohesion: 0.08
Nodes (24): cyclomatic_complexity, error, warning, disabled_rules, excluded, file_length, error, warning (+16 more)

### Community 260 - "ps4-desktop-polish.sh"
Cohesion: 0.80
Nodes (4): run_once(), sctl(), ps4-desktop-polish.sh script, step()

### Community 261 - "check-tray-dock-forbid.sh"
Cohesion: 0.83
Nodes (3): deny(), need(), check-tray-dock-forbid.sh script

### Community 262 - "ArchGrowLogic"
Cohesion: 0.23
Nodes (4): ArchGrowLogic, FlagAction, unlink, write

### Community 263 - "check-ps4-cec-prebuild.sh script"
Cohesion: 0.31
Nodes (6): build-neocine-mts-cec.sh script, fail(), check-ps4-cec-cq-ro.sh script, fail(), ok(), check-ps4-cec-prebuild.sh script

### Community 264 - "Graphics::DrawText"
Cohesion: 0.23
Nodes (11): FontSize, height, width, Graphics::DrawText(), Graphics::DrawTextContainer(), Graphics::GetTextSize(), Graphics::InitTypefaces(), Graphics::LoadPNG() (+3 more)

### Community 265 - "TestCase"
Cohesion: 0.21
Nodes (8): fileOrderComparator(), getRegisteredTests(), nameOrderComparator(), regTest(), setTestSuite(), suiteOrderComparator(), TestCase::TestCase(), TestSuite::operator*()

### Community 266 - "PS4 tray — source of truth"
Cohesion: 0.14
Nodes (13): Desired order (L→R), Fluent / Segoe Fluent look (2026-12-18), Golden restore (when Start/tray breaks), Language EN/UA glyphs, Layout, Model (2026-12-18): shortcuts + live language + Fluent icons, NEVER-AGAIN: foreign Dock icons, One file (+5 more)

### Community 267 - "ps4-linux-cursor-export-auth.py"
Cohesion: 0.24
Nodes (10): _aes_cbc_decrypt_v10(), _aes_cbc_encrypt_v10(), connect(), _decode_mac_safe_storage(), _encode_linux_safe_storage(), export_auth(), import_auth(), _mac_keychain_password() (+2 more)

### Community 268 - "ps4-boot-watchdog.sh"
Cohesion: 0.44
Nodes (8): force_reboot(), health_failed(), PATH, ps4_wd_cancelled(), ps4_wd_should_handoff(), ps4_wd_sleep(), ps4-boot-watchdog.sh script, wlog()

### Community 269 - "LinuxBootConfigLite.cpp"
Cohesion: 0.06
Nodes (46): DistroKind, Psxitarch, Ubuntu, LinuxBootConfig::BuildBootargs(), LinuxBootConfig::DistroFromId(), LinuxBootConfig::DistroId(), LinuxBootConfig::DistroLabel(), LinuxBootConfig::InstallModeLabel() (+38 more)

### Community 270 - "._prepare"
Cohesion: 0.20
Nodes (5): align_up(), SignedElfExInfo, SignedElfFile, SignedElfMetaFooter, SignedElfNpdrmControlBlock

### Community 271 - "IsNaN"
Cohesion: 0.40
Nodes (3): IsNaN, flipped, value

### Community 274 - "check-arch-grow-contract.sh"
Cohesion: 0.29
Nodes (6): need(), _resolve_in(), run_grow_resolve_tests(), check-arch-grow-contract.sh script, need(), check-arch-grow-meta-sync.sh script

### Community 275 - "ps4-kb-tray-boot-prep.sh"
Cohesion: 0.50
Nodes (8): glyph_bad(), install_golden_bins(), install_one(), log(), need_prerender(), normalize_jwmrc_startup(), prerender_glyphs(), ps4-kb-tray-boot-prep.sh script

### Community 276 - "Utility::ReadTextFile"
Cohesion: 0.41
Nodes (10): applyDistroFromMeta(), applyDurableArchImageGb(), DetectLinuxInstallOnHdd(), fillReadyFromMetaStatus(), installStatusIndicatesComplete(), metaLooksComplete(), mirrorInstallMeta(), readFirstExistingText() (+2 more)

### Community 277 - "ps4-restore-desktop-all-ps4.sh"
Cohesion: 0.35
Nodes (12): download(), mount_hdd(), need_root(), phase_apps(), phase_base(), phase_downloads(), phase_store(), phase_ui() (+4 more)

### Community 278 - "check-desktop-refresh-heal.sh script"
Cohesion: 0.27
Nodes (9): forbid(), need(), check-desktop-refresh-heal.sh script, bad(), run_case(), check-kb-tray-restart-policy.sh script, deny(), need() (+1 more)

### Community 282 - "bin/ps4-ui-boot-heal.sh"
Cohesion: 0.27
Nodes (19): cache_get(), cache_write_line(), cmd_boot(), cmd_cache(), cmd_check(), expired(), file_size(), heal_helpers() (+11 more)

### Community 283 - "macos-ps4-hdmi-mode-bounce.sh"
Cohesion: 0.42
Nodes (10): collect_hosts(), discover_ssh_target(), host_role(), log(), port_open(), _port_probe(), macos-ps4-hdmi-mode-bounce.sh script, ssh_probe() (+2 more)

### Community 284 - "check-boot-log-sot.sh"
Cohesion: 0.52
Nodes (6): bad(), forbid(), need(), PATH, say(), check-boot-log-sot.sh script

### Community 287 - "SovereigntyReport"
Cohesion: 0.17
Nodes (11): DownloadResult, bytesWritten, error, ok, SovereigntyReport, activeId, bytes, ok (+3 more)

### Community 288 - "PS4 Arch boot speed map"
Cohesion: 0.15
Nodes (12): 10× plan status, Acceptance, Boot C evidence (SSH live), Boot I — next cuts (ranked, 2026-12-18 09:57), Discoveries log, Init (dmesg), Polish regression (Boot C), PS4 Arch boot speed map (+4 more)

### Community 289 - "BootDisplayMode"
Cohesion: 0.28
Nodes (11): BootDisplayMode, Animation, HdmiLogs, BuildBootargs(), CmdlineSuffix(), CommonBootargsBase(), FileToken(), FromVerboseBootFlag() (+3 more)

### Community 291 - "SubcaseSignature"
Cohesion: 0.15
Nodes (7): Subcase, m_entered, m_signature, SubcaseSignature, m_file, m_line, m_name

### Community 292 - "ps4-hdmi-recover-now.sh"
Cohesion: 0.67
Nodes (3): DISPLAY, log(), ps4-hdmi-recover-now.sh script

### Community 293 - "ps4-tray-clock-font.sh"
Cohesion: 0.38
Nodes (10): cmd_get(), cmd_install_apple(), cmd_list(), cmd_seed_default(), cmd_set(), ensure_user_conf_dir(), read_kv(), ps4-tray-clock-font.sh script (+2 more)

### Community 294 - "ps4-disk-space.py"
Cohesion: 0.26
Nodes (9): arch_img_bytes(), df_line(), DiskSpace, grow_stamp(), grow_status(), human(), main(), run() (+1 more)

### Community 295 - "bin/ps4-kb-layout.sh"
Cohesion: 0.57
Nodes (7): cmd_set(), cmd_status(), cmd_toggle(), DISPLAY, ensure_kb_tray(), set_tray_icon(), ps4-kb-layout.sh script

### Community 297 - "PS4-BOOT-STATE.md"
Cohesion: 0.18
Nodes (6): Application market — Software (Arch apps), Deploy scripts from Mac (small bundle only), Discord 1.0.176 (2026-12-22, proven: login screen on HDMI), One command, Per-app recipes (what worked on hardware), PS4 desktop restore — downloads on the console

### Community 298 - "ps4-disk-space.py"
Cohesion: 0.23
Nodes (5): already_running(), current_label(), KbTray, main(), resolve_icon()

### Community 299 - "ps4-start-menu-easter.sh"
Cohesion: 0.50
Nodes (4): DISPLAY, HOME, ps4-start-menu-easter.sh script, win_ids()

### Community 301 - "LinuxLoaderView::UpdateSubScreen"
Cohesion: 0.08
Nodes (14): LinuxLoaderView::BuildAdvancedLine(), LinuxLoaderView::BuildMenuParts(), LinuxLoaderView::MaxAllowedArchGb(), LinuxLoaderView::MinAllowedArchGb(), LinuxLoaderView::RenderSubScreen(), LinuxLoaderView::SeedManualArchGbText(), LinuxLoaderView::UpdateSubScreen(), MenuGeom (+6 more)

### Community 302 - "ps4-start-easter-egg.sh"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-start-easter-egg.sh script, XDG_RUNTIME_DIR

### Community 303 - "ps4-start-tray.sh"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-start-tray.sh script, XDG_RUNTIME_DIR

### Community 304 - "bin/restore-jwm-safe-default-ps4.sh"
Cohesion: 0.57
Nodes (6): is_good_jwmrc(), pick_source(), restore_desktop_ui(), restore_tray_icons(), safe_cp(), restore-jwm-safe-default-ps4.sh script

### Community 305 - "ps4-pcmanfm-desktop-keepalive.sh"
Cohesion: 0.47
Nodes (8): bump_pcmanfm_priority(), clear_stale_failsafe_lock(), desktop_map_ok(), heal_once_bounded(), pcmanfm_desktop_pids(), ps4-pcmanfm-desktop-keepalive.sh script, spawn_watch(), watch_alive()

### Community 308 - "PS4 Boot logs (HDMI console) — how it works"
Cohesion: 0.17
Nodes (12): Anim mode (unchanged), Arch.img size SoT (100 → 150G) on UFS, Files, How HDMI + logger should initialize (logs product), NEVER-AGAIN (logs), Policy (unified logger owns HDMI), PS4 Boot logs (HDMI console) — how it works, Quick verify (after Boot logs boot) (+4 more)

### Community 309 - "bin/ps4-tray-shortcut.sh"
Cohesion: 0.50
Nodes (4): _bg(), DISPLAY, ps4-tray-shortcut.sh script, XDG_RUNTIME_DIR

### Community 310 - ".detect"
Cohesion: 0.29
Nodes (3): LinuxInstallDetectLogic, LinuxInstallInputs, LinuxInstallPaths

### Community 311 - "wow-forever-potato-config.sh"
Cohesion: 0.50
Nodes (4): SEED_ONLY, SETS, wow-forever-potato-config.sh script, upsert()

### Community 312 - "MN864729 CEC TX — guess map (no UART)"
Cohesion: 0.17
Nodes (11): Allowed without UART, Best current guess (honest), Driver module params (`ps4_cec.ko`), Forbidden without UART proof, Guess workflow without UART, Hypotheses ranked (what to guess next), Mental model, MN864729 CEC TX — guess map (no UART) (+3 more)

### Community 314 - "ps4-cec-instigate-safe.sh script"
Cohesion: 0.24
Nodes (7): ps4-cec-cq-ro-probe.sh script, die(), ps4-cec-instigate-safe.sh script, step(), die(), ps4-cec-tx-fill-probe.sh script, ps4-hdmi-cec-probe.sh script

### Community 317 - "check-desktop-refresh-no-move.sh"
Cohesion: 0.83
Nodes (3): forbid(), need(), check-desktop-refresh-no-move.sh script

### Community 319 - "ps4-start-tray-applet.py"
Cohesion: 0.26
Nodes (5): already_running(), first_file(), main(), StartTray, win_ids()

### Community 320 - "check-x-input-watchdog-no-boot-reboot.sh"
Cohesion: 0.81
Nodes (6): err(), pass(), run_iso_test(), run_load_test(), run_wd_test(), check-x-input-watchdog-no-boot-reboot.sh script

### Community 321 - "KernelDownload.cpp"
Cohesion: 0.25
Nodes (17): Activate(), ActiveId(), appendUnique(), copyFile(), DownloadAndActivate(), DownloadEntry(), idFromFileName(), ListOptions() (+9 more)

### Community 322 - "RemoteCheck"
Cohesion: 0.21
Nodes (7): LinuxBootStackLogic, RemoteCheck, .initramfsPresent, .initramfsSizeOk, .kernelPresent, .kernelSizeOk, .readyForLaunch

### Community 323 - "ps4-cec-tv-switch.sh"
Cohesion: 0.83
Nodes (3): die(), run(), ps4-cec-tv-switch.sh script

### Community 324 - "ps4-tray-sot.py"
Cohesion: 0.42
Nodes (7): apply_order(), cmd_list(), find_conf(), main(), parse_conf(), set_enabled(), write_conf()

### Community 326 - "WoW Forever → playable 30+ FPS on PS4 Arch (Baikal Pro)"
Cohesion: 0.17
Nodes (12): Auto re-apply after updates (2026-12-21, proven on HW), Battle.net auto-close is event-driven too (2026-12-22, proven), Black client → hard freeze (2026-12-18, proven), Console probe (2026-12-17), Freeze 2026-12-22 23:26 — root cause: our stability guard killed earlyoom (2026-12-23, journal), Key external references, Reality check (this box), Repo follow-ups (todo) (+4 more)

### Community 328 - "fix-jwm-console-ps4.sh script"
Cohesion: 0.50
Nodes (3): fix-hidepid-ps4.sh script, sanitize_jwmrc(), fix-jwm-console-ps4.sh script

### Community 330 - "check-boot-anim-no-log-leak.sh"
Cohesion: 0.83
Nodes (3): forbid(), need(), check-boot-anim-no-log-leak.sh script

### Community 331 - "Graphics::Graphics"
Cohesion: 0.18
Nodes (3): Graphics::Graphics(), Graphics::SwapBuffer(), Graphics::WaitFlip()

### Community 332 - "check-pcmanfm-desktop-keepalive.sh"
Cohesion: 0.83
Nodes (3): bad(), ok(), check-pcmanfm-desktop-keepalive.sh script

### Community 333 - "MainMenuAction"
Cohesion: 0.10
Nodes (19): MainMenuAction, Advanced, BootDisplay, BootSlot, Distro, Initramfs, InstallGb, InstallMode (+11 more)

### Community 334 - "Image"
Cohesion: 0.18
Nodes (11): Image, channels, height, img, use_alpha, width, Graphics::DrawPNG(), Graphics::DrawRectangle() (+3 more)

### Community 335 - "lint-all.sh script"
Cohesion: 0.19
Nodes (9): balance_py(), check_file(), check-init-ash-syntax.sh script, PATH, lint-all.sh script, PATH, lint-swift-cpp.sh script, PATH (+1 more)

### Community 337 - "ps4-kb-tray-keepalive.sh"
Cohesion: 0.52
Nodes (6): applet_alive(), clear_stale_kb_tray(), DISPLAY, ps4-kb-tray-keepalive.sh script, spawn_kb_tray(), spawn_order_watch()

### Community 346 - "How it **exactly works** (animation boot path)"
Cohesion: 0.18
Nodes (11): Agent rules (Mac), Animation subsystem, Boot animation + init — snapshot (2026-12-19), How it **exactly works** (animation boot path), Initramfs timeline (anim), Post-desktop (when mount succeeds), Root image check (`ps4-e2fsck-arch.sh`), Two HDMI products (never mix) (+3 more)

### Community 347 - "SettingKind"
Cohesion: 0.18
Nodes (11): SettingKind, ApplyRecommended, ArchGb, Info, InstallTarget, Payload, RedetectHardware, SaveBootFiles (+3 more)

### Community 349 - "source-game-launch-ps4.sh"
Cohesion: 0.33
Nodes (5): DISPLAY, LD_LIBRARY_PATH, source-game-launch-ps4.sh script, SteamAppId, SteamGameId

### Community 351 - "Controller::Update"
Cohesion: 0.31
Nodes (4): Controller::ConsumeMenuConfirm(), Controller::SetTextEntryMode(), Controller::TakeTextChar(), Controller::Update()

### Community 352 - "Controller::ReadKeyboardIntoState"
Cohesion: 0.40
Nodes (4): Controller::ReadKeyboardIntoState(), Controller::UpdateTvRemoteHoldConfirm(), hidUsageToDigit(), isTextEntryExclusiveUsage()

### Community 353 - "argparse"
Cohesion: 0.07
Nodes (18): _draw_bold_text(), _font(), main(), render(), content_bbox(), icon_dirs(), main(), normalize() (+10 more)

### Community 354 - "PS4 Baikal Pro — agent never-break guidelines"
Cohesion: 0.20
Nodes (10): Agent live SSH (2026-12-19), Authority, Boot animation session snapshot (2026-12-19), Change discipline, Desktop freeze checklist, FORBIDDEN (will blank HDMI or freeze), Lint gates (must stay green), Mac agent connectivity (2026-12-19) (+2 more)

### Community 355 - "PS4 Arch — safe performance improvements (Baikal Pro)"
Cohesion: 0.22
Nodes (6): Cross-check commands (read-only), Do **not** touch (breaks / false “perf”), Explicit non-goals right now, Live bottlenecks (measured), PS4 Arch — safe performance improvements (Baikal Pro), Recommended next actions (file / next-boot only)

### Community 356 - "PS4 Baikal initramfs (`initramfs.cpio.gz`)"
Cohesion: 0.20
Nodes (9): Boot sequence (how this file should run), HDMI + logger inside the initramfs, How it is built, How to inspect a packed image, Install / boot branches after UFS, NEVER-AGAIN, PS4 Baikal initramfs (`initramfs.cpio.gz`), What is inside (product pack) (+1 more)

### Community 357 - "PS4 Linux — standalone homebrew PKG"
Cohesion: 0.20
Nodes (9): Build the PKG (Mac, once), Debug log (FTP), Icon art, IDs (pre-release 0.7), Install + run on PS4, PS4 Linux — standalone homebrew PKG, Source, What the app does (+1 more)

### Community 358 - ".MenuConfirmButton"
Cohesion: 0.33
Nodes (4): Controller::GetMenuBackPressed(), Controller::GetMenuConfirmPressed(), Controller::KeycodeToPadButton(), Controller::PulseMenuConfirm()

### Community 359 - "Ubuntu for Baikal (multi-slot)"
Cohesion: 0.20
Nodes (9): Build the archive (Mac), Disk cache (Orbis app), Disk model, First-boot postinstall, Hardware staging (2026-12-16), Install modes (PS4 Linux app), Kernel / Mesa notes, Sync / upload (+1 more)

### Community 360 - "drawMenuRow"
Cohesion: 0.20
Nodes (4): drawMenuRow(), SettingsView::RebuildMainMenu(), SettingsView::RenderMainList(), SettingsView::RenderPickerList()

### Community 361 - "LinuxInstallState"
Cohesion: 0.27
Nodes (7): LinuxInstallLevel, none, partial, ready, LinuxInstallState, .isPartial, .isReady

### Community 362 - "PS4 Arch optimize playbook (Baikal Pro)"
Cohesion: 0.22
Nodes (9): Changelog, Community sources (researched 2026-12-18), Cross-check commands (read-only), Forbidden “optimizations” (will hurt more than help), Memory policy (hard), Post-download checklist (printable), PS4 Arch optimize playbook (Baikal Pro), Reality map (what actually binds) (+1 more)

### Community 363 - "PS4 Linux — “failed to launch payload” (0x1) / instant power-off"
Cohesion: 0.22
Nodes (8): 1. Do this before the next attempt, 2. Launch method (important), 3. VRAM must match payload, 4. After power-off on second attempt, 5. When FTP is on again (Mac), 6. What 0x1 usually means, 7. Internal install (no USB), PS4 Linux — “failed to launch payload” (0x1) / instant power-off

### Community 364 - "ps4-start-easter-egg.c"
Cohesion: 0.06
Nodes (26): already_running(), EasterX, _fix_xauth(), geom_is_root_menu(), load_rgba(), main(), resolve_icon(), already_running() (+18 more)

### Community 365 - "Ubuntu-style desktop on Arch (psxitarch)"
Cohesion: 0.22
Nodes (8): Copy from Mac without SSH or FTP, Full GNOME (optional, heavy), Manual (pacman), One-shot script (from Linux), PS4 launcher app, Recommended (PS4 hardware), Related, Ubuntu-style desktop on Arch (psxitarch)

### Community 366 - "PS4 Pro (Baikal) “no signal” postmortem — 2026-12-15"
Cohesion: 0.22
Nodes (8): Boot-speed notes (Pro), Causal chain (Pro / Baikal / Gladius), PS4 Pro (Baikal) “no signal” postmortem — 2026-12-15, Required HDMI order (never invert), Round 2 — order (still no-signal after acpi revert), Screenshot triage — 2026-12-15 evening (Boot logs), What must never happen again, What the logs proved

### Community 368 - "macos-ps4-spotify.sh"
Cohesion: 0.35
Nodes (9): PS4_SSH_USER, macos-ps4-hdmi-screenshot.sh script, remote_fix(), remote_start(), remote_status(), remote_stop(), rsh(), macos-ps4-spotify.sh script (+1 more)

### Community 369 - "PS4 UI — screenshot, then validate (internal hard rule)"
Cohesion: 0.25
Nodes (7): After any heal, Forbidden, How to capture, PS4 UI — screenshot, then validate (internal hard rule), Report, Validate against the PNG (checklist), When (mandatory)

### Community 370 - "Repair corrupted `Arch.img` (psxitarch)"
Cohesion: 0.25
Nodes (5): After repair, Option A — fsck on your Mac (keeps the install), Option B — fsck from SSH without X (same console), Option C — fresh install, Repair corrupted `Arch.img` (psxitarch)

### Community 371 - "PS4 Linux — testing"
Cohesion: 0.25
Nodes (7): CI suggestion (GitLab), Coverage map (honest), Keeping build and tests in sync, PS4 Linux — testing, Run everything (Mac), Shell lint and tests (Mac), Unit tests only

### Community 372 - "bin/ps4-bluetooth-gui.sh"
Cohesion: 0.48
Nodes (6): DISPLAY, ensure_applet(), raise_devices(), ps4-bluetooth-gui.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 373 - ".c_str"
Cohesion: 0.12
Nodes (9): Context::setOption(), fill(), filloss(), stringifyBinaryExpr(), StringMakerBase, StringMakerBase<true>, TestCase::operator=(), toStream() (+1 more)

### Community 374 - "psxitarch best practices (this project)"
Cohesion: 0.25
Nodes (8): After `Arch.img` is healthy, Boot / reinstall (community), Default desktop policy, One command on the console, psxitarch best practices (this project), Roll back to stock psxitarch UI, Stability / avoid `dm-0` Buffer I/O freezes, What the apply script does

### Community 375 - "ps4-lightshot-tray-applet.py"
Cohesion: 0.32
Nodes (3): already_running(), LightshotTray, main()

### Community 376 - "Lightshot — always double-check results (hard gate)"
Cohesion: 0.29
Nodes (6): Capture (on this Arch console), Forbidden, Incident reminder (2026-12-16), Lightshot — always double-check results (hard gate), Must-pass checklist (read from the image), When (no excuses)

### Community 377 - "Tiered plan (after download finishes)"
Cohesion: 0.29
Nodes (7): Tier 0 — Do first (zero risk, same session), Tier 1 — Next boot only (file edits / `disable` without `--now`), Tier 2 — Game stack (WoW Forever), Tier 3 — Storage / I/O hygiene, Tier 4 — Mesa / pacman (careful), Tier 5 — Future / kernel-class (document only until proven), Tiered plan (after download finishes)

### Community 379 - "PS4 Pro Baikal — built-in Ethernet (LAN SSH)"
Cohesion: 0.29
Nodes (6): Current status, Do not, PS4 Pro Baikal — built-in Ethernet (LAN SSH), Real fix (kernel), Related, Why userspace cannot “fix” it

### Community 380 - "PS4 Baikal Pro — WORKS / BREAKS (live scoreboard)"
Cohesion: 0.29
Nodes (7): BREAKS / DOES NOT WORK (never again or still broken), Feasibility ladder (nothing impossible — ordered), Notes, Orbis vs Linux HDMI (Bravia Sync / CEC), PS4 Baikal Pro — WORKS / BREAKS (live scoreboard), Why Linux Sync is still incomplete, WORKS (keep forever)

### Community 381 - "DualSense speaker + microphone (and DualShock 4 speaker) over Bluetooth (PS4 Arch, kernel 5.4)"
Cohesion: 0.29
Nodes (6): DualSense speaker + microphone (and DualShock 4 speaker) over Bluetooth (PS4 Arch, kernel 5.4), DualShock 4 (speaker only, same daemon), How it works (protocol, reverse engineered), Side effects and limits, Sources, Use it

### Community 382 - "ps4-win-key.sh"
Cohesion: 0.52
Nodes (6): daemon(), DISPLAY, menu_open(), minimize_all(), ps4-win-key.sh script, toggle()

### Community 383 - "kb-query.sh script"
Cohesion: 0.33
Nodes (4): PATH, kb-query.sh script, PATH, kb-refresh.sh script

### Community 384 - "ps4-wifi-heal.sh"
Cohesion: 0.62
Nodes (6): healed(), log(), ps4-wifi-heal.sh script, wait_netdev(), wifi_fn(), wifi_netdev()

### Community 385 - "DualShock Bluetooth mic / chat audio — goal (Orbis → Arch)"
Cohesion: 0.29
Nodes (6): Arch implementation target (later), DualShock Bluetooth mic / chat audio — goal (Orbis → Arch), Goal, Investigation checklist (Orbis / RE), Related, Why investigate Orbis first

### Community 386 - "PS4 HDMI — TV input switch (PS5 → PS4) recovery"
Cohesion: 0.29
Nodes (6): A — wake bounce (shipped, works), B — bridge status bit (in progress), NEVER-AGAIN (2026-12-22), PS4 HDMI — TV input switch (PS5 → PS4) recovery, To-do queue (user, 2026-12-22: "do all", in this order), What happens (measured 2026-12-22, Baikal Pro, kernel `5.4.247-neocine-1.1-mts-cec`)

### Community 387 - "PS4 homebrew loader patterns"
Cohesion: 0.29
Nodes (6): Logging after unified eboot, Pattern A — unified `eboot.bin` (what we ship), Pattern B — Payload Guest dual FSELF (not used here), Pattern C — split plain ELF (removed), PS4 homebrew loader patterns, Regression guards (Mac tests)

### Community 388 - "Baikal internal Linux — assets and payloads"
Cohesion: 0.29
Nodes (6): Baikal internal Linux — assets and payloads, Console paths (after sync), Mac one-time / refresh, PS4 Linux app (Library), Related, Verify payloads

### Community 389 - "PS4 Linux launcher — ProsperoEden (Switch UI) inspiration"
Cohesion: 0.29
Nodes (6): Build flag, Future (if you want closer parity), Menu select / switch animation (implemented), PS4 Linux launcher — ProsperoEden (Switch UI) inspiration, Reference repos (full UI on GitHub), What we can do on PS4 Linux PKG

### Community 390 - "Session status — 2026-12-19 (works / breaks / results)"
Cohesion: 0.29
Nodes (7): Console right now, Mac lint / test result (this session), Results of the last Boots, Session status — 2026-12-19 (works / breaks / results), What clearly works, What does not work (or is not proven), What to do next (when you want it)

### Community 391 - "int64_t"
Cohesion: 0.38
Nodes (6): AddMb(), BytesForGb(), ImageSizeGb(), NeedsExtend(), OldBlocks(), UfsExtendSeekOffset()

### Community 392 - "bin/ps4-blueman-backend.sh"
Cohesion: 0.47
Nodes (5): DISPLAY, ensure_no_dock_tray(), ps4-blueman-backend.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 394 - "SettingsView::SettingsView"
Cohesion: 0.33
Nodes (4): ApplyRecommendedDefaults(), SettingsView::ApplyPickerChoice(), SettingsView::ApplyRecommended(), SettingsView::SettingsView()

### Community 397 - "PS4 agent live heal — discipline (NEVER-AGAIN 2026-12-19)"
Cohesion: 0.33
Nodes (5): Default (no explicit user allow that turn), If user allows live heal, PS4 agent live heal — discipline (NEVER-AGAIN 2026-12-19), Repo-side work, Required wording when wrong

### Community 398 - "PS4 HDD / Arch root — always full read-write"
Cohesion: 0.33
Nodes (5): Agent ops, Forbidden, Forever rule, PS4 HDD / Arch root — always full read-write, Required

### Community 399 - "Lightshot — before AND after (instruction fidelity)"
Cohesion: 0.33
Nodes (5): Capture, Compare checklist (read both images), Forbidden, Lightshot — before AND after (instruction fidelity), When

### Community 400 - "Lightshot / HDMI — record motion, don’t guess snappiness"
Cohesion: 0.33
Nodes (5): Forbidden, Lightshot / HDMI — record motion, don’t guess snappiness, Record (Arch console — ffmpeg x11grab), Review (you must do this), When (mandatory)

### Community 401 - "ps4-free-memory.sh"
Cohesion: 0.60
Nodes (5): avail_mb(), free_mb(), is_protected(), say(), ps4-free-memory.sh script

### Community 402 - "PS4 network fail-safe (never-again)"
Cohesion: 0.33
Nodes (5): Agent ops on a live console, Allowed, Forbidden while any global IPv4 exists (or SSH may be up), PS4 network fail-safe (never-again), Shared helpers

### Community 404 - "PS4 Linux — never leave input blocked"
Cohesion: 0.33
Nodes (5): Agent ops, Forbidden, Incident (2026-12-18), PS4 Linux — never leave input blocked, Required forever

### Community 405 - "PS4 Linux — never freeze (internal hard rule)"
Cohesion: 0.33
Nodes (5): Freeze-class actions — FORBIDDEN unless user explicitly requires that risk, Input must stay recoverable, PS4 Linux — never freeze (internal hard rule), Required agent discipline, Safe by default

### Community 406 - "Tray icons — uniform render (hard)"
Cohesion: 0.33
Nodes (5): Forbidden, Language EN/UA — NEVER FILL-normalize (NEVER-AGAIN 2026-12-18), Language toggle — never reload tray, Tray icons — uniform render (hard), Uniform size / scale (shortcuts only)

### Community 407 - "Safe wins (ranked)"
Cohesion: 0.33
Nodes (6): A. Free RAM / CPU for games (highest impact, lowest risk), B. Memory / swap (within existing safety caps), C. Desktop / compositor cost, D. Gaming stack (see WoW doc), E. Storage hygiene, Safe wins (ranked)

### Community 408 - "view"
Cohesion: 0.40
Nodes (5): size_type, view, capacity, ptr, size

### Community 409 - "PS4 internal Linux — automated (no rescue shell typing)"
Cohesion: 0.33
Nodes (5): First-time note, On the console, One command (PS4 on GoldHEN FTP, `10.0.1.7`), Options, PS4 internal Linux — automated (no rescue shell typing)

### Community 410 - "Remote control PS4 Linux from Mac"
Cohesion: 0.33
Nodes (6): Daily commands, Live desktop stream (x11vnc → macOS Screen Sharing), On PS4 OS (optional), One-time bootstrap (5 minutes), Remote control PS4 Linux from Mac, Ubuntu look (after SSH works)

### Community 411 - "SyncArchPreserveDecision"
Cohesion: 0.29
Nodes (6): SyncArchPreserveDecision, explicitWipe, noArchOnConsole, preserveInstalled, removePartialOnly, SyncArchPreserveLogic

### Community 412 - "PS4 Arch kernel panic — 2026-12-15 (swap / OOM)"
Cohesion: 0.33
Nodes (5): After reboot into Arch, Journal evidence (previous boot `-1`, ended ~02:40 CET), Prevention (in repo), PS4 Arch kernel panic — 2026-12-15 (swap / OOM), Update 2026-12-20 — bounded 2 GiB disk swap allowed

### Community 413 - "PS4 tray — back to stock (2026-12-22)"
Cohesion: 0.33
Nodes (5): Layout (first pass, 07:41), PS4 tray — back to stock (2026-12-22), Update 13:53 — stock applets back + Wi-Fi button (user: "restore original tray services"), Where it is enforced (all updated, repo + `assets/psxitarch-safe-default/bin` + console + HDD), Why the date/time disappeared and never came back

### Community 414 - "Unified logging (Ps4Log)"
Cohesion: 0.33
Nodes (5): APIs, Migration, One line format (SoT), Rules, Unified logging (Ps4Log)

### Community 415 - "Shared Mac git (`oleh` + `Apple`)"
Cohesion: 0.33
Nodes (5): Dubious ownership (`oleh` on Apple-owned tree), Git identity (both users), Shared file ownership (recommended once, admin), Shared Mac git (`oleh` + `Apple`), SSH (GitHub Boobuh)

### Community 416 - "Ranked levers (do in this order)"
Cohesion: 0.33
Nodes (6): 1. Memory headroom (non-negotiable), 2. Graphics API / Wine stack, 3. In-game / Config.wtf “potato Forever” (biggest FPS wins), 4. Runtime hygiene, 5. Optional later experiments (higher risk / effort), Ranked levers (do in this order)

### Community 417 - "fix-bluetooth-ps4.sh script"
Cohesion: 0.50
Nodes (3): install_if_src(), fix-bluetooth-ps4.sh script, ps4-playstation-bt-icons.sh script

### Community 418 - ""Your 3D accelerator card is not supported" from the WoW Forever icon (2026-12-20)"
Cohesion: 0.33
Nodes (6): Login via Battle.net Play (2026-12-21, proven on TV), NEVER-AGAIN: `PS4_WOW_LLVM=1` crashes Wow at device create (2026-12-21, build 71542) — cause: shim LLVM, see 2026-12-22 below, Root cause from RADV hang dump: SET_PREDICATION wedges the CP (2026-12-20 21:49), Safe-flag run + ring dump (2026-12-20 21:13), Sidecar never loaded until 2026-12-20 → first real sidecar run also hangs, "Your 3D accelerator card is not supported" from the WoW Forever icon (2026-12-20)

### Community 419 - "ps4-arch-software.sh"
Cohesion: 0.40
Nodes (4): DBUS_SESSION_BUS_ADDRESS, DISPLAY, ps4-arch-software.sh script, XDG_RUNTIME_DIR

### Community 420 - "bin/ps4-bt-autoreconnect.sh"
Cohesion: 0.70
Nodes (4): bond_ok(), is_sony_pad(), log(), ps4-bt-autoreconnect.sh script

### Community 421 - "bluetooth-golden/bin/ps4-tray-shortcut.sh"
Cohesion: 0.50
Nodes (4): _bg(), DISPLAY, ps4-tray-shortcut.sh script, XDG_RUNTIME_DIR

### Community 423 - "bin/restore-bluetooth-golden-ps4.sh"
Cohesion: 0.60
Nodes (4): install_one(), pick_golden(), PS4_BT_GOLDEN_ICONS, restore-bluetooth-golden-ps4.sh script

### Community 424 - "linux-postinstall/restore-bluetooth-golden-ps4.sh"
Cohesion: 0.60
Nodes (4): install_one(), pick_golden(), PS4_BT_GOLDEN_ICONS, restore-bluetooth-golden-ps4.sh script

### Community 425 - "MenuItem"
Cohesion: 0.33
Nodes (5): MenuItem, kind, selectable, subtitle, title

### Community 427 - "Arch grow ↔ install meta — NEVER-AGAIN (2026-12-18)"
Cohesion: 0.40
Nodes (4): Arch grow ↔ install meta — NEVER-AGAIN (2026-12-18), Checks, Forbidden, Required forever

### Community 428 - "Boot display — two HDMI products, one log stack (NEVER-AGAIN)"
Cohesion: 0.40
Nodes (4): Architecture, Boot display — two HDMI products, one log stack (NEVER-AGAIN), Forbidden, Required

### Community 429 - "Boot env + HDMI output (NEVER-AGAIN 2026-12-19)"
Cohesion: 0.40
Nodes (4): Boot env + HDMI output (NEVER-AGAIN 2026-12-19), Check, Forbidden, Required

### Community 430 - "Desktop Refresh UI — heal language/clock/RMB (NEVER-AGAIN)"
Cohesion: 0.40
Nodes (4): Desktop Refresh UI — heal language/clock/RMB (NEVER-AGAIN), Forbidden, Gates, Required

### Community 431 - "Desktop icons — Refresh must not move them (NEVER-AGAIN)"
Cohesion: 0.40
Nodes (4): Check, Desktop icons — Refresh must not move them (NEVER-AGAIN), Forbidden, Required

### Community 432 - "HDMI no-signal — NEVER ask to unplug the cable"
Cohesion: 0.40
Nodes (4): Agent rules, Forbidden (still), HDMI no-signal — NEVER ask to unplug the cable, Required recovery (proven 2026-12-16)

### Community 433 - "Initramfs `/proc` `/sys` + splash order (never-again)"
Cohesion: 0.40
Nodes (4): Canonical boot order, Forbidden, Initramfs `/proc` `/sys` + splash order (never-again), Required

### Community 434 - "Language tray (EN/UA) — never lost (NEVER-AGAIN)"
Cohesion: 0.40
Nodes (4): Check, Forbidden, Language tray (EN/UA) — never lost (NEVER-AGAIN), Required forever

### Community 435 - "Knowledge base — use it every turn"
Cohesion: 0.40
Nodes (4): Do not, Knowledge base — use it every turn, Refresh, Required first step

### Community 436 - "Never change the PS4 desktop wallpaper"
Cohesion: 0.40
Nodes (4): Forbidden, Never change the PS4 desktop wallpaper, Required, Why

### Community 437 - "ps4-bt-heal.sh"
Cohesion: 0.70
Nodes (4): bt_func(), controller_ok(), log(), ps4-bt-heal.sh script

### Community 438 - "Resource"
Cohesion: 0.17
Nodes (10): Resource, m_App, m_Circle, m_Cross, m_Lock, m_Logo, m_Square, m_Triangle (+2 more)

### Community 439 - "enable-dual-net-ps4.sh script"
Cohesion: 0.83
Nodes (3): install_unit(), _ps4_dual_net_online(), enable-dual-net-ps4.sh script

### Community 441 - "NEVER reboot without explicit allow (hard)"
Cohesion: 0.40
Nodes (4): Allowed, Forbidden inferences, NEVER reboot without explicit allow (hard), Required

### Community 443 - "No blind mkdir / create"
Cohesion: 0.40
Nodes (4): Forbidden, No blind mkdir / create, Required, Why

### Community 444 - "Orbis soft-reboot when rootfs is sick (NEVER-AGAIN recipe)"
Cohesion: 0.40
Nodes (4): Forbidden, Orbis soft-reboot when rootfs is sick (NEVER-AGAIN recipe), Required path (when reboot is allowed), Why `/tmp`

### Community 445 - "PS4 tray clock — viewable, not pgrep (NEVER-AGAIN)"
Cohesion: 0.40
Nodes (4): Check, Forbidden, PS4 tray clock — viewable, not pgrep (NEVER-AGAIN), Required

### Community 446 - "Errors you might still see here"
Cohesion: 0.40
Nodes (4): Android TV (moved), `AssertionError: PS4_13_52` in `tmp/android-tv-release-build2.log`, Errors you might still see here, `fatal: detected dubious ownership`

### Community 447 - "Unified HDMI logs — how we got there (2026-12-18)"
Cohesion: 0.40
Nodes (5): First paint, How we achieve unified output (LOGGER-ONLY), Issues we hit, SoT file coverage (2026-12-18 Boot F), Unified HDMI logs — how we got there (2026-12-18)

### Community 453 - "CurseForge on PS4 Arch: native Linux app, WoW Forever addons in the Wine prefix"
Cohesion: 0.40
Nodes (4): "Boot loop": the Mods Agent kept restarting (fixed), CurseForge on PS4 Arch: native Linux app, WoW Forever addons in the Wine prefix, Memory, Self-update: no update loop

### Community 454 - "PS4 — Half-Life 2: Deathmatch (and other 2024+ Source games)"
Cohesion: 0.40
Nodes (4): Do not, Fix (permanent, reusable), PS4 — Half-Life 2: Deathmatch (and other 2024+ Source games), Why Steam's Play button fails

### Community 455 - "PS4 Linux boot slots (never split again)"
Cohesion: 0.40
Nodes (4): Bug that caused “boot error then animation continued”, Canonical paths, Never-again rules, PS4 Linux boot slots (never split again)

### Community 456 - "Where we are (stop the layout loop)"
Cohesion: 0.40
Nodes (4): One hardware gate, What kept going in circles, Where we are (stop the layout loop), Your console right now (check anytime)

### Community 457 - "CPU-bound, not GPU-bound (2026-12-22, measured)"
Cohesion: 0.40
Nodes (5): CPU-bound, not GPU-bound (2026-12-22, measured), Green shards A/B + vsync (2026-12-22, Booty Bay, same camera), LLVM crash root cause found; LLVM still not usable on 4 GB (2026-12-22), RESULT: green shards are an ACO bug — gone under LLVM (2026-12-22 06:35, after reboot), TRAP: boot copies the launcher from the HDD (2026-12-22, proven)

### Community 460 - "ps4-hdmi-screenshot-user.sh"
Cohesion: 0.38
Nodes (6): capture(), DISPLAY, HOME, run_x(), ps4-hdmi-screenshot-user.sh script, XDG_RUNTIME_DIR

### Community 461 - "PS4 Linux Pro — agent router"
Cohesion: 0.50
Nodes (3): Always, PS4 Linux Pro — agent router, Where truth lives

### Community 463 - "Never ignore user lines"
Cohesion: 0.50
Nodes (3): Forbidden, Never ignore user lines, Required

### Community 464 - "macos-ps4-dev-deps.sh script"
Cohesion: 0.17
Nodes (8): docker-env.sh script, install_ripgrep(), PATH, macos-install-ripgrep.sh script, macos-install-shell-linters.sh script, macos-ps4-dev-deps.sh script, PATH, run-shell-tests.sh script

### Community 465 - "Boot races (never-again)"
Cohesion: 0.50
Nodes (3): Boot races (never-again), Forbidden, Required

### Community 466 - "Display-first (never blank HDMI)"
Cohesion: 0.50
Nodes (3): Display-first (never blank HDMI), Forbidden, Required

### Community 470 - "DualShock Bluetooth mic (goal)"
Cohesion: 0.50
Nodes (3): Discipline, DualShock Bluetooth mic (goal), Not done yet

### Community 471 - "Initramfs / HDMI logger — remember"
Cohesion: 0.50
Nodes (3): Do not, Initramfs / HDMI logger — remember, Logs product (TV text)

### Community 475 - "LOGGER-ONLY (NEVER-AGAIN)"
Cohesion: 0.50
Nodes (3): Forbidden (any new or “temporary” path), LOGGER-ONLY (NEVER-AGAIN), When editing boot/desktop/init scripts

### Community 476 - "PS4 safe-boot (durable)"
Cohesion: 0.50
Nodes (3): PS4 safe-boot (durable), Required forever, Why the 15s power hold happened

### Community 477 - "PS4 tray — shortcuts only (NEVER-AGAIN)"
Cohesion: 0.50
Nodes (3): Forbidden, PS4 tray — shortcuts only (NEVER-AGAIN), Required

### Community 478 - "FlagDecision"
Cohesion: 0.33
Nodes (6): FlagAction, Unlink, Write, FlagDecision, action, writeGb

### Community 480 - "Xorg — NEVER auto-preload `libllvm_oldctor.so` (NEVER-AGAIN)"
Cohesion: 0.50
Nodes (3): Forbidden, Required, Xorg — NEVER auto-preload `libllvm_oldctor.so` (NEVER-AGAIN)

### Community 482 - "PS4 boot display — logs vs animation"
Cohesion: 0.50
Nodes (3): Entry points, PS4 boot display — logs vs animation, Rules

### Community 483 - "PS4 Arch — Free memory button, Windows key, bounded disk swap (2026-12-20)"
Cohesion: 0.50
Nodes (3): Never-break notes, PS4 Arch — Free memory button, Windows key, bounded disk swap (2026-12-20), Start-button Easter egg + order-lock watcher (2026-12-20)

### Community 485 - "Launch PS4 Linux from the home screen (no Mac, no USB)"
Cohesion: 0.50
Nodes (3): Launch PS4 Linux from the home screen (no Mac, no USB), Legacy: Payload Guest, Quick path

### Community 491 - "DualShock 4 / DualSense icons + names"
Cohesion: 0.67
Nodes (3): Autoreconnect after reboot, DualShock 4 / DualSense icons + names, DualShock 4 pairing (CUH-ZCT2 / `usb:v054Cp09CC`)

### Community 493 - "SettingsScreen"
Cohesion: 0.67
Nodes (3): SettingsScreen, Main, Picker

### Community 494 - "LinuxLoaderView::LaunchLinuxPayload"
Cohesion: 0.14
Nodes (15): LaunchIntent, Boot, Install, Reinstall, fileStat(), InspectBootStack(), kernelBytesValid(), binPathForGoldHen() (+7 more)

### Community 495 - "Resource::Resource"
Cohesion: 0.24
Nodes (4): OrbisSystemServiceEventLite, event_type, param, Resource::Resource()

### Community 504 - "KernelSbMask"
Cohesion: 0.25
Nodes (8): KernelSbMask, kKernelSbAeolia, kKernelSbAeoliaBelize, kKernelSbAll, kKernelSbBaikal, kKernelSbBelize, kKernelSbLivermore, kKernelSbNone

## Knowledge Gaps
- **1172 isolated node(s):** `DISPLAY`, `XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS`, `DISPLAY`, `XDG_RUNTIME_DIR` (+1167 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 2081 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **178 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `String` connect `String` to `JUnitReporter`, `GuestPlainLoader.c`, `LinuxInstallDetect.cpp`, `AssertData`, `TestCase`, `LinuxBootConfigLite.cpp`, `Utility`, `Language`, `doctest.h`, `view`, `HttpsDownload.cpp`, `FailSafe.c`, `AssertData`, `SubcaseSignature`, `JUnitTestCaseData`, `KernelDownload.cpp`, `AppFileLog`, `arch_grow_test.cpp`, `InitramfsSelect.cpp`, `Graphics.cpp`, `ContextOptions`, `Ps4Log`, `.c_str`, `registerExceptionTranslatorImpl`?**
  _High betweenness centrality (0.177) - this node is a cross-community bridge._
- **Are the 6 inferred relationships involving `Controller` (e.g. with `CreditView::Update()` and `LinuxLoaderView::LeaveSubScreen()`) actually correct?**
  _`Controller` has 6 INFERRED edges - model-reasoned connections that need verification._
- **What connects `DISPLAY`, `XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS` to the rest of the system?**
  _1172 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `Application` be split into smaller, more focused modules?**
  _Cohesion score 0.07126436781609195 - nodes in this community are weakly interconnected._
- **Why does `Foundation` connect `Foundation` to `SyncInstallGbLogic`, `RemoteCheck`, `ps4-linux-sync.swift`, `Equatable`, `.isKexecLoaderBin`, `ps4-linux-cursor-chats-migrate.swift`, `.validateBundledAssets`, `LinuxInstallState`, `LinuxMainMenuAction`, `.runIntegration`, `.runE2E`, `ConsoleLaunchE2E`, `ps4-linux-legacy-titles.swift`, `Ps4Log`, `ps4-linux-launcher-build.swift`, `ps4-linux-console-cycle.swift`, `ps4-linux-remote.swift`, `SyncArchPreserveDecision`?**
  _High betweenness centrality (0.119) - this node is a cross-community bridge._
- **Are the 20 inferred relationships involving `Graphics` (e.g. with `CreditView::Render()` and `chipWidth()`) actually correct?**
  _`Graphics` has 20 INFERRED edges - model-reasoned connections that need verification._
- **Should `ps4_gbe.c` be split into smaller, more focused modules?**
  _Cohesion score 0.07894736842105263 - nodes in this community are weakly interconnected._