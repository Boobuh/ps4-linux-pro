# PS4 Linux launcher — ProsperoEden (Switch UI) inspiration

Goal: match the **feel** of [ProsperoEden Switch UI Edition](https://github.com/KernelForgeLabs/ProsperoEden-Switch-UI) on PS5, adapted for this **PS4 OpenOrbis** app (Gnm + FreeType, not OpenGL).

## Reference repos (full UI on GitHub)

| Repo | Role |
|------|------|
| [KernelForgeLabs/ProsperoEden-Switch-UI](https://github.com/KernelForgeLabs/ProsperoEden-Switch-UI) | **Switch UI launcher** in `headless/` — OpenGL, left rail (Home / Library / Multiplayer / Settings / About), boot transition, Switch Dark theme |
| [kasobos67/SwitchLauncher](https://github.com/kasobos67/SwitchLauncher) | Lua launcher pack for stock **ProsperoEden** (`/data/prosperoeden/launchers/switch-ui/`) |
| [heydemoura/ProsperoEden](https://github.com/heydemoura/ProsperoEden) | Upstream PS5 Eden port (`PPSA99008`) |

ProsperoEden launcher highlights (from upstream README):

- Animated **OpenGL** UI with SFX and **loading cover** while a game starts.
- Opens over the system launch picture: **logo moves into place** as the menu arrives (any button skips).
- **Left rail**; **L1/R1** change section; **Switch Dark** bundled theme.

## What we can do on PS4 Linux PKG

| ProsperoEden | PS4 Linux launcher (this repo) |
|--------------|--------------------------------|
| OpenGL `headless/` launcher | **Gnm** framebuffer + `Graphics.cpp` |
| Five sections + library covers | Single **install/boot** menu (Linux kexec) — rail is decorative + future tabs |
| Themezer wallpapers | Static **Switch Dark–style** palette in `Ps4LinuxUiTheme.h` |
| GL transitions | **Slide-in** left panel + eased intro (`m_UiIntroT`) |

We **do not** embed ProsperoEden's `headless/` code (PS5-only, OpenGL, GPL). This is a **visual/interaction subset**.

## Build flag

Default **off** in `Makefile`: `PS4LINUX_PROSPERO_EDEN_UI=0` (static blue menu — make boot work first).

Set `PS4LINUX_PROSPERO_EDEN_UI=1` to restore Switch-style chrome (no menu slide animations).

## Menu select / switch animation (implemented)

With `PS4LINUX_PROSPERO_EDEN_UI=1`:

- **Up/Down** moves logical selection; the **highlight pill** interpolates vertically (~`PS4LINUX_PE_MENU_SLIDE_MS`) instead of snapping.
- Cyan **accent bar** on the left of the pill (Switch-style).
- Same behaviour on **install GB**, **VRAM**, and **kernel** pickers.

Not ported from Eden (yet): horizontal **screen** transitions, L1/R1 section changes, menu **sound** effects, or OpenGL blur panels.

## Future (if you want closer parity)

1. Port **section rail** (Home = main, Settings = existing pickers) with L1/R1.
2. **Launch block** screen = Prospero-style cover + progress (already has phase line + bar).
3. Optional SFX under `/app0/assets/sfx/` (Orbis audio).