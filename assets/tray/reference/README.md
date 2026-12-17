# Tray visual restore reference (golden 2026-12-17)

Known-good HDMI crops for before/after checks and “does restore look right?”:

| File | What |
|------|------|
| `ps4-tray-full-bar.png` | Full top bar — Start mushroom, pager, UA gothic mid-clock, shortcuts, EN/UA |
| `ps4-tray-icons-right.png` | Right strip — lightshot, wifi, lan, bt, sound, language StatusIcon |
| `sound-slot.png` / `bluetooth-slot.png` | Glyph rebuild references |

**SoT:** shortcuts icons-only (no `label=`), clock between Spacers, language = Dock StatusIcon (no tray reload on toggle). See `docs/PS4-TRAY.md` and `scripts/linux-postinstall/assets/psxitarch-safe-default/`.
