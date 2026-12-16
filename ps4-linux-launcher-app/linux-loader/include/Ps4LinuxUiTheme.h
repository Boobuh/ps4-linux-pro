#ifndef PS4_LINUX_UI_THEME_H
#define PS4_LINUX_UI_THEME_H

#include "Graphics.h"

// Legacy Sony-blue chrome (PS4LINUX_PROSPERO_EDEN_UI=0).
inline constexpr Color PS4LINUX_UI_BG_LEGACY = {0x0A, 0x3D, 0x8C, 0xFF};
inline constexpr Color PS4LINUX_UI_BG_PANEL_LEGACY = {0x06, 0x2A, 0x66, 0xFF};

// ProsperoEden Switch UI — Switch Dark–inspired (see docs/PS4-LINUX-LAUNCHER-PROSPERO-EDEN-UI.md).
inline constexpr Color PS4LINUX_PE_BG = {0x12, 0x12, 0x14, 0xFF};
inline constexpr Color PS4LINUX_PE_BG_PANEL = {0x1E, 0x1E, 0x22, 0xF0};
inline constexpr Color PS4LINUX_PE_RAIL = {0x2D, 0x2D, 0x33, 0xFF};
inline constexpr Color PS4LINUX_PE_RAIL_ACCENT = {0x2B, 0x9C, 0xE8, 0xFF}; // Switch-style cyan accent
inline constexpr int PS4LINUX_PE_DOCK_W = 72;
inline constexpr int PS4LINUX_PE_PANEL_W = 520;
inline constexpr int PS4LINUX_PE_INTRO_MS = 520;
/// How fast the menu selection pill slides between rows (ProsperoEden-like).
inline constexpr int PS4LINUX_PE_MENU_SLIDE_MS = 200;
inline constexpr int PS4LINUX_PE_MENU_ACCENT_W = 5;

#if defined(PS4LINUX_PROSPERO_EDEN_UI) && PS4LINUX_PROSPERO_EDEN_UI
inline constexpr Color PS4LINUX_UI_BG = PS4LINUX_PE_BG;
inline constexpr Color PS4LINUX_UI_BG_PANEL = PS4LINUX_PE_BG_PANEL;
inline constexpr Color PS4LINUX_MENU_ROW_HI = {0x3A, 0x3A, 0x44, 0xFF};
inline constexpr Color PS4LINUX_MENU_ROW_LO = {0x28, 0x28, 0x30, 0xFF};
inline constexpr Color PS4LINUX_HINT_ROW_BG = {0x22, 0x22, 0x28, 0xFF};
#else
inline constexpr Color PS4LINUX_UI_BG = PS4LINUX_UI_BG_LEGACY;
inline constexpr Color PS4LINUX_UI_BG_PANEL = PS4LINUX_UI_BG_PANEL_LEGACY;
inline constexpr Color PS4LINUX_MENU_ROW_HI = {0x28, 0x58, 0x88, 0xFF};
inline constexpr Color PS4LINUX_MENU_ROW_LO = {0x10, 0x32, 0x72, 0xFF};
inline constexpr Color PS4LINUX_HINT_ROW_BG = {0x0C, 0x28, 0x5C, 0xFF};
#endif

// TV overscan safe margin (~5% of 1920) — menu uses this instead of raw BORDER_X where noted.
inline constexpr int PS4LINUX_SAFE_X = 128;
inline constexpr int PS4LINUX_CONTENT_MAX_W = 1664;

// Menu rows / hint chips (TV-safe touch targets).
inline constexpr int PS4LINUX_MENU_PAD_X = 28;
inline constexpr int PS4LINUX_MENU_PAD_Y = 14;
inline constexpr int PS4LINUX_MENU_ROW_H = 52;
inline constexpr int PS4LINUX_MENU_ROW_GAP = 10;
inline constexpr int PS4LINUX_HINT_ROW_H = 40;
inline constexpr int PS4LINUX_HINT_PAD_Y = 11;

#endif