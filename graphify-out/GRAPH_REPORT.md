# Graph Report - ps4-linux-pro  (2026-12-17)

## Corpus Check
- cluster-only mode — file stats not available

## Summary
- 2619 nodes · 5278 edges · 240 communities (140 shown, 100 thin omitted)
- Extraction: 96% EXTRACTED · 4% INFERRED · 0% AMBIGUOUS · INFERRED: 199 edges (avg confidence: 0.84)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `fc6363dd`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- Community 0
- Community 1
- Community 2
- Community 3
- Community 4
- Community 5
- Community 6
- Community 7
- Community 8
- Community 9
- Community 10
- Community 11
- Community 12
- Community 13
- Community 14
- Community 15
- Community 16
- Community 17
- Community 18
- Community 19
- Community 20
- Community 21
- Community 23
- Community 24
- Community 25
- Community 26
- Community 27
- Community 28
- Community 29
- Community 30
- Community 31
- Community 32
- Community 33
- Community 34
- Community 35
- Community 36
- Community 37
- Community 38
- Community 39
- Community 40
- Community 41
- Community 42
- Community 43
- Community 44
- Community 45
- Community 46
- Community 47
- Community 48
- Community 49
- Community 50
- Community 51
- Community 52
- Community 53
- Community 54
- Community 55
- Community 56
- Community 57
- Community 58
- Community 59
- Community 60
- Community 61
- Community 62
- Community 63
- Community 64
- Community 65
- Community 66
- Community 67
- Community 68
- Community 69
- Community 70
- Community 71
- Community 72
- Community 73
- Community 74
- Community 75
- Community 76
- Community 77
- Community 78
- Community 79
- Community 80
- Community 81
- Community 82
- Community 83
- Community 84
- Community 85
- Community 86
- Community 87
- Community 88
- Community 89
- Community 90
- Community 91
- Community 92
- Community 93
- Community 94
- Community 95
- Community 96
- Community 97
- Community 98
- Community 99
- Community 100
- Community 101
- Community 102
- Community 103
- Community 104
- Community 105
- Community 106
- Community 107
- Community 108
- Community 109
- Community 110
- Community 111
- Community 112
- Community 113
- Community 114
- Community 115
- Community 116
- Community 117
- Community 118
- Community 119
- Community 120
- Community 121
- Community 122
- Community 123
- Community 124
- Community 125
- Community 126
- Community 127
- Community 128
- Community 129
- Community 130
- Community 131
- Community 132
- Community 133
- Community 134
- Community 135
- Community 136
- Community 137
- Community 138
- Community 139
- Community 140
- Community 141
- Community 142
- Community 143
- Community 144
- Community 145
- Community 146
- Community 147
- Community 148
- Community 149
- Community 150
- Community 151
- Community 152
- Community 153
- Community 154
- Community 155
- Community 156
- Community 157
- Community 158
- Community 159
- Community 160
- Community 161
- Community 162
- Community 163
- Community 164
- Community 165
- Community 166
- Community 167
- Community 168
- Community 169
- Community 170
- Community 171
- Community 172
- Community 173
- Community 174
- Community 175
- Community 176
- Community 177
- Community 178
- Community 179
- Community 180
- Community 181
- Community 182
- Community 183
- Community 184
- Community 185
- Community 186
- Community 188
- Community 189
- Community 190
- Community 191
- Community 192
- Community 193
- Community 194
- Community 195
- Community 196
- Community 197
- Community 198
- Community 199
- Community 200
- Community 201
- Community 202
- Community 203
- Community 204
- Community 205
- Community 206
- Community 207
- Community 208
- Community 209
- Community 210
- Community 211
- Community 212
- Community 213
- Community 214
- Community 215
- Community 216
- Community 217
- Community 218
- Community 219
- Community 220
- Community 221
- Community 222
- Community 223
- Community 224
- Community 225
- Community 226
- Community 227
- Community 228
- Community 229
- Community 230
- Community 231
- Community 232
- Community 233
- Community 234
- Community 237
- Community 238

## God Nodes (most connected - your core abstractions)
1. `LinuxLoaderView` - 108 edges
2. `Graphics` - 96 edges
3. `Controller` - 83 edges
4. `SettingsView` - 43 edges
5. `Utility` - 43 edges
6. `PayloadsView` - 38 edges
7. `LinuxBootConfig` - 36 edges
8. `LinuxDiskCache` - 34 edges
9. `Application` - 26 edges
10. `PkgLayoutGuard` - 24 edges

## Surprising Connections (you probably didn't know these)
- `Controller::ApplyPadSample()` --calls--> `SystemServiceNoteTvRemoteHomeIgnored()`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/Controller.cpp → ps4-linux-launcher-app/linux-loader/src/SystemServiceRuntime.cpp
- `LinuxLoaderView::BuildMenuLine()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxLoaderView.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h
- `LinuxLoaderView::MaxAllowedArchGb()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxLoaderView.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h
- `LinuxLoaderView::RefreshPaths()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxLoaderView.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h
- `LinuxLoaderView::RenderSubScreen()` --references--> `LinuxDiskCache`  [INFERRED]
  ps4-linux-launcher-app/linux-loader/src/LinuxLoaderView.cpp → ps4-linux-launcher-app/linux-loader/include/LinuxInstallDetect.h

## Import Cycles
- None detected.

## Communities (240 total, 100 thin omitted)

### Community 0 - "Community 0"
Cohesion: 0.06
Nodes (52): buttons_xml(), language_enabled(), load_enabled_lr(), main(), patch(), content_bbox(), icon_dirs(), main() (+44 more)

### Community 1 - "Community 1"
Cohesion: 0.08
Nodes (54): eth_hw_addr_set(), gbe_alloc_dma(), gbe_bar0_dump(), gbe_carrier_update(), gbe_cl45_read(), gbe_cl45_rmw(), gbe_cl45_write(), gbe_doorbell() (+46 more)

### Community 2 - "Community 2"
Cohesion: 0.07
Nodes (45): LinuxDiskCache, activeSlot, archLogicalBytes, archOnDiskBytes, archSlotReady, fsProbeOk, kPath, loadedFromCache (+37 more)

### Community 3 - "Community 3"
Cohesion: 0.04
Nodes (44): Application, LinuxLoaderView, m_App, m_BootCheckLine, m_BootInProgress, m_Config, m_HardwareLine, m_InitramfsLabel (+36 more)

### Community 4 - "Community 4"
Cohesion: 0.08
Nodes (18): LinuxBootConfigLogic, Values, LinuxInstallDetectLogic, LinuxInstallInputs, LinuxInstallLevel, none, partial, ready (+10 more)

### Community 5 - "Community 5"
Cohesion: 0.15
Nodes (37): CryptoKit, assertBaikalHdmiBootargs(), assertBootSlotsMirrored(), assertInitAshSyntax(), buildAutoInitramfs(), Config, deleteInstallMarkers(), downloadIfNeeded() (+29 more)

### Community 6 - "Community 6"
Cohesion: 0.11
Nodes (3): FselfShipGate, Options, PkgLayoutGuard

### Community 7 - "Community 7"
Cohesion: 0.05
Nodes (21): Graphics, m_ActiveFrameBufferIdx, m_Attr, m_Depth, m_DirectMemAllocationSize, m_DirectMemOff, m_FlipArgLog, m_FlipQueue (+13 more)

### Community 9 - "Community 9"
Cohesion: 0.05
Nodes (23): Controller, m_ButtonsHold, m_ButtonsPressed, m_ButtonsReleased, m_CurrentButtons, m_EnterIsCross, m_KeyboardHandle, m_KeyboardKeyDown (+15 more)

### Community 10 - "Community 10"
Cohesion: 0.18
Nodes (27): appleProjectTranscripts(), canReadAppleTranscripts(), cmdCopyWorkspaceFromSetup(), cmdExportFromApple(), cmdExportSqliteFromApple(), cmdHydrateComposers(), cmdImportFromAppleStaging(), cmdImportSqliteFromAppleStaging() (+19 more)

### Community 11 - "Community 11"
Cohesion: 0.14
Nodes (30): ps4_append(), ps4_ensure_boot_tree(), ps4_ensure_dir(), ps4_ensure_display_tree(), ps4_ensure_file(), ps4_ensure_node(), ps4_ensure_parent(), ps4_fb_lock() (+22 more)

### Community 12 - "Community 12"
Cohesion: 0.07
Nodes (21): Application, Ctrl, Graph, Lang, m_CurrentView, m_FlipArgs, m_IsRunning, m_SystemUiOverlay (+13 more)

### Community 13 - "Community 13"
Cohesion: 0.08
Nodes (11): MemoryProtected, Utility, signalHandler(), Utility::EnsureBootSequenceFullPermissions(), Utility::EnsureDirTreeFullPerms(), Utility::LaunchShellcode(), Utility::MemoryProtectedCreate(), Utility::MemoryProtectedDestroy() (+3 more)

### Community 14 - "Community 14"
Cohesion: 0.14
Nodes (12): already_running(), ensure_profile(), ethernet_devices(), first_icon(), ipv4_for(), lan_status(), LanTray, _job() (+4 more)

### Community 15 - "Community 15"
Cohesion: 0.07
Nodes (24): InstallModeKind, NewSlot, Replace, InstallTarget, InternalHdd, UsbStick, LinuxBootConfig, activeSlot (+16 more)

### Community 16 - "Community 16"
Cohesion: 0.11
Nodes (17): Language, m_Code, m_Name, m_TypefacePaths, Language::Fallback(), Language::Get(), Language::GetCode(), Language::GetData() (+9 more)

### Community 17 - "Community 17"
Cohesion: 0.09
Nodes (16): balance_py(), check_file(), check-init-ash-syntax.sh script, docker-env.sh script, PATH, repo-path.sh script, PATH, lint-all.sh script (+8 more)

### Community 18 - "Community 18"
Cohesion: 0.12
Nodes (27): KernelCatalogEntry, destPath, expectedBytes, id, maxBytes, minBytes, recommended, southbridges (+19 more)

### Community 19 - "Community 19"
Cohesion: 0.10
Nodes (6): LinuxLoaderView::BuildMenuLine(), LinuxLoaderView::LinuxLoaderView(), LinuxLoaderView::RunInitramfsPick(), LinuxLoaderView::RunKernelPick(), LinuxLoaderView::Update(), LinuxLoaderView::UpdateSubScreen()

### Community 20 - "Community 20"
Cohesion: 0.22
Nodes (27): bind_vtcon(), ensure_fs(), fast_paint(), fb_geom(), fill_blue(), halt_error(), hush(), now_us() (+19 more)

### Community 21 - "Community 21"
Cohesion: 0.25
Nodes (22): cleanupStaleMenuCaches(), cleanupStalePs4LinuxPkgs(), Config, .repoRoot, cycle(), discoverHost(), ftpDelete(), ftpListNames() (+14 more)

### Community 23 - "Community 23"
Cohesion: 0.08
Nodes (19): Payload, PayloadsView, m_ActiveColor, m_App, m_BackgroundColor, m_DividerColor, m_ErrorMessage, m_FetchStepAnim (+11 more)

### Community 24 - "Community 24"
Cohesion: 0.15
Nodes (13): already_running(), icon_path(), list_wifi_connections(), main(), notify(), _run(), signal_level(), wifi_radio_on() (+5 more)

### Community 25 - "Community 25"
Cohesion: 0.11
Nodes (11): fileStat(), InspectBootStack(), kernelBytesValid(), LinuxLoaderView::ActionForMenuIndex(), LinuxLoaderView::MainMenuCount(), LinuxLoaderView::MaxAllowedArchGb(), LinuxLoaderView::MinAllowedArchGb(), LinuxLoaderView::RefreshInitramfsOptions() (+3 more)

### Community 26 - "Community 26"
Cohesion: 0.22
Nodes (20): captureScreenshot(), Cfg, .repoRoot, .scriptsDir, .sshKey, ensureSSHKey(), execSSH(), lanIP() (+12 more)

### Community 27 - "Community 27"
Cohesion: 0.10
Nodes (18): Controller::AdjustFaceButtonFilter(), Controller::ConsumeMenuConfirm(), Controller::EnsureUserServiceReady(), Controller::GetCurrentButtonsPressed(), Controller::GetCurrentButtonsReleased(), Controller::GetMenuConfirmPressed(), Controller::HasAnyInputDevice(), Controller::PulseMenuConfirm() (+10 more)

### Community 28 - "Community 28"
Cohesion: 0.22
Nodes (21): Activate(), ActiveId(), appendUnique(), CompatibleWithKernel(), copyFile(), DownloadAndActivate(), idFromFileName(), idInList() (+13 more)

### Community 29 - "Community 29"
Cohesion: 0.13
Nodes (9): fileSeekSize(), guestPlainLoaderRun(), readAt(), clear_band(), draw_char(), main(), put_px(), read_geom() (+1 more)

### Community 30 - "Community 30"
Cohesion: 0.11
Nodes (16): HttpsDownloadResult, bytesWritten, error, ok, CloseRequest(), HttpSession, conn, httpCtx (+8 more)

### Community 31 - "Community 31"
Cohesion: 0.09
Nodes (16): Application, SettingsView, m_App, m_Config, m_MainItems, m_MainSelected, m_PickerKind, m_PickerLabels (+8 more)

### Community 32 - "Community 32"
Cohesion: 0.11
Nodes (16): BootStackStatus, initramfsBytes, initramfsPresent, initramfsSizeOk, kBzImagePath, kernelBytes, kernelId, kernelLabel (+8 more)

### Community 33 - "Community 33"
Cohesion: 0.16
Nodes (15): DetectedKernel, bytes, id, name, present, title, version, DetectedKernel::MenuLabel() (+7 more)

### Community 34 - "Community 34"
Cohesion: 0.15
Nodes (10): AppFileLog, appendLine(), AppFileLog::Error(), AppFileLog::ErrorErrno(), AppFileLog::Info(), AppFileLog::InitSession(), AppFileLog::LogPath(), AppFileLog::Warn() (+2 more)

### Community 35 - "Community 35"
Cohesion: 0.18
Nodes (15): KernelDownloadResult, bytesWritten, error, ok, Activate(), ActiveId(), copyFile(), DownloadAndActivate() (+7 more)

### Community 36 - "Community 36"
Cohesion: 0.15
Nodes (7): align_up(), ElfFile, SignedElfExInfo, SignedElfFile, SignedElfMetaBlock, SignedElfMetaFooter, SignedElfNpdrmControlBlock

### Community 37 - "Community 37"
Cohesion: 0.19
Nodes (15): Color, a, b, g, r, Graphics::FrameBufferFill(), dimColor(), drawHintRow() (+7 more)

### Community 38 - "Community 38"
Cohesion: 0.15
Nodes (19): KernelOption, bytes, canDownload, expectedBytes, id, isActive, maxBytes, minBytes (+11 more)

### Community 39 - "Community 39"
Cohesion: 0.19
Nodes (18): Application::Application(), Application::Render(), Application::ShowFatalReason(), appendLineToPath(), bootTrace(), bootTraceEarliest(), bootTraceProcessStart(), bootTraceRunStart() (+10 more)

### Community 40 - "Community 40"
Cohesion: 0.14
Nodes (14): forbid(), need(), check-boot-races.sh script, forbid_code(), need(), check-boot-watchdog-handoff.sh script, CHECK_INIT_TMP, check-initramfs-no-sys-spam.sh script (+6 more)

### Community 41 - "Community 41"
Cohesion: 0.12
Nodes (11): apply-pending-after-freeze-ps4.sh script, enable-bluetooth-ps4.sh script, install_unit(), enable-dual-net-ps4.sh script, enable-us-ua-keyboard-ps4.sh script, fix-hidepid-ps4.sh script, sanitize_jwmrc(), fix-jwm-console-ps4.sh script (+3 more)

### Community 42 - "Community 42"
Cohesion: 0.26
Nodes (19): DBUS_SESSION_BUS_ADDRESS, desktop_mapped(), DISPLAY, do_status(), do_watch(), ensure_conf(), ensure_env(), ensure_jwm() (+11 more)

### Community 43 - "Community 43"
Cohesion: 0.13
Nodes (11): OrbisSystemServiceEventLite, event_type, param, Application::Run(), isWifiIface(), maskToDotted(), parseDefaultGw(), WritePs4NetworkInheritConf() (+3 more)

### Community 44 - "Community 44"
Cohesion: 0.12
Nodes (5): Foundation, PS4LinuxCore, InstallGuardCLI, LayoutCheck, TitleConstants

### Community 46 - "Community 46"
Cohesion: 0.12
Nodes (14): Graphics::AllocateVideoMem(), Graphics::AllocDisplayMemBump(), Graphics::DeallocateVideoMem(), Graphics::DrawPixel(), Graphics::FrameBufferGetLastFlip(), Graphics::FrameBufferSaveFlip(), Graphics::FrameBufferSwap(), Graphics::FrameWait() (+6 more)

### Community 47 - "Community 47"
Cohesion: 0.16
Nodes (7): LinuxMainMenuAction, installGb, newInstallWipe, primaryLaunch, refresh, vram, LinuxMenuLogic

### Community 48 - "Community 48"
Cohesion: 0.11
Nodes (17): DownloadResult, bytesWritten, error, ok, InitramfsOption, bytes, canDownload, expectedBytes (+9 more)

### Community 49 - "Community 49"
Cohesion: 0.11
Nodes (17): LinuxInstallLevel, None, Partial, Ready, LinuxInstallState, activeSlot, archImgPath, archImgSizeGb (+9 more)

### Community 50 - "Community 50"
Cohesion: 0.18
Nodes (12): LinuxBootConfig::BuildBootargs(), LinuxBootConfig::DistroLabel(), LinuxBootConfig::InstallModeLabel(), LinuxBootConfig::InstallTargetLabel(), LinuxBootConfig::Normalize(), LinuxBootConfig::PayloadProfileLabel(), LinuxBootConfig::ResolvePayloadPath(), LinuxBootConfig::WriteGrowPartitionFlag() (+4 more)

### Community 51 - "Community 51"
Cohesion: 0.25
Nodes (10): chown_tree(), content_bbox(), gtk_update_cache(), install_tree(), iter_source_svgs(), main(), _match_name(), render_svg() (+2 more)

### Community 52 - "Community 52"
Cohesion: 0.26
Nodes (10): bumpPkgVersion(), canonicalContentPkgName(), ensureLLVM(), ensureToolchain(), publishVersionedPkg(), resolveFselfWrapper(), run(), sfoVal() (+2 more)

### Community 54 - "Community 54"
Cohesion: 0.15
Nodes (5): auth_info_type(), ensure_hex_string(), hmac_sha256(), MyParser, sha256()

### Community 55 - "Community 55"
Cohesion: 0.45
Nodes (15): ps4_blog_await_video(), ps4_blog_classify(), ps4_blog_console_loud(), ps4_blog_emit(), ps4_blog_err(), ps4_blog_geom(), ps4_blog_info(), ps4_blog_is_logs() (+7 more)

### Community 56 - "Community 56"
Cohesion: 0.30
Nodes (9): _bg_ref(), compose(), fit_w(), load_logo(), main(), save_animated_gif(), soft_key_to_white(), spinner_frame() (+1 more)

### Community 57 - "Community 57"
Cohesion: 0.23
Nodes (11): FontSize, height, width, Graphics::DrawText(), Graphics::DrawTextContainer(), Graphics::GetTextSize(), Graphics::InitTypefaces(), Graphics::LoadPNG() (+3 more)

### Community 58 - "Community 58"
Cohesion: 0.26
Nodes (11): LinuxBootConfig::Save(), LinuxBootConfig::WriteBootFiles(), LinuxBootConfig::WriteDistroMarkers(), LinuxBootConfig::WriteLaunchIntent(), writeOrbisUtcStamp(), LinuxBootConfig::Save(), LinuxBootConfig::WriteBootFiles(), LinuxBootConfig::WriteDistroMarkers() (+3 more)

### Community 59 - "Community 59"
Cohesion: 0.27
Nodes (12): LinuxBootConfig::BuildBootargs(), LinuxBootConfig::DistroLabel(), LinuxBootConfig::InstallModeLabel(), LinuxBootConfig::InstallTargetLabel(), LinuxBootConfig::Load(), LinuxBootConfig::PayloadProfileLabel(), LinuxBootConfig::ResolvePayloadPath(), pathReadable() (+4 more)

### Community 60 - "Community 60"
Cohesion: 0.43
Nodes (14): cmd_check(), cmd_install(), describe_start_menu(), is_good_jwmrc(), is_good_tray_conf(), log(), pick_source(), reapply_tray_after_restore() (+6 more)

### Community 61 - "Community 61"
Cohesion: 0.19
Nodes (12): PlatformInfo, consoleLine, detectSource, firmwareLine, likelyPro, southbridge, southbridgeId, southbridgeName (+4 more)

### Community 62 - "Community 62"
Cohesion: 0.38
Nodes (13): cmd_boot(), cmd_mark_failed(), cmd_repair(), cmd_snapshot(), cmd_success(), hash_tree(), health_get(), health_set() (+5 more)

### Community 63 - "Community 63"
Cohesion: 0.24
Nodes (5): already_running(), current_label(), KbTray, main(), resolve_icon()

### Community 64 - "Community 64"
Cohesion: 0.27
Nodes (10): ps4_slot_archive_for(), ps4_slot_image_for(), ps4_slot_load_intent(), ps4_slot_meta_for(), ps4_slot_normalize_distro(), ps4_slot_normalize_mode(), ps4_slot_read_file(), ps4_slot_resolve_archive() (+2 more)

### Community 65 - "Community 65"
Cohesion: 0.19
Nodes (5): already_running(), LightshotTray, main(), input_file_type(), output_file_type()

### Community 66 - "Community 66"
Cohesion: 0.28
Nodes (11): BootDisplayMode, Animation, HdmiLogs, BuildBootargs(), CmdlineSuffix(), CommonBootargsBase(), FileToken(), FromVerboseBootFlag() (+3 more)

### Community 67 - "Community 67"
Cohesion: 0.15
Nodes (13): InitramfsCatalogEntry, expectedBytes, fileName, id, kernelIds, maxBytes, minBytes, recommended (+5 more)

### Community 68 - "Community 68"
Cohesion: 0.18
Nodes (7): install-ubuntu-gui-staged-ps4.sh script, restart-xfce-session-ps4.sh script, restore-xfce-light-ps4.sh script, ubuntu-gui-ps4.sh script, ubuntu-look-arch.sh script, install_pkg(), ubuntu-xfce-polish-ps4.sh script

### Community 69 - "Community 69"
Cohesion: 0.23
Nodes (3): check_file_magic(), ElfEHdr, ElfSHdr

### Community 71 - "Community 71"
Cohesion: 0.21
Nodes (7): LinuxBootStackLogic, RemoteCheck, .initramfsPresent, .initramfsSizeOk, .kernelPresent, .kernelSizeOk, .readyForLaunch

### Community 72 - "Community 72"
Cohesion: 0.18
Nodes (3): Graphics::Graphics(), Graphics::SwapBuffer(), Graphics::WaitFlip()

### Community 73 - "Community 73"
Cohesion: 0.18
Nodes (11): Image, channels, height, img, use_alpha, width, Graphics::DrawPNG(), Graphics::DrawRectangle() (+3 more)

### Community 74 - "Community 74"
Cohesion: 0.17
Nodes (12): MainMenuAction, BootDisplay, BootSlot, Distro, Initramfs, InstallGb, InstallMode, Kernel (+4 more)

### Community 75 - "Community 75"
Cohesion: 0.17
Nodes (10): Resource, m_App, m_Circle, m_Cross, m_Lock, m_Logo, m_Square, m_Triangle (+2 more)

### Community 76 - "Community 76"
Cohesion: 0.32
Nodes (11): fix_dhcpcd_unit_file_only(), fix_dual_net_files_only(), fix_hidepid(), fix_journal_soft(), fix_perms_quiet_conf(), fix_pulse_polkit_dunst(), fix_regulatory_link_only(), fix_samba_conf_only() (+3 more)

### Community 77 - "Community 77"
Cohesion: 0.27
Nodes (11): clear_dock_plugs(), DBUS_SESSION_BUS_ADDRESS, DISPLAY, ensure_kb_tray(), ensure_shortcuts_jwmrc(), jwm_reload(), kill_legacy_applets(), log() (+3 more)

### Community 78 - "Community 78"
Cohesion: 0.24
Nodes (9): LaunchIntent, Boot, Install, Reinstall, binPathForGoldHen(), elfPathForShellcode(), LinuxLoaderView::LaunchLinuxPayload(), pathReadable() (+1 more)

### Community 79 - "Community 79"
Cohesion: 0.18
Nodes (11): SubScreen, AdjustInstallGb, ConfirmReinstall, None, PickBootSlot, PickDistro, PickInitramfs, PickInstallGb (+3 more)

### Community 80 - "Community 80"
Cohesion: 0.18
Nodes (11): SettingKind, ApplyRecommended, ArchGb, Info, InstallTarget, Payload, RedetectHardware, SaveBootFiles (+3 more)

### Community 81 - "Community 81"
Cohesion: 0.40
Nodes (8): failSafeEnsureParentDir(), failSafeIsFselfMagic(), failSafeIsKexecBinPayload(), failSafeMaterializeFile(), failSafeReadMagic4(), failSafeResolveMenuLoadPath(), failSafeVerifyMenuBinary(), measureSeekEnd()

### Community 82 - "Community 82"
Cohesion: 0.20
Nodes (10): DISPLAY, LD_LIBRARY_PATH, PATH, install-battlenet-wine-ps4.sh script, WINE_SIMULATE_WRITECOPY, WINEARCH, WINEDEBUG, WINEDLLOVERRIDES (+2 more)

### Community 83 - "Community 83"
Cohesion: 0.42
Nodes (7): apply_order(), cmd_list(), find_conf(), main(), parse_conf(), set_enabled(), write_conf()

### Community 85 - "Community 85"
Cohesion: 0.27
Nodes (5): PayloadsView::ParseFiles(), PayloadsView::ParseJson(), Utility::LastChars(), Utility::SanitizeJsonString(), Utility::StrToWstr()

### Community 86 - "Community 86"
Cohesion: 0.24
Nodes (5): break-xorg-bootloop-ps4.sh script, ensure-never-again-xorg-ps4.sh script, fix-xauth-ps4.sh script, fix-xorg-log-perms-ps4.sh script, ps4-fix-xorg-wrap-devnull.sh script

### Community 87 - "Community 87"
Cohesion: 0.51
Nodes (9): ensure_desktop_icons(), ensure_user_runtime(), ensure_wallpaper(), run_as_user(), ps4-desktop-launch.sh script, start_session_helpers(), step(), stop_getty() (+1 more)

### Community 88 - "Community 88"
Cohesion: 0.51
Nodes (9): cmd_status(), cmd_usb_check(), cmd_use_bt_headset(), cmd_use_hdmi(), die(), ds4_info(), have(), need_pulse() (+1 more)

### Community 90 - "Community 90"
Cohesion: 0.33
Nodes (6): ps4linuxIsInterceptedOnly(), ps4linuxIsTvRemoteHomeRaw(), ps4linuxNormalizePadButtons(), Controller::ApplyPadSample(), Controller::UpdateTvRemoteHoldConfirm(), mapTvRemoteButtons()

### Community 91 - "Community 91"
Cohesion: 0.25
Nodes (5): Controller::ButtonsWithStickAsDpad(), Controller::MergePadRead(), Controller::MergeStandardPadRead(), Controller::TryAttachInputDevices(), isPadHandle()

### Community 93 - "Community 93"
Cohesion: 0.39
Nodes (8): ps4_boot_mono(), ps4_boot_step(), ps4_boot_timeline_start(), ps4_run_enable_once(), ps4_script_fp(), ps4_stamp_clear(), ps4_stamp_path(), ps4-boot-opt.sh script

### Community 94 - "Community 94"
Cohesion: 0.42
Nodes (8): extract_appimage(), fetch_appimage(), hint_wow_path(), install_icon(), need_fuse(), install-curseforge-ps4.sh script, wrap_agent_host(), write_launcher()

### Community 95 - "Community 95"
Cohesion: 0.47
Nodes (8): apply_anim(), apply_logs(), handoff_anim(), handoff_logs(), persist_mode(), ps4_write(), resolve_mode(), ps4-boot-display.sh script

### Community 96 - "Community 96"
Cohesion: 0.42
Nodes (6): paint_raw(), paint_splash(), pick_splash_img(), ps4-boot-splash.sh script, show_error_console(), unblank_fb()

### Community 97 - "Community 97"
Cohesion: 0.39
Nodes (8): grow_banner(), grow_err(), grow_log(), grow_ok(), grow_warn(), LD_LIBRARY_PATH, PATH, ps4-e2fsck-arch.sh script

### Community 98 - "Community 98"
Cohesion: 0.42
Nodes (8): _blit_strip(), _is_splash_noise(), _lock_acquire(), _lock_release(), _pick_from_logs(), _pick_latest_msg(), ps4-fbstatus.sh script, _tail_line()

### Community 99 - "Community 99"
Cohesion: 0.58
Nodes (6): Config, ftpList(), ftpQuote(), pruneAllLinuxPkgs(), removeTitleDir(), runCurl()

### Community 100 - "Community 100"
Cohesion: 0.25
Nodes (8): KernelSbMask, kKernelSbAeolia, kKernelSbAeoliaBelize, kKernelSbAll, kKernelSbBaikal, kKernelSbBelize, kKernelSbLivermore, kKernelSbNone

### Community 101 - "Community 101"
Cohesion: 0.39
Nodes (6): fix-psxita-permissions-ps4.sh script, ensure_dir(), log(), own(), ps4-fix-permissions.sh script, write_xserverrc()

### Community 102 - "Community 102"
Cohesion: 0.61
Nodes (7): do_once(), do_status(), do_watch(), reload_desktop(), screen_size(), ps4-desktop-icon-snap.sh script, snap_conf()

### Community 103 - "Community 103"
Cohesion: 0.57
Nodes (7): cmd_set(), cmd_status(), cmd_toggle(), DISPLAY, ensure_kb_tray(), set_tray_icon(), ps4-kb-layout.sh script

### Community 104 - "Community 104"
Cohesion: 0.50
Nodes (7): finish(), maybe_eight_entry_fallback(), read_self_u18(), run_create_fself(), run_python_eight_entry_fself(), ps4-linux-fself.sh script, write_stamp()

### Community 106 - "Community 106"
Cohesion: 0.29
Nodes (7): DistroKind, Psxitarch, Ubuntu, LinuxBootConfig::DistroFromId(), LinuxBootConfig::DistroId(), LinuxBootConfig::DistroFromId(), LinuxBootConfig::DistroId()

### Community 107 - "Community 107"
Cohesion: 0.29
Nodes (3): PayloadsView::PayloadsView(), PayloadsView::RefreshPayloadList(), Utility::IsJailbroken()

### Community 109 - "Community 109"
Cohesion: 0.33
Nodes (4): ApplyRecommendedDefaults(), SettingsView::ApplyPickerChoice(), SettingsView::ApplyRecommended(), SettingsView::SettingsView()

### Community 110 - "Community 110"
Cohesion: 0.29
Nodes (7): OrbisSystemServiceStatusLite, event_num, is_cpu_mode7_cpu_normal, is_game_live_streaming_on_air, is_in_background_execution, is_out_of_vr_play_area, is_system_ui_overlaid

### Community 111 - "Community 111"
Cohesion: 0.48
Nodes (6): DISPLAY, ensure_applet(), raise_devices(), ps4-bluetooth-gui.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 112 - "Community 112"
Cohesion: 0.38
Nodes (5): apply_alias(), DISPLAY, ps4-dualshock-fix.sh script, tv_msg(), ps4-playstation-bt-icons.sh script

### Community 113 - "Community 113"
Cohesion: 0.29
Nodes (6): DESKTOP_SESSION, GTK_THEME, ps4-xinit-xfce-ubuntu.sh script, XCURSOR_THEME, XDG_CURRENT_DESKTOP, XDG_MENU_PREFIX

### Community 116 - "Community 116"
Cohesion: 0.33
Nodes (5): MenuItem, kind, selectable, subtitle, title

### Community 117 - "Community 117"
Cohesion: 0.40
Nodes (3): ps4_net_has_global_v4(), ps4_net_online_guard(), ps4-net-failsafe.sh script

### Community 118 - "Community 118"
Cohesion: 0.40
Nodes (4): DISPLAY, enable-desktop-icons-failsafe-ps4.sh script, patch_jwmrc(), fix-desktop-rightclick-ps4.sh script

### Community 119 - "Community 119"
Cohesion: 0.47
Nodes (4): ensure_ps4hdd_rw(), ensure_root_rw(), ensure-ps4hdd-rw.sh script, fix-fstab-remount-ps4.sh script

### Community 120 - "Community 120"
Cohesion: 0.73
Nodes (5): desktop_up(), ensure_getty_guardrail(), hold_gettys(), ps4-desktop-ensure.sh script, step()

### Community 121 - "Community 121"
Cohesion: 0.67
Nodes (5): reclaim_fbcon(), run_once(), sctl(), ps4-desktop-pre.sh script, step()

### Community 122 - "Community 122"
Cohesion: 0.40
Nodes (3): ps4_net_has_global_v4(), ps4_net_online_guard(), ps4-net-failsafe.sh script

### Community 124 - "Community 124"
Cohesion: 0.50
Nodes (4): PayloadsView::Update(), Utility::IsPS5(), Utility::SendPayloadPost(), Utility::SendPayloadSocket()

### Community 126 - "Community 126"
Cohesion: 0.50
Nodes (4): DISPLAY, ps4-blueman-backend.sh script, skip_applet_taskbar(), XDG_RUNTIME_DIR

### Community 127 - "Community 127"
Cohesion: 0.70
Nodes (4): bond_ok(), is_sony_pad(), log(), ps4-bt-autoreconnect.sh script

### Community 128 - "Community 128"
Cohesion: 0.40
Nodes (4): DISPLAY, ELECTRON_OZONE_PLATFORM_HINT, ps4-cursor.sh script, XDG_RUNTIME_DIR

### Community 129 - "Community 129"
Cohesion: 0.60
Nodes (4): apply(), DISPLAY, fire(), ps4-hdmi-space-enter.sh script

### Community 130 - "Community 130"
Cohesion: 0.40
Nodes (4): DBUS_SESSION_BUS_ADDRESS, DISPLAY, ps4-tray-lightshot.sh script, XDG_RUNTIME_DIR

### Community 131 - "Community 131"
Cohesion: 0.50
Nodes (4): _bg(), DISPLAY, ps4-tray-shortcut.sh script, XDG_RUNTIME_DIR

### Community 132 - "Community 132"
Cohesion: 0.80
Nodes (4): is_good_jwmrc(), pick_source(), safe_cp(), restore-jwm-safe-default-ps4.sh script

### Community 134 - "Community 134"
Cohesion: 0.50
Nodes (3): Controller::GetButtonHold(), Controller::GetButtonPressed(), Controller::GetButtonReleased()

### Community 135 - "Community 135"
Cohesion: 0.50
Nodes (4): PayloadProfile, Auto, Generic1024Mb, ProBaikal1Gb

### Community 137 - "Community 137"
Cohesion: 0.83
Nodes (3): die(), ok(), check-baikal-screenshot-never-again.sh script

### Community 138 - "Community 138"
Cohesion: 0.83
Nodes (3): die(), ok(), check-boot-order.sh script

### Community 139 - "Community 139"
Cohesion: 0.83
Nodes (3): install_fm_actions(), patch_jwmrc(), enable-desktop-icon-align-ps4.sh script

### Community 140 - "Community 140"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_jwmrc(), enable-kb-tray-ps4.sh script

### Community 141 - "Community 141"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_jwmrc(), enable-tray-order-ps4.sh script

### Community 142 - "Community 142"
Cohesion: 0.83
Nodes (3): _cpsame(), mk48(), enable-tray-uniform-lightshot-ps4.sh script

### Community 144 - "Community 144"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-blueman-manager-wrap.sh script, XDG_RUNTIME_DIR

### Community 145 - "Community 145"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-blueman-tray.sh script, XDG_RUNTIME_DIR

### Community 146 - "Community 146"
Cohesion: 0.67
Nodes (3): DISPLAY, log(), ps4-hdmi-mode-bounce.sh script

### Community 147 - "Community 147"
Cohesion: 0.67
Nodes (3): capture_x11(), DISPLAY, ps4-hdmi-screenshot.sh script

### Community 148 - "Community 148"
Cohesion: 0.67
Nodes (3): alive(), ps4-kb-tray.sh script, XDG_RUNTIME_DIR

### Community 149 - "Community 149"
Cohesion: 0.67
Nodes (3): alive(), ps4-lan-tray.sh script, XDG_RUNTIME_DIR

### Community 150 - "Community 150"
Cohesion: 0.67
Nodes (3): alive(), ps4-lightshot-tray.sh script, XDG_RUNTIME_DIR

### Community 152 - "Community 152"
Cohesion: 0.83
Nodes (3): _log(), ps4-orbis-reboot.sh script, sysw()

### Community 153 - "Community 153"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_one(), ps4-tray-apply.sh script

### Community 154 - "Community 154"
Cohesion: 0.50
Nodes (3): DISPLAY, ps4-wifi-gui.sh script, XDG_RUNTIME_DIR

### Community 155 - "Community 155"
Cohesion: 0.67
Nodes (3): alive(), ps4-wifi-tray.sh script, XDG_RUNTIME_DIR

### Community 156 - "Community 156"
Cohesion: 0.67
Nodes (3): DISPLAY, patch_one(), restore-jwm-start-menu-ps4.sh script

### Community 158 - "Community 158"
Cohesion: 0.67
Nodes (3): SettingsScreen, Main, Picker

## Knowledge Gaps
- **425 isolated node(s):** `kKernelSbAeolia`, `kKernelSbAeoliaBelize`, `kKernelSbAll`, `kKernelSbBaikal`, `kKernelSbBelize` (+420 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 886 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **100 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `LinuxLoaderView` connect `Community 3` to `Community 2`, `Community 37`, `Community 38`, `Community 8`, `Community 74`, `Community 12`, `Community 78`, `Community 79`, `Community 48`, `Community 15`, `Community 50`, `Community 19`, `Community 25`, `Community 61`?**
  _High betweenness centrality (0.037) - this node is a cross-community bridge._
- **Are the 15 inferred relationships involving `Graphics` (e.g. with `CreditView::Render()` and `drawHintRow()`) actually correct?**
  _`Graphics` has 15 INFERRED edges - model-reasoned connections that need verification._
- **What connects `kKernelSbAeolia`, `kKernelSbAeoliaBelize`, `kKernelSbAll` to the rest of the system?**
  _425 weakly-connected nodes found - possible missing edges._
- **Should `Community 0` be split into smaller, more focused modules?**
  _Cohesion score 0.0603448275862069 - nodes in this community are weakly interconnected._
- **Why does `Controller` connect `Community 9` to `Community 3`, `Community 134`, `Community 8`, `Community 27`, `Community 12`, `Community 108`, `Community 124`, `Community 19`, `Community 25`, `Community 90`, `Community 91`, `Community 92`?**
  _High betweenness centrality (0.032) - this node is a cross-community bridge._
- **Are the 6 inferred relationships involving `Controller` (e.g. with `CreditView::Update()` and `LinuxLoaderView::LeaveSubScreen()`) actually correct?**
  _`Controller` has 6 INFERRED edges - model-reasoned connections that need verification._
- **Should `Community 1` be split into smaller, more focused modules?**
  _Cohesion score 0.07723855092276145 - nodes in this community are weakly interconnected._