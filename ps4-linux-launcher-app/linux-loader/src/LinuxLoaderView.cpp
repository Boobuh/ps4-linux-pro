// PS4 Linux — loads ps4-linux-loader kexec bin from internal HDD
#include "BuildVersion.h"
#include "LinuxLoaderView.h"
#include "Ps4LinuxUiTheme.h"

#include <unistd.h>

#include <cerrno>
#include <cstdio>
#include <string>
#include <vector>

#include "App.h"
#include "AppFileLog.h"
#include "Controller.h"
#include "FailSafe.h"
#include "Graphics.h"
#include "ArchGrowLogic.h"
#include "LinuxBootConfig.h"
#include "BootDisplayMode.h"
#include "InitramfsSelect.h"
#include "KernelDownload.h"
#include "LinuxBootStackCheck.h"
#include "LinuxInstallDetect.h"
#include "PlatformDetect.h"
#include "Resource.h"
#if !defined(PS4LINUX_NO_SETTINGS)
#include "SettingsView.h"
#endif
#include "Utility.h"
#include "libLog.h"
#include "notifi.h"

static bool pathReadable(const char *p_Path) {
  return p_Path != nullptr && access(p_Path, R_OK) == 0;
}

static std::string binPathForGoldHen(const std::string &path) {
  if (path.empty()) {
    return path;
  }
  if (path.size() >= 4 && path.compare(path.size() - 4, 4, ".bin") == 0) {
    return path;
  }
  if (path.size() >= 4 && path.compare(path.size() - 4, 4, ".elf") == 0) {
    const std::string bin = path.substr(0, path.size() - 4) + ".bin";
    if (pathReadable(bin.c_str())) {
      return bin;
    }
  }
  return path;
}

static std::string elfPathForShellcode(const std::string &path) {
  if (path.empty()) {
    return path;
  }
  if (path.size() >= 4 && path.compare(path.size() - 4, 4, ".elf") == 0) {
    return path;
  }
  if (path.size() >= 4 && path.compare(path.size() - 4, 4, ".bin") == 0) {
    const std::string elf = path.substr(0, path.size() - 4) + ".elf";
    if (pathReadable(elf.c_str())) {
      return elf;
    }
  }
  return path;
}

float LinuxLoaderView::EaseOutCubic(float t) {
  // Menu animations disabled — keep helper for compile compatibility.
  (void)t;
  return 1.f;
}

void LinuxLoaderView::TickUiIntro() {
  // No intro slide — show final layout immediately.
  m_UiIntroT = 1.f;
}

static int textStartXInBox(int boxX, int boxW, int textW) {
  const int pad = PS4LINUX_MENU_PAD_X;
  if (textW <= boxW - pad * 2) {
    return boxX + (boxW - textW) / 2;
  }
  return boxX + pad;
}

static int textBaselineYInBox(int boxY, int boxH, int fontPx) {
  return boxY + (boxH + fontPx) / 2 - 6;
}

static void drawTextCenteredInWidth(Graphics *g, Resource *res, int x, int w, int y, int fontPx,
                                    const std::string &text, Color fg) {
  g->SetFontSize(res->m_Typefaces, fontPx);
  FontSize ts {};
  g->GetTextSize(text, res->m_Typefaces, &ts);
  const int tx = textStartXInBox(x, w, ts.width);
  g->DrawText(text, res->m_Typefaces, tx, y, fg, fg);
}

static void drawTextCenteredInBox(Graphics *g, Resource *res, int x, int y, int w, int h, int fontPx,
                                  const std::string &text, Color fg, Color bg) {
  g->SetFontSize(res->m_Typefaces, fontPx);
  FontSize ts {};
  g->GetTextSize(text, res->m_Typefaces, &ts);
  const int tx = textStartXInBox(x, w, ts.width);
  const int ty = textBaselineYInBox(y, h, fontPx);
  g->DrawText(text, res->m_Typefaces, tx, ty, bg, fg);
}

static void drawMenuRow(Graphics *g, Resource *res, int x, int y, int w, const std::string &label, bool selected,
                        Color fgHi, Color fgDim) {
  const Color bg = selected ? PS4LINUX_MENU_ROW_HI : PS4LINUX_MENU_ROW_LO;
  g->DrawRectangle(x, y, w, PS4LINUX_MENU_ROW_H, bg);
  if (selected) {
    g->DrawRectangle(x, y, 4, PS4LINUX_MENU_ROW_H, PS4LINUX_FOCUS);
  }
  const Color fg = selected ? fgHi : fgDim;
  g->SetFontSize(res->m_Typefaces, DEFAULT_FONT_SIZE);
  const int ty = textBaselineYInBox(y, PS4LINUX_MENU_ROW_H, DEFAULT_FONT_SIZE);
  g->DrawText(label, res->m_Typefaces, x + PS4LINUX_MENU_PAD_X + (selected ? 4 : 0), ty, bg, fg);
}

/// Mockup label|value row (left label, right muted value).
static void drawMenuRowLabeled(Graphics *g, Resource *res, int x, int y, int w, const std::string &label,
                               const std::string &value, bool selected, Color fgHi, Color fgDim, Color fgSub) {
  const Color bg = selected ? PS4LINUX_MENU_ROW_HI : PS4LINUX_MENU_ROW_LO;
  g->DrawRectangle(x, y, w, PS4LINUX_MENU_ROW_H, bg);
  if (selected) {
    g->DrawRectangle(x, y, 4, PS4LINUX_MENU_ROW_H, PS4LINUX_FOCUS);
  }
  const Color fg = selected ? fgHi : fgDim;
  const Color vf = selected ? fgHi : fgSub;
  g->SetFontSize(res->m_Typefaces, DEFAULT_FONT_SIZE);
  const int ty = textBaselineYInBox(y, PS4LINUX_MENU_ROW_H, DEFAULT_FONT_SIZE);
  const int textX = x + PS4LINUX_MENU_PAD_X + (selected ? 4 : 0);
  g->DrawText(label, res->m_Typefaces, textX, ty, bg, fg);
  if (!value.empty()) {
    FontSize ts {};
    g->GetTextSize(value, res->m_Typefaces, &ts);
    g->DrawText(value, res->m_Typefaces, x + w - PS4LINUX_MENU_PAD_X - ts.width, ty, bg, vf);
  }
}

static int chipWidth(Graphics *g, Resource *res, const std::string &text) {
  g->SetFontSize(res->m_Typefaces, DEFAULT_FONT_SIZE - 4);
  FontSize ts {};
  g->GetTextSize(text, res->m_Typefaces, &ts);
  // Pill ends add full height diameter beyond text pad.
  return ts.width + PS4LINUX_CHIP_PAD_X * 2 + (PS4LINUX_CHIP_H - 2);
}

static void fillDisk(Graphics *g, int cx, int cy, int r, Color c) {
  if (r <= 0) {
    return;
  }
  const int r2 = r * r;
  for (int dy = -r; dy <= r; ++dy) {
    for (int dx = -r; dx <= r; ++dx) {
      if (dx * dx + dy * dy <= r2) {
        g->DrawPixel(cx + dx, cy + dy, c);
      }
    }
  }
}

/// Mockup pill chip (border-radius: 999px) — rounded caps, not square boxes.
static void fillHPill(Graphics *g, int x, int y, int w, int h, Color c) {
  if (w <= 0 || h <= 0) {
    return;
  }
  const int r = h / 2;
  if (w <= h) {
    fillDisk(g, x + w / 2, y + r, r, c);
    return;
  }
  fillDisk(g, x + r, y + r, r, c);
  fillDisk(g, x + w - r - 1, y + r, r, c);
  g->DrawRectangle(x + r, y, w - 2 * r, h, c);
}

static void drawChip(Graphics *g, Resource *res, int x, int y, const std::string &text, Color fg, bool ok) {
  const int chipW = chipWidth(g, res, text);
  const Color border = ok ? PS4LINUX_CHIP_OK_BORDER : PS4LINUX_CHIP_BORDER;
  fillHPill(g, x, y, chipW, PS4LINUX_CHIP_H, border);
  fillHPill(g, x + 1, y + 1, chipW - 2, PS4LINUX_CHIP_H - 2, PS4LINUX_CHIP_BG);
  g->SetFontSize(res->m_Typefaces, DEFAULT_FONT_SIZE - 4);
  const int ty = textBaselineYInBox(y, PS4LINUX_CHIP_H, DEFAULT_FONT_SIZE - 4);
  g->DrawText(text, res->m_Typefaces, x + PS4LINUX_CHIP_PAD_X + (PS4LINUX_CHIP_H / 2 - 2), ty, PS4LINUX_CHIP_BG, fg);
}

static void drawSectionLabel(Graphics *g, Resource *res, int x, int y, int w, const char *title) {
  g->SetFontSize(res->m_Typefaces, DEFAULT_FONT_SIZE - 5);
  FontSize ts {};
  const std::string text(title);
  g->GetTextSize(text, res->m_Typefaces, &ts);
  const int ty = y + (PS4LINUX_SECTION_H + (DEFAULT_FONT_SIZE - 5)) / 2 - 4;
  g->DrawText(text, res->m_Typefaces, x + 4, ty, PS4LINUX_UI_BG, PS4LINUX_DIM);
  (void)w;
}

void LinuxLoaderView::ResetSelectionHighlight() { m_SelectionHighlightY = -1.f; }

void LinuxLoaderView::TickSelectionHighlight(float targetY) {
  // No sliding selection pill — snap.
  m_SelectionHighlightY = targetY;
}

void LinuxLoaderView::DrawMenuRowsWithSlidingSelect(int menuX, int menuW, int rowY0, int rowStep,
                                                    const std::vector<std::string> &labels, int selectedIndex,
                                                    Color fgHi, Color fgDim) {
  Graphics *g = m_App->Graph;
  Resource *res = m_App->Res;
  const int count = static_cast<int>(labels.size());
  for (int i = 0; i < count; i++) {
    drawMenuRow(g, res, menuX, rowY0 + i * rowStep, menuW, labels[static_cast<size_t>(i)], i == selectedIndex, fgHi,
                fgDim);
  }
}

struct MenuGeom {
  int brandX;
  int brandW;
  int menuX;
  int menuW;
};

static MenuGeom menuGeom(int screenW) {
  MenuGeom g {};
  g.brandX = PS4LINUX_SAFE_X;
  g.brandW = (screenW - g.brandX * 2 > PS4LINUX_CONTENT_MAX_W) ? PS4LINUX_CONTENT_MAX_W : (screenW - g.brandX * 2);
  g.menuW = (g.brandW > PS4LINUX_HOME_MENU_MAX_W) ? PS4LINUX_HOME_MENU_MAX_W : g.brandW;
  g.menuX = g.brandX + (g.brandW - g.menuW) / 2;
  return g;
}

static void drawBrand(Graphics *gfx, Resource *res, const MenuGeom &geo, const char *subLine) {
  drawTextCenteredInWidth(gfx, res, geo.brandX, geo.brandW, 56, HEADER_FONT_SIZE, "PS4 Linux",
                          Color{0xFF, 0xFF, 0xFF, 0xFF});
  drawTextCenteredInWidth(gfx, res, geo.brandX, geo.brandW, 92, DEFAULT_FONT_SIZE - 2, subLine, PS4LINUX_SUB);
}

static void drawNavFooter(Graphics *gfx, Resource *res, Controller *ctrl, const MenuGeom &geo, int screenH) {
  const char *nav = PS4LINUX_PAD_LEGEND;
  if (ctrl->HasDualShockPad()) {
    nav = PS4LINUX_PAD_LEGEND;
  } else if (ctrl->HasTvRemotePad()) {
    nav = PS4LINUX_TV_LEGEND;
  } else if (ctrl->HasUsbKeyboard()) {
    nav = PS4LINUX_KB_LEGEND;
  }
  char footer[192];
  std::snprintf(footer, sizeof(footer), "%s  ·  v%s APP %s", nav, PS4_LINUX_PKG_VERSION, PS4_LINUX_PKG_APP_VER);
  drawTextCenteredInWidth(gfx, res, geo.brandX, geo.brandW, screenH - 40, DEFAULT_FONT_SIZE - 4, footer, PS4LINUX_DIM);
}

static void splitMenuLine(const std::string &line, std::string &label, std::string &value) {
  const size_t cut = line.find(" — ");
  if (cut == std::string::npos) {
    label = line;
    value.clear();
    return;
  }
  label = line.substr(0, cut);
  value = line.substr(cut + 5);
}

/// GoldHEN socket needs a real kexec `.bin` (not ELF/FSELF). `linux-1024mb.bin` from sync is often ELF bytes.
static std::string pickGoldHenSocketBin() {
  static const char *kCandidates[] = {
      "/data/payloads/linux-1024mb.bin",
      "/data/payloads/payload-1100-1gb-pro-baikal.bin",
      "/data/payloads/linux-1gb-pro-baikal.bin",
      "/data/payloads/payload-1100-2gb-pro-baikal.bin",
      "/data/payloads/payload-1100-3gb-pro-baikal.bin",
      "/data/payloads/payload-1100-4gb-pro-baikal.bin",
  };
  for (const char *path : kCandidates) {
    if (pathReadable(path) && failSafeIsKexecBinPayload(path)) {
      return path;
    }
  }
  return {};
}

static constexpr int kArchPresets[] = {50, 75, 100, 125, 150, 160, 200};
static constexpr int kArchPresetCount = static_cast<int>(sizeof(kArchPresets) / sizeof(kArchPresets[0]));
static constexpr int kArchPickerCustomIndex = kArchPresetCount;
static constexpr int kArchPickerCount = kArchPresetCount + 1;

static constexpr int kVramOptions[] = {512, 1024, 2048, 4096};
static constexpr int kVramOptionCount = static_cast<int>(sizeof(kVramOptions) / sizeof(kVramOptions[0]));

void LinuxLoaderView::LeaveSubScreen() {
  m_App->Ctrl->SetTextEntryMode(false);
  m_SubScreen = SubScreen::None;
  ResetSelectionHighlight();
}

void LinuxLoaderView::SeedManualArchGbText(int gb) {
  char buf[16];
  std::snprintf(buf, sizeof(buf), "%d", LinuxBootConfig::ClampArchGb(gb));
  m_ManualArchGbText = buf;
  m_ManualArchGb = LinuxBootConfig::ClampArchGb(gb);
  m_ManualArchGbFresh = true;
}

static int readFirstPositiveGbFile(const char *const *paths, int pathCount) {
  for (int i = 0; i < pathCount; ++i) {
    std::string raw;
    if (!Utility::ReadTextFile(paths[i], raw) || raw.empty()) {
      continue;
    }
    int digits = 0;
    for (char c : raw) {
      if (c >= '0' && c <= '9') {
        digits = digits * 10 + (c - '0');
        if (digits > ArchGrow::kArchGbMax * 10) {
          break;
        }
      } else if (digits > 0) {
        break;
      }
    }
    if (digits > 0) {
      return ArchGrow::ClampArchGb(digits);
    }
  }
  return 0;
}

static ArchGrow::GrowStatusInfo readGrowStatusFromDisk() {
  for (int i = 0; i < ArchGrow::kOrbisGrowStatusPathCount; ++i) {
    std::string raw;
    if (!Utility::ReadTextFile(ArchGrow::kOrbisGrowStatusPaths[i], raw) || raw.empty()) {
      continue;
    }
    const ArchGrow::GrowStatusInfo st = ArchGrow::ParseGrowStatusText(raw.c_str());
    if (st.state != ArchGrow::GrowState::Unknown || st.imgGb > 0) {
      return st;
    }
  }
  return {};
}

static bool growFlagPresentOnDisk() {
  for (int i = 0; i < ArchGrow::kOrbisGrowFlagPathCount; ++i) {
    if (pathReadable(ArchGrow::kOrbisGrowFlagPaths[i])) {
      return true;
    }
  }
  return false;
}

static int readSizeSoTGb() {
  static constexpr const char *kInstallGbPaths[] = {
      "/data/linux/boot/ps4-install-gb.txt",
      "/user/system/boot/ps4-install-gb.txt",
  };
  const int fromSoT = readFirstPositiveGbFile(ArchGrow::kOrbisSizeSoTPaths, ArchGrow::kOrbisSizeSoTPathCount);
  if (fromSoT > 0) {
    return fromSoT;
  }
  return readFirstPositiveGbFile(kInstallGbPaths, 2);
}

int LinuxLoaderView::ActiveSlotCurrentGb() const {
  if (!m_Install.IsReady()) {
    return 0;
  }
  const bool ubuntu = m_Config.activeSlot == DistroKind::Ubuntu;
  const int slotGb = ubuntu ? m_Install.disk.UbuntuLogicalGbCeil() : m_Install.disk.ArchLogicalGbCeil();
  int probed = slotGb > 0 ? slotGb : (m_Install.archImgSizeGb > 0 ? m_Install.archImgSizeGb : 0);
  // Arch grow-status is for Arch.img only (Orbis often cannot stat /user/home/Arch.img).
  if (ubuntu) {
    return probed;
  }
  const ArchGrow::GrowStatusInfo st = readGrowStatusFromDisk();
  const int sizeSoT = readSizeSoTGb();
  const int effective = ArchGrow::EffectiveCurrentGb(probed, st.imgGb, ArchGrow::GrowStateIsComplete(st.state),
                                                    sizeSoT, growFlagPresentOnDisk());
  if (effective != probed) {
    APP_LOG_INFO("ActiveSlotCurrentGb: probed=%d status=%d/%d sot=%d flag=%d -> %d", probed, st.imgGb,
                 static_cast<int>(st.state), sizeSoT, growFlagPresentOnDisk() ? 1 : 0, effective);
  }
  return effective > 0 ? effective : probed;
}

int LinuxLoaderView::MinAllowedArchGb() const {
  const int curGb = ActiveSlotCurrentGb();
  if (m_Install.IsReady() && curGb > LinuxBootConfig::kArchGbMin) {
    return curGb;
  }
  return LinuxBootConfig::kArchGbMin;
}

int LinuxLoaderView::MaxAllowedArchGb() const {
  const int minGb = MinAllowedArchGb();
  int maxGb = LinuxBootConfig::kArchGbMax;
  const int freeGb = m_Install.disk.FreeGbFloor();
  if (freeGb >= 0) {
    const int curGb = ActiveSlotCurrentGb();
    const int headroom = freeGb > 10 ? (freeGb - 10) : 0;
    const int byDisk = (m_Install.IsReady() && curGb > 0) ? (curGb + headroom) : headroom;
    if (byDisk < maxGb) {
      maxGb = byDisk;
    }
  }
  return maxGb < minGb ? minGb : maxGb;
}

void LinuxLoaderView::SyncManualArchGbFromText() {
  if (m_ManualArchGbText.empty()) {
    m_ManualArchGb = 0;
    return;
  }
  int v = 0;
  for (char c : m_ManualArchGbText) {
    if (c < '0' || c > '9') {
      continue;
    }
    if (v > LinuxBootConfig::kArchGbMax) {
      break;
    }
    v = v * 10 + (c - '0');
  }
  // Cap at max while typing; min clamp only on save so "1"→"150" does not jump to 50.
  if (v > LinuxBootConfig::kArchGbMax) {
    v = LinuxBootConfig::kArchGbMax;
  }
  m_ManualArchGb = v;
}

LinuxLoaderView::LinuxLoaderView(Application *p_App)
    : m_App(p_App), m_FailChoice(0), m_BootAnyway(false), m_Launching(false), m_BootInProgress(false),
      m_LaunchBlockUi(false), m_LaunchFailed(false), m_LastLaunchTime(0), m_LaunchBlockStart(0), m_MenuIndex(0),
      m_SubScreen(SubScreen::None), m_PickerSelected(0), m_ManualArchGb(LinuxBootConfig::kArchGbDefault),
      m_ManualArchGbFresh(true), m_UiIntroT(0.f), m_SelectionHighlightY(-1.f) {
  m_Config.Load();
  if (!pathReadable(LinuxBootConfig::kConfigPath)) {
    PlatformInfo info = DetectPlatform();
    ApplyRecommendedDefaults(m_Config, info);
  }
  m_Config.Normalize();
  RefreshPaths();
}

void LinuxLoaderView::RefreshPaths(bool forceDiskRefresh) {
  m_Config.Load();
  m_PayloadPath = m_Config.ResolvePayloadPath();
  m_Platform = DetectPlatform();
  m_Install = DetectLinuxInstallOnHdd(forceDiskRefresh);
  APP_LOG_INFO("Install detect: %s", m_Install.summaryLine.c_str());
  if (!m_Install.diskLine.empty()) {
    APP_LOG_INFO("Disk cache: %s%s", m_Install.diskLine.c_str(),
                 forceDiskRefresh ? " (forced refresh)" : (m_Install.disk.loadedFromCache ? " (cached)" : " (probed)"));
  }
  if (m_MenuIndex >= MainMenuCount()) {
    m_MenuIndex = MainMenuCount() - 1;
  }
  if (m_MenuIndex < 0) {
    m_MenuIndex = 0;
  }

  if (m_PayloadPath.empty()) {
    m_StatusLine = "Missing loader in /data/payloads/ (run Mac sync)";
  } else {
    m_StatusLine = std::string("Loader: ") + m_PayloadPath;
  }

  const BootStackStatus stack = InspectBootStack();
  m_KernelLabel = stack.kernelLabel;
  if (stack.ReadyForLaunch()) {
    m_BootCheckLine = stack.StatusLine();
    if (!m_Install.IsReady()) {
      m_BootCheckLine += " | ";
      m_BootCheckLine += m_Install.summaryLine;
    }
  } else {
    m_BootCheckLine = stack.StatusLine();
    if (!m_Install.IsReady() && !m_Install.summaryLine.empty()) {
      m_BootCheckLine += " | ";
      m_BootCheckLine += m_Install.summaryLine;
    }
  }
  APP_LOG_INFO("Boot stack: kernel=%lld ok=%d initramfs=%lld ok=%d label=%s",
               static_cast<long long>(stack.kernelBytes), stack.kernelSizeOk ? 1 : 0,
               static_cast<long long>(stack.initramfsBytes), stack.initramfsSizeOk ? 1 : 0,
               m_KernelLabel.c_str());

  const int freeGb = m_Install.disk.FreeGbFloor();
  std::string hw;
  if (freeGb >= 0) {
    Utility::StrSprintf(hw, "Board: %s | Install %d GB | Free %d GB | VRAM %d MB | %s",
                        m_Platform.southbridgeName.c_str(), m_Config.archGb, freeGb, m_Config.vramMb,
                        BootDisplay::StatusChip(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot)));
  } else {
    Utility::StrSprintf(hw, "Board: %s | Install %d GB | VRAM %d MB | %s", m_Platform.southbridgeName.c_str(),
                        m_Config.archGb, m_Config.vramMb,
                        BootDisplay::StatusChip(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot)));
  }
  m_HardwareLine = hw;
  if (!m_Install.archImgPath.empty()) {
    APP_LOG_INFO("Install arch path: %s", m_Install.archImgPath.c_str());
  }

  // Autodetect default size = durable current GB. No grow pending → lock archGb to cur
  // (NEVER-AGAIN: config/meta stuck at 100 while image is 150 left a fake "change/grow" row).
  // NEVER-AGAIN 2026-12-18: pending grow-gb=160 with archGb stuck at 150 hid "Grow 150→160".
  if (m_Install.IsReady()) {
    const int curGb = ActiveSlotCurrentGb();
    if (curGb > 0) {
      const int flagGb = readFirstPositiveGbFile(ArchGrow::kOrbisGrowFlagPaths, ArchGrow::kOrbisGrowFlagPathCount);
      const int sotGb = readSizeSoTGb();
      const int wantGb = ArchGrow::DesiredArchGbFromPending(m_Config.archGb, curGb, flagGb, sotGb);
      if (wantGb > m_Config.archGb) {
        APP_LOG_INFO("RefreshPaths: adopt pending target archGb %d -> %d (flag=%d sot=%d)", m_Config.archGb,
                     wantGb, flagGb, sotGb);
        m_Config.archGb = wantGb;
        (void)m_Config.Save();
      }
      const bool pendingGrow = ArchGrow::ShouldArmGrow(curGb, m_Config.archGb) || flagGb > curGb;
      if (!pendingGrow) {
        if (m_Config.archGb != curGb) {
          APP_LOG_INFO("RefreshPaths: autodetect archGb %d -> %d (default = image size)", m_Config.archGb,
                       curGb);
          m_Config.archGb = curGb;
          (void)m_Config.Save();
        }
        (void)m_Config.WriteGrowPartitionFlag(curGb, curGb);
      } else if (m_Config.archGb < curGb) {
        APP_LOG_INFO("RefreshPaths: bump archGb %d -> %d (image already larger)", m_Config.archGb, curGb);
        m_Config.archGb = curGb;
        (void)m_Config.Save();
        (void)m_Config.WriteGrowPartitionFlag(curGb, m_Config.archGb);
      } else if (ArchGrow::ShouldArmGrow(curGb, m_Config.archGb)) {
        // Keep size SoT + grow-gb armed while UI shows Grow cur→want (do not wait for Boot).
        (void)m_Config.WriteGrowPartitionFlag(curGb, m_Config.archGb);
      }
    }
  }

  RefreshKernelOptions();
  RefreshInitramfsOptions();
  CacheInitramfsReport();
}

void LinuxLoaderView::RefreshKernelOptions() {
  m_KernelOptions = KernelDownload::ListOptions(m_Platform.southbridge);
  APP_LOG_INFO("Kernel options: %d (sb=%s)", static_cast<int>(m_KernelOptions.size()),
               m_Platform.southbridgeName.c_str());
}

void LinuxLoaderView::CacheInitramfsReport() {
  const BootStackStatus stack = InspectBootStack();
  const char *kern = stack.kernelId.empty() ? nullptr : stack.kernelId.c_str();
  m_InitramfsReport = InitramfsSelect::VerifyActive(m_Platform.southbridge, kern);
  char buf[160];
  if (m_InitramfsReport.ok) {
    std::snprintf(buf, sizeof(buf), "%s · %lld B · matches %s", m_InitramfsReport.activeId.c_str(),
                  static_cast<long long>(m_InitramfsReport.bytes),
                  stack.kernelId.empty() ? "kernel" : stack.kernelId.c_str());
  } else {
    std::snprintf(buf, sizeof(buf), "%s · need %s · %s",
                  m_InitramfsReport.activeId.empty() ? "missing" : m_InitramfsReport.activeId.c_str(),
                  m_InitramfsReport.requiredId.empty() ? "?" : m_InitramfsReport.requiredId.c_str(),
                  m_InitramfsReport.reason.c_str());
  }
  m_InitramfsLabel = buf;
}

bool LinuxLoaderView::DownloadFreshInitramfs() {
  const BootStackStatus stack = InspectBootStack();
  const char *kern = stack.kernelId.empty() ? nullptr : stack.kernelId.c_str();
  const std::string want = InitramfsSelect::RequiredIdFor(m_Platform.southbridge, kern);
  RefreshInitramfsOptions();
  const InitramfsOption *pick = nullptr;
  for (const auto &o : m_InitramfsOptions) {
    if (o.id == want) {
      pick = &o;
      break;
    }
  }
  if (pick == nullptr) {
    EndLaunchBlockUiFailed("No initramfs for this kernel");
    return false;
  }
  if (pick->canDownload) {
    m_LaunchPhaseLine = "Downloading fresh initramfs…";
    const InitramfsSelect::DownloadResult r = InitramfsSelect::DownloadAndActivate(*pick, kern);
    if (!r.ok) {
      EndLaunchBlockUiFailed(r.error.empty() ? "Initramfs download failed" : r.error.c_str());
      return false;
    }
  } else if (pick->onDisk) {
    if (!InitramfsSelect::Activate(pick->path.c_str(), pick->id.c_str(), kern)) {
      EndLaunchBlockUiFailed("Could not activate correct initramfs");
      return false;
    }
  } else {
    EndLaunchBlockUiFailed("No download URL — Mac sync the initramfs");
    return false;
  }
  CacheInitramfsReport();
  if (!m_InitramfsReport.ok) {
    EndLaunchBlockUiFailed(m_InitramfsReport.reason.empty() ? "Initramfs still does not match"
                                                            : m_InitramfsReport.reason.c_str());
    return false;
  }
  return true;
}

void LinuxLoaderView::RefreshInitramfsOptions() {
  const BootStackStatus stack = InspectBootStack();
  m_InitramfsOptions = InitramfsSelect::ListOptions(m_Platform.southbridge, stack.kernelId.c_str());
  APP_LOG_INFO("Initramfs options: %d (kernel=%s)", static_cast<int>(m_InitramfsOptions.size()),
               stack.kernelId.empty() ? "?" : stack.kernelId.c_str());
}

void LinuxLoaderView::PersistConfigChoice(const char *what) {
  m_Config.Normalize();
  if (!m_Config.Save()) {
    APP_LOG_WARN("PersistConfigChoice: Save failed (%s)", what);
  }
  if (!m_Config.WriteBootFiles()) {
    APP_LOG_WARN("PersistConfigChoice: WriteBootFiles failed (%s)", what);
  }
  // Arm grow immediately on size pick (do not wait for Boot) so Orbis /data stamps
  // match the menu before LaunchLinux — initramfs reads those stamps on next Boot.
  if (m_Install.IsReady()) {
    const int curGb = ActiveSlotCurrentGb();
    if (curGb > 0) {
      (void)m_Config.WriteGrowPartitionFlag(curGb, m_Config.archGb);
    }
  }
  RefreshPaths();
  notifi(NULL, "%s", what);
}

void LinuxLoaderView::OpenInstallGbPicker() {
  APP_LOG_INFO("UI: install GB picker opened");
  ResetSelectionHighlight();
  m_SubScreen = SubScreen::PickInstallGb;
  m_PickerSelected = kArchPickerCustomIndex;
  for (int i = 0; i < kArchPresetCount; i++) {
    if (kArchPresets[i] == m_Config.archGb) {
      m_PickerSelected = i;
      break;
    }
  }
}

int LinuxLoaderView::MainMenuCount() const {
  // Ready: Boot, Install/replace, Distro, [Boot slot], Grow/Size, Linux RAM, Advanced
  // Fresh: Install, Distro, Mode, Size, Linux RAM, Advanced
  if (m_Install.IsReady()) {
    return m_Install.HasBothSlots() ? 7 : 6;
  }
  return 6;
}

LinuxLoaderView::MainMenuAction LinuxLoaderView::ActionForMenuIndex(int index) const {
  if (m_Install.IsReady()) {
    int i = 0;
    if (index == i++)
      return MainMenuAction::PrimaryLaunch;
    if (index == i++)
      return MainMenuAction::NewInstallWipe;
    if (index == i++)
      return MainMenuAction::Distro;
    if (m_Install.HasBothSlots() && index == i++)
      return MainMenuAction::BootSlot;
    if (index == i++)
      return MainMenuAction::InstallGb;
    if (index == i++)
      return MainMenuAction::Vram;
    return MainMenuAction::Advanced;
  }
  switch (index) {
  case 0:
    return MainMenuAction::PrimaryLaunch;
  case 1:
    return MainMenuAction::Distro;
  case 2:
    return MainMenuAction::InstallMode;
  case 3:
    return MainMenuAction::InstallGb;
  case 4:
    return MainMenuAction::Vram;
  default:
    return MainMenuAction::Advanced;
  }
}

int LinuxLoaderView::AdvancedMenuCount() const {
  // Boot display, Kernel, Initramfs, Refresh; Install mode when already installed.
  return m_Install.IsReady() ? 5 : 4;
}

LinuxLoaderView::MainMenuAction LinuxLoaderView::ActionForAdvancedIndex(int index) const {
  if (index == 0)
    return MainMenuAction::BootDisplay;
  if (index == 1)
    return MainMenuAction::Kernel;
  if (index == 2)
    return MainMenuAction::Initramfs;
  if (m_Install.IsReady()) {
    if (index == 3)
      return MainMenuAction::InstallMode;
    return MainMenuAction::Refresh;
  }
  return MainMenuAction::Refresh;
}

void LinuxLoaderView::BuildAdvancedLine(int index, std::string &outLine) const {
  switch (ActionForAdvancedIndex(index)) {
  case MainMenuAction::BootDisplay:
    outLine = BootDisplay::MenuLabel(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot));
    return;
  case MainMenuAction::Kernel: {
    if (m_KernelLabel == "missing") {
      outLine = "Kernel (bzImage) — missing (download)";
    } else if (!m_KernelLabel.empty()) {
      char line[128];
      std::snprintf(line, sizeof(line), "Kernel (bzImage) — %s", m_KernelLabel.c_str());
      outLine = line;
    } else {
      outLine = "Kernel (bzImage) — download / pick";
    }
    return;
  }
  case MainMenuAction::Initramfs: {
    if (!m_InitramfsLabel.empty()) {
      char line[160];
      std::snprintf(line, sizeof(line), "Initramfs — %s", m_InitramfsLabel.c_str());
      outLine = line;
    } else {
      outLine = "Initramfs — pick / download";
    }
    return;
  }
  case MainMenuAction::InstallMode:
    outLine = std::string("Install mode — ") + m_Config.InstallModeLabel();
    return;
  case MainMenuAction::Refresh:
    outLine = "Refresh disk & status";
    return;
  default:
    outLine = "Advanced";
    return;
  }
}

void LinuxLoaderView::OpenAdvancedMenu() {
  ResetSelectionHighlight();
  m_SubScreen = SubScreen::AdvancedMenu;
  m_PickerSelected = 0;
}

void LinuxLoaderView::ApplyAdvancedAction(MainMenuAction action) {
  switch (action) {
  case MainMenuAction::BootDisplay:
    m_Config.verboseBoot = !m_Config.verboseBoot;
    PersistConfigChoice(BootDisplay::MenuLabel(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot)));
    return;
  case MainMenuAction::Kernel:
    OpenKernelPicker();
    return;
  case MainMenuAction::Initramfs:
    OpenInitramfsPicker();
    return;
  case MainMenuAction::InstallMode:
    ResetSelectionHighlight();
    m_SubScreen = SubScreen::PickInstallMode;
    m_PickerSelected = (m_Config.installMode == InstallModeKind::NewSlot) ? 1 : 0;
    return;
  case MainMenuAction::Refresh:
    RefreshPaths(true);
    notifi(NULL, "%s", m_Install.diskLine.empty() ? "Disk & status refreshed" : m_Install.diskLine.c_str());
    return;
  default:
    return;
  }
}

const char *LinuxLoaderView::SectionAboveMenuIndex(int index) const {
  const MainMenuAction a = ActionForMenuIndex(index);
  if (index == 0)
    return "PRIMARY";
  if (a == MainMenuAction::Distro)
    return "DISTRO & STORAGE";
  if (a == MainMenuAction::Advanced)
    return "MORE";
  return nullptr;
}

void LinuxLoaderView::BuildMenuParts(int index, std::string &outLabel, std::string &outValue) const {
  outValue.clear();
  char detail[64];
  const char *imgName = (m_Config.distro == DistroKind::Ubuntu) ? "Ubuntu.img" : "Arch.img";
  switch (ActionForMenuIndex(index)) {
  case MainMenuAction::PrimaryLaunch:
    if (m_Install.IsReady()) {
      char runTitle[96];
      std::snprintf(runTitle, sizeof(runTitle), "Boot Linux — %s", m_Config.DistroLabel().c_str());
      outLabel = runTitle;
      // ASCII play affordance — Orbis fonts often lack U+25B6 ▶.
      outValue = ">";
      return;
    } else if (m_Install.IsPartial()) {
      outLabel = "Setup new install (fix partial)";
    } else {
      outLabel = "Install Linux on HDD";
    }
    return;
  case MainMenuAction::NewInstallWipe:
    outLabel = "Install or replace…";
    outValue = "Arch.img · Ubuntu.img";
    return;
  case MainMenuAction::Distro: {
    const char *name =
        (m_Config.distro == DistroKind::Ubuntu) ? "Ubuntu 24.04 XFCE" : "Arch (psxitarch)";
    outLabel = "Distro";
    outValue = name;
    return;
  }
  case MainMenuAction::InstallMode:
    outLabel = "Install mode";
    outValue = m_Config.InstallModeLabel();
    return;
  case MainMenuAction::BootSlot: {
    const char *slot = m_Install.activeSlot.empty() ? "psxitarch" : m_Install.activeSlot.c_str();
    outLabel = "Boot slot";
    outValue = slot;
    return;
  }
  case MainMenuAction::InstallGb: {
    const int curGb = ActiveSlotCurrentGb();
    if (m_Install.IsReady() && curGb > 0) {
      if (m_Config.archGb > curGb) {
        outLabel = std::string("Grow ") + imgName;
        // ASCII arrow — U+2192 → often missing in Orbis typefaces (showed as blank).
        std::snprintf(detail, sizeof(detail), "%d -> %d GB", curGb, m_Config.archGb);
      } else {
        // Already at size — show as fact, not a grow/change affordance.
        outLabel = std::string(imgName) + " size";
        std::snprintf(detail, sizeof(detail), "%d GB", curGb);
      }
      outValue = detail;
    } else {
      outLabel = "Install size";
      std::snprintf(detail, sizeof(detail), "%d GB", m_Config.archGb);
      outValue = detail;
    }
    return;
  }
  case MainMenuAction::Vram:
    outLabel = "Linux RAM";
    std::snprintf(detail, sizeof(detail), "%d MB%s", m_Config.vramMb,
                  m_Config.vramMb >= 4096 ? " (max)" : "");
    outValue = detail;
    return;
  case MainMenuAction::Advanced:
    outLabel = "Advanced…";
    outValue = "Logs · Kernel · Refresh";
    return;
  case MainMenuAction::Refresh:
    outLabel = "Refresh disk & status";
    return;
  case MainMenuAction::BootDisplay:
    outLabel = BootDisplay::MenuLabel(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot));
    return;
  case MainMenuAction::Kernel:
    outLabel = "Kernel (bzImage)";
    return;
  case MainMenuAction::Initramfs:
    outLabel = "Initramfs";
    return;
  }
  outLabel = "Menu";
}

void LinuxLoaderView::BuildMenuLine(int index, bool selected, std::string &outLine) const {
  (void)selected;
  std::string label;
  std::string value;
  BuildMenuParts(index, label, value);
  if (value.empty()) {
    outLine = label;
  } else {
    outLine = label + " — " + value;
  }
}

void LinuxLoaderView::OpenKernelPicker() {
  RefreshKernelOptions();
  APP_LOG_INFO("UI: kernel picker opened southbridge=%s count=%d", m_Platform.southbridgeName.c_str(),
               static_cast<int>(m_KernelOptions.size()));
  ResetSelectionHighlight();
  m_SubScreen = SubScreen::PickKernel;
  m_PickerSelected = 0;
  // Prefer currently active; else newest/recommended (ListOptions already sorts newest-first).
  int activeIdx = -1;
  int newestIdx = -1;
  for (size_t i = 0; i < m_KernelOptions.size(); i++) {
    if (m_KernelOptions[i].isActive && activeIdx < 0) {
      activeIdx = static_cast<int>(i);
    }
    if ((m_KernelOptions[i].recommended || m_KernelOptions[i].releasedYmd > 0) && newestIdx < 0) {
      newestIdx = static_cast<int>(i);
    }
  }
  if (activeIdx >= 0) {
    m_PickerSelected = activeIdx;
  } else if (newestIdx >= 0) {
    m_PickerSelected = newestIdx;
  }
}

void LinuxLoaderView::RunKernelPick(int optionIndex) {
  if (optionIndex < 0 || optionIndex >= static_cast<int>(m_KernelOptions.size())) {
    return;
  }
  const KernelOption opt = m_KernelOptions[static_cast<size_t>(optionIndex)];

  if (opt.onDisk) {
    BeginLaunchBlockUi("Activating bzImage…");
    m_Launching = true;
    const bool ok = KernelDownload::Activate(opt.path.c_str(), opt.id.c_str());
    m_Launching = false;
    m_LaunchBlockUi = false;
    if (ok) {
      char msg[128];
      std::snprintf(msg, sizeof(msg), "Kernel active: %s", opt.id.c_str());
      RefreshPaths(true);
      notifi(NULL, "%s", msg);
      OpenInitramfsPicker();
      notifi(NULL, "Pick initramfs for this kernel");
    } else {
      EndLaunchBlockUiFailed("Could not activate bzImage");
    }
    return;
  }

  if (opt.canDownload) {
    BeginLaunchBlockUi("Downloading bzImage via HTTPS…");
    m_Launching = true;
    APP_LOG_INFO("Kernel download start: %s (sb=%s)", opt.title.c_str(), m_Platform.southbridgeName.c_str());
    const KernelDownloadResult r = KernelDownload::DownloadAndActivate(opt);
    m_Launching = false;
    if (r.ok) {
      m_LaunchBlockUi = false;
      char msg[128];
      std::snprintf(msg, sizeof(msg), "bzImage installed (%lld B)", static_cast<long long>(r.bytesWritten));
      PersistConfigChoice(msg);
      RefreshPaths(true);
      notifi(NULL, "%s", msg);
      OpenInitramfsPicker();
      notifi(NULL, "Pick initramfs for this kernel");
      return;
    }
    EndLaunchBlockUiFailed(r.error.empty() ? "bzImage download failed" : r.error.c_str());
    return;
  }

  notifi(NULL, "Not on disk — need HTTPS URL or Mac sync");
}

void LinuxLoaderView::OpenInitramfsPicker() {
  APP_LOG_INFO("UI: initramfs picker opened");
  ResetSelectionHighlight();
  RefreshInitramfsOptions();
  m_SubScreen = SubScreen::PickInitramfs;
  m_PickerSelected = 0;
  for (size_t i = 0; i < m_InitramfsOptions.size(); i++) {
    if (m_InitramfsOptions[i].isActive || m_InitramfsOptions[i].recommended) {
      m_PickerSelected = static_cast<int>(i);
      break;
    }
  }
}

void LinuxLoaderView::RunInitramfsPick(int optionIndex) {
  if (optionIndex < 0 || optionIndex >= static_cast<int>(m_InitramfsOptions.size())) {
    return;
  }
  const InitramfsOption opt = m_InitramfsOptions[static_cast<size_t>(optionIndex)];
  const BootStackStatus stack = InspectBootStack();
  const char *kern = stack.kernelId.empty() ? nullptr : stack.kernelId.c_str();

  if (opt.onDisk) {
    BeginLaunchBlockUi("Activating initramfs…");
    m_Launching = true;
    const bool ok = InitramfsSelect::Activate(opt.path.c_str(), opt.id.c_str(), kern);
    m_Launching = false;
    m_LaunchBlockUi = false;
    if (ok) {
      char msg[128];
      std::snprintf(msg, sizeof(msg), "Initramfs active: %s", opt.id.c_str());
      RefreshPaths(true);
      notifi(NULL, "%s", msg);
      m_SubScreen = SubScreen::None;
    } else {
      EndLaunchBlockUiFailed("Could not activate initramfs");
    }
    return;
  }

  if (opt.canDownload) {
    BeginLaunchBlockUi("Downloading initramfs via HTTPS…");
    m_Launching = true;
    const InitramfsSelect::DownloadResult r = InitramfsSelect::DownloadAndActivate(opt, kern);
    m_Launching = false;
    if (r.ok) {
      m_LaunchBlockUi = false;
      char msg[128];
      std::snprintf(msg, sizeof(msg), "Initramfs installed (%lld B)", static_cast<long long>(r.bytesWritten));
      RefreshPaths(true);
      notifi(NULL, "%s", msg);
      m_SubScreen = SubScreen::None;
      return;
    }
    EndLaunchBlockUiFailed(r.error.empty() ? "Initramfs download failed" : r.error.c_str());
    return;
  }

  notifi(NULL, "Not on disk — Mac sync or add download URL in catalog");
}

void LinuxLoaderView::OpenVramPicker() {
  APP_LOG_INFO("UI: VRAM picker opened");
  ResetSelectionHighlight();
  m_SubScreen = SubScreen::PickVram;
  m_PickerSelected = 1;
  for (int i = 0; i < kVramOptionCount; i++) {
    if (kVramOptions[i] == m_Config.vramMb) {
      m_PickerSelected = i;
      break;
    }
  }
}

int LinuxLoaderView::UpdateSubScreen() {
  const int pickerRowY0 = 170;
  const int rowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
  if (m_SubScreen == SubScreen::PickInstallGb || m_SubScreen == SubScreen::PickVram ||
      m_SubScreen == SubScreen::PickKernel || m_SubScreen == SubScreen::PickInitramfs ||
      m_SubScreen == SubScreen::PickDistro || m_SubScreen == SubScreen::PickInstallMode ||
      m_SubScreen == SubScreen::PickBootSlot || m_SubScreen == SubScreen::AdvancedMenu) {
    TickSelectionHighlight(static_cast<float>(pickerRowY0 + m_PickerSelected * rowStep));
  }

  if (m_SubScreen == SubScreen::AdvancedMenu) {
    if (m_App->Ctrl->GetMenuBackPressed()) {
      LeaveSubScreen();
      return 0;
    }
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_UP) && m_PickerSelected > 0) {
      m_PickerSelected--;
    }
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_DOWN) &&
        m_PickerSelected + 1 < AdvancedMenuCount()) {
      m_PickerSelected++;
    }
    if (m_App->Ctrl->GetMenuConfirmPressed()) {
      m_App->Ctrl->ConsumeMenuConfirm();
      ApplyAdvancedAction(ActionForAdvancedIndex(m_PickerSelected));
    }
    return 0;
  }

  if (m_SubScreen == SubScreen::ConfirmReinstall) {
    if (m_App->Ctrl->GetMenuBackPressed()) {
      LeaveSubScreen();
      return 0;
    }
    if (m_App->Ctrl->GetMenuConfirmPressed()) {
      LeaveSubScreen();
      m_App->Ctrl->ConsumeMenuConfirm();
      BeginLaunchBlockUi("Preparing internal HDD install…");
      m_Launching = true;
      const LaunchIntent intent =
          (m_Config.installMode == InstallModeKind::NewSlot) ? LaunchIntent::Install : LaunchIntent::Reinstall;
      LaunchLinuxPayload(intent);
      m_Launching = false;
    }
    return 0;
  }

  if (m_App->Ctrl->GetMenuBackPressed()) {
    LeaveSubScreen();
    return 0;
  }

  if (m_SubScreen == SubScreen::AdjustInstallGb) {
    // USB keyboard / numpad: type GB directly (Backspace deletes).
    for (;;) {
      const char ch = m_App->Ctrl->TakeTextChar();
      if (ch == 0) {
        break;
      }
      if (ch == '\b') {
        if (!m_ManualArchGbText.empty()) {
          m_ManualArchGbText.pop_back();
        }
        m_ManualArchGbFresh = false;
        SyncManualArchGbFromText();
        continue;
      }
      if (ch >= '0' && ch <= '9') {
        if (m_ManualArchGbFresh) {
          m_ManualArchGbText.clear();
          m_ManualArchGbFresh = false;
        }
        if (m_ManualArchGbText.size() < 3) {
          m_ManualArchGbText.push_back(ch);
          SyncManualArchGbFromText();
        }
      }
    }
    // DualShock: Left/Right. TV remote: Up/Down (Left/Right are OK/Back on Bravia).
    const int minGb = MinAllowedArchGb();
    const int maxGb = MaxAllowedArchGb();
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_LEFT) ||
        m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_DOWN)) {
      int nextGb = m_ManualArchGb - 10;
      if (nextGb < minGb) {
        nextGb = minGb;
      }
      m_ManualArchGb = LinuxBootConfig::ClampArchGb(nextGb);
      SeedManualArchGbText(m_ManualArchGb);
      m_ManualArchGbFresh = true;
    }
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_RIGHT) ||
        m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_UP)) {
      int nextGb = m_ManualArchGb + 10;
      if (nextGb > maxGb) {
        nextGb = maxGb;
      }
      m_ManualArchGb = LinuxBootConfig::ClampArchGb(nextGb);
      SeedManualArchGbText(m_ManualArchGb);
      m_ManualArchGbFresh = true;
    }
    if (m_App->Ctrl->GetMenuConfirmPressed()) {
      SyncManualArchGbFromText();
      int chosen = LinuxBootConfig::ClampArchGb(m_ManualArchGb);
      if (chosen < minGb) {
        chosen = minGb;
      }
      if (chosen > maxGb) {
        chosen = maxGb;
      }
      m_Config.archGb = chosen;
      PersistConfigChoice(m_Install.IsReady() && chosen > ActiveSlotCurrentGb()
                              ? "Partition grow armed for next boot"
                              : "Install size saved");
      LeaveSubScreen();
      m_App->Ctrl->ConsumeMenuConfirm();
    }
    return 0;
  }

  int pickerCount = kVramOptionCount;
  if (m_SubScreen == SubScreen::PickInstallGb) {
    pickerCount = kArchPickerCount;
  } else if (m_SubScreen == SubScreen::PickKernel) {
    pickerCount = static_cast<int>(m_KernelOptions.size());
    if (pickerCount < 1) {
      pickerCount = 1;
    }
  } else if (m_SubScreen == SubScreen::PickInitramfs) {
    pickerCount = static_cast<int>(m_InitramfsOptions.size());
    if (pickerCount < 1) {
      pickerCount = 1;
    }
  } else if (m_SubScreen == SubScreen::PickDistro || m_SubScreen == SubScreen::PickInstallMode ||
             m_SubScreen == SubScreen::PickBootSlot) {
    pickerCount = 2;
  }

  if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_UP) && m_PickerSelected > 0) {
    m_PickerSelected--;
  }
  if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_DOWN) && m_PickerSelected + 1 < pickerCount) {
    m_PickerSelected++;
  }

  const bool subConfirm = m_App->Ctrl->GetMenuConfirmPressed();
  if (!subConfirm) {
    return 0;
  }
  APP_LOG_INFO("Submenu confirm sub=%d picker=%d", static_cast<int>(m_SubScreen), m_PickerSelected);
  m_App->Ctrl->ConsumeMenuConfirm();

  if (m_SubScreen == SubScreen::PickDistro) {
    m_Config.distro = (m_PickerSelected == 1) ? DistroKind::Ubuntu : DistroKind::Psxitarch;
    // Default: installing Ubuntu beside existing Arch → new_slot.
    if (m_Config.distro == DistroKind::Ubuntu && m_Install.archSlotReady) {
      m_Config.installMode = InstallModeKind::NewSlot;
    }
    PersistConfigChoice(m_Config.DistroLabel().c_str());
    m_SubScreen = SubScreen::None;
    ResetSelectionHighlight();
    return 0;
  }
  if (m_SubScreen == SubScreen::PickInstallMode) {
    m_Config.installMode = (m_PickerSelected == 1) ? InstallModeKind::NewSlot : InstallModeKind::Replace;
    PersistConfigChoice(m_Config.InstallModeLabel().c_str());
    m_SubScreen = SubScreen::None;
    ResetSelectionHighlight();
    return 0;
  }
  if (m_SubScreen == SubScreen::PickBootSlot) {
    m_Config.activeSlot = (m_PickerSelected == 1) ? DistroKind::Ubuntu : DistroKind::Psxitarch;
    (void)m_Config.WriteDistroMarkers();
    PersistConfigChoice(LinuxBootConfig::DistroId(m_Config.activeSlot));
    RefreshPaths();
    m_SubScreen = SubScreen::None;
    ResetSelectionHighlight();
    return 0;
  }

  if (m_SubScreen == SubScreen::PickInstallGb) {
    const int curGb = ActiveSlotCurrentGb();
    const int minGb = MinAllowedArchGb();
    const int maxGb = MaxAllowedArchGb();
    if (m_PickerSelected == kArchPickerCustomIndex) {
      int seedGb = m_Config.archGb;
      if (seedGb < minGb) {
        seedGb = minGb;
      }
      if (seedGb > maxGb) {
        seedGb = maxGb;
      }
      SeedManualArchGbText(seedGb);
      m_SubScreen = SubScreen::AdjustInstallGb;
      m_App->Ctrl->SetTextEntryMode(true);
      ResetSelectionHighlight();
      return 0;
    }
    const int preset = kArchPresets[m_PickerSelected];
    if (preset < minGb) {
      m_StatusLine = "Cannot shrink existing partition — choose a larger size";
      return 0;
    }
    if (preset > maxGb) {
      m_StatusLine = "Not enough free HDD space for that size (10 GB headroom kept)";
      return 0;
    }
    m_Config.archGb = preset;
    PersistConfigChoice(m_Install.IsReady() && curGb > 0 && preset > curGb
                            ? "Partition grow armed for next boot"
                            : "Install size saved");
    LeaveSubScreen();
    return 0;
  }

  if (m_SubScreen == SubScreen::PickVram) {
    m_Config.vramMb = kVramOptions[m_PickerSelected];
    PersistConfigChoice("Linux RAM saved");
    m_SubScreen = SubScreen::None;
    ResetSelectionHighlight();
    return 0;
  }

  if (m_SubScreen == SubScreen::PickKernel) {
    ResetSelectionHighlight();
    RunKernelPick(m_PickerSelected);
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  }
  if (m_SubScreen == SubScreen::PickInitramfs) {
    ResetSelectionHighlight();
    RunInitramfsPick(m_PickerSelected);
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  }
  return 0;
}

int LinuxLoaderView::RenderSubScreen() {
  Color hi = PS4LINUX_FOCUS;
  Color dim = PS4LINUX_DIM;
  Color sub = PS4LINUX_SUB;
  const int screenH = m_App->Graph->GetScreenHeight();
  const MenuGeom geo = menuGeom(m_App->Graph->GetScreenWidth());
  const int menuX = geo.menuX;
  const int menuW = geo.menuW;

  m_App->Graph->FrameBufferFill(PS4LINUX_UI_BG);
  char brandSub[128];
  std::snprintf(brandSub, sizeof(brandSub), "Linux on PS4 Pro (%s) · internal HDD · no USB during boot",
                m_Platform.southbridgeName.empty() ? "Baikal" : m_Platform.southbridgeName.c_str());
  drawBrand(m_App->Graph, m_App->Res, geo, brandSub);

  if (m_SubScreen == SubScreen::ConfirmReinstall) {
    const bool newSlot = m_Config.installMode == InstallModeKind::NewSlot;
    drawSectionLabel(m_App->Graph, m_App->Res, menuX, 128, menuW, newSlot ? "NEW SLOT" : "REINSTALL");
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, 168, menuW,
                       newSlot ? "Allocate image" : "Replace slot",
                       newSlot ? "sibling kept" : "sibling kept", false, hi, dim, sub);
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, 168 + PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP, menuW,
                       "Next boot", "full install", false, hi, dim, sub);
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, 168 + 2 * (PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP), menuW,
                       "Continue", "Cross", true, hi, dim, sub);
    drawNavFooter(m_App->Graph, m_App->Res, m_App->Ctrl, geo, screenH);
    return 0;
  }

  if (m_SubScreen == SubScreen::AdvancedMenu) {
    drawSectionLabel(m_App->Graph, m_App->Res, menuX, 128, menuW, "ADVANCED");
    const int rowY0 = 160;
    const int rowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
    for (int i = 0; i < AdvancedMenuCount(); i++) {
      std::string line;
      std::string label;
      std::string value;
      BuildAdvancedLine(i, line);
      splitMenuLine(line, label, value);
      drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, rowY0 + i * rowStep, menuW, label, value,
                         i == m_PickerSelected, hi, dim, sub);
    }
    drawNavFooter(m_App->Graph, m_App->Res, m_App->Ctrl, geo, screenH);
    return 0;
  }

  if (m_SubScreen == SubScreen::AdjustInstallGb) {
    drawSectionLabel(m_App->Graph, m_App->Res, menuX, 128, menuW, "CUSTOM SIZE");
    char line[32];
    const char *shown = m_ManualArchGbText.empty() ? "_" : m_ManualArchGbText.c_str();
    std::snprintf(line, sizeof(line), "%s GB", shown);
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, 168, menuW, "Partition", line, true, hi, dim, sub);
    drawNavFooter(m_App->Graph, m_App->Res, m_App->Ctrl, geo, screenH);
    return 0;
  }

  const char *title = "Linux RAM (loader VRAM)";
  if (m_SubScreen == SubScreen::PickInstallGb) {
    title = "Install partition size";
  } else if (m_SubScreen == SubScreen::PickKernel) {
    title = "Download / pick bzImage";
  } else if (m_SubScreen == SubScreen::PickInitramfs) {
    title = "Initramfs for kernel";
  } else if (m_SubScreen == SubScreen::PickDistro) {
    title = "Distro";
  } else if (m_SubScreen == SubScreen::PickInstallMode) {
    title = "Install mode";
  } else if (m_SubScreen == SubScreen::PickBootSlot) {
    title = "Boot slot";
  }
  drawSectionLabel(m_App->Graph, m_App->Res, menuX, 128, menuW, title);
  m_App->Graph->SetFontSize(m_App->Res->m_Typefaces, DEFAULT_FONT_SIZE - 2);
  char kernelSubtitle[128];
  const char *subtitle = "Used before Start Linux — saved to ps4-install-gb.txt / vram.txt";
  if (m_SubScreen == SubScreen::PickKernel) {
    if (m_Platform.southbridge == SouthbridgeKind::Unknown) {
      std::snprintf(kernelSubtitle, sizeof(kernelSubtitle),
                    "All boards — activate local bzImage* or HTTPS download (GitHub feeRnt).");
    } else {
      std::snprintf(kernelSubtitle, sizeof(kernelSubtitle),
                    "For %s — activate local or Download: feeRnt bzImage via HTTPS.",
                    m_Platform.southbridgeName.c_str());
    }
    subtitle = kernelSubtitle;
  } else if (m_SubScreen == SubScreen::PickDistro) {
    subtitle = "Ubuntu installs to Ubuntu.img; psxitarch uses Arch.img.";
  } else if (m_SubScreen == SubScreen::PickInstallMode) {
    subtitle = "Replace = wipe target slot. New slot = allocate second image.";
  } else if (m_SubScreen == SubScreen::PickBootSlot) {
    subtitle = "Which installed image to mount next boot.";
  } else if (m_SubScreen == SubScreen::PickInitramfs) {
    static char initSub[192];
    std::snprintf(initSub, sizeof(initSub), "%s",
                  m_InitramfsLabel.empty() ? "Detecting initramfs" : m_InitramfsLabel.c_str());
    subtitle = initSub;
  } else if (m_SubScreen == SubScreen::PickInstallGb) {
    subtitle = m_Install.diskLine.empty() ? "Used before Start Linux — saved to ps4-install-gb.txt"
                                          : m_Install.diskLine.c_str();
  }
  drawTextCenteredInWidth(m_App->Graph, m_App->Res, menuX, menuW, 154, DEFAULT_FONT_SIZE - 2, subtitle, dim);

  const int rowY0 = 184;
  const int rowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
  int pickerCount = kVramOptionCount;
  if (m_SubScreen == SubScreen::PickInstallGb) {
    pickerCount = kArchPickerCount;
  } else if (m_SubScreen == SubScreen::PickKernel) {
    pickerCount = static_cast<int>(m_KernelOptions.size());
    if (pickerCount < 1) {
      pickerCount = 1;
    }
  } else if (m_SubScreen == SubScreen::PickInitramfs) {
    pickerCount = static_cast<int>(m_InitramfsOptions.size());
    if (pickerCount < 1) {
      pickerCount = 1;
    }
  } else if (m_SubScreen == SubScreen::PickDistro || m_SubScreen == SubScreen::PickInstallMode ||
             m_SubScreen == SubScreen::PickBootSlot) {
    pickerCount = 2;
  }

  std::vector<std::string> pickerLines;
  pickerLines.reserve(static_cast<size_t>(pickerCount));
  for (int i = 0; i < pickerCount; i++) {
    char label[128];
    if (m_SubScreen == SubScreen::PickKernel) {
      if (m_KernelOptions.empty()) {
        std::snprintf(label, sizeof(label), "(none — check catalog / network)");
      } else {
        const KernelOption &o = m_KernelOptions[static_cast<size_t>(i)];
        const char *mark = o.isActive ? "* " : (o.recommended ? "→ " : "");
        if (o.onDisk) {
          std::snprintf(label, sizeof(label), "%s%s", mark, o.title.c_str());
        } else if (o.canDownload) {
          std::snprintf(label, sizeof(label), "%sDownload: %s", mark, o.title.c_str());
        } else {
          std::snprintf(label, sizeof(label), "%s%s (need sync)", mark, o.title.c_str());
        }
      }
    } else if (m_SubScreen == SubScreen::PickInitramfs) {
      if (m_InitramfsOptions.empty()) {
        std::snprintf(label, sizeof(label), "(none found — Mac sync or catalog URL)");
      } else {
        const InitramfsOption &o = m_InitramfsOptions[static_cast<size_t>(i)];
        const char *mark = o.isActive ? "* " : (o.recommended ? "→ " : "");
        if (o.onDisk) {
          std::snprintf(label, sizeof(label), "%s%s — %s", mark, o.title.c_str(), o.isActive ? "active" : "on disk");
        } else if (o.canDownload) {
          std::snprintf(label, sizeof(label), "%s%s — download", mark, o.title.c_str());
        } else {
          std::snprintf(label, sizeof(label), "%s%s — need sync", mark, o.title.c_str());
        }
      }
    } else if (m_SubScreen == SubScreen::PickDistro) {
      std::snprintf(label, sizeof(label), "%s", i == 0 ? "psxitarch (Arch)" : "Ubuntu 24.04 XFCE");
    } else if (m_SubScreen == SubScreen::PickInstallMode) {
      std::snprintf(label, sizeof(label), "%s", i == 0 ? "Replace existing slot" : "Allocate new slot (keep other)");
    } else if (m_SubScreen == SubScreen::PickBootSlot) {
      std::snprintf(label, sizeof(label), "%s", i == 0 ? "psxitarch (Arch.img)" : "ubuntu (Ubuntu.img)");
    } else if (m_SubScreen == SubScreen::PickInstallGb) {
      const int freeGb = m_Install.disk.FreeGbFloor();
      const int curGb = ActiveSlotCurrentGb();
      const int minGb = MinAllowedArchGb();
      const int maxGb = MaxAllowedArchGb();
      if (i == kArchPickerCustomIndex) {
        if (m_Install.IsReady() && curGb > 0) {
          std::snprintf(label, sizeof(label), "Custom — type GB or ±10 (grow only: %d–%d GB)", minGb, maxGb);
        } else {
          std::snprintf(label, sizeof(label), "Custom — type GB or ±10 (min %d)", LinuxBootConfig::kArchGbMin);
        }
      } else if (m_Install.IsReady() && curGb > 0 && kArchPresets[i] < curGb) {
        std::snprintf(label, sizeof(label), "%d GB — cannot shrink (current %d GB)", kArchPresets[i], curGb);
      } else if (m_Install.IsReady() && curGb > 0 && kArchPresets[i] == curGb) {
        std::snprintf(label, sizeof(label), "%d GB (current — no change)", kArchPresets[i]);
      } else if (kArchPresets[i] > maxGb) {
        const int needAdd = (m_Install.IsReady() && curGb > 0) ? (kArchPresets[i] - curGb) : kArchPresets[i];
        std::snprintf(label, sizeof(label), "%d GB — needs +%d GB free (have %d)", kArchPresets[i], needAdd,
                      freeGb >= 0 ? freeGb : 0);
      } else if (m_Install.IsReady() && curGb > 0 && kArchPresets[i] > curGb) {
        std::snprintf(label, sizeof(label), "%d GB (+%d GB grow on next boot)", kArchPresets[i],
                      kArchPresets[i] - curGb);
      } else {
        std::snprintf(label, sizeof(label), "%d GB%s", kArchPresets[i],
                      kArchPresets[i] == LinuxBootConfig::kArchGbDefault ? " (default)" : "");
      }
    } else {
      // 4096 is the highest allowedVramMb and ~Pro GPU VRAM ceiling — label as max.
      const char *vramNote = "";
      if (kVramOptions[i] == 1024) {
        vramNote = " (Baikal Pro)";
      } else if (kVramOptions[i] == 4096) {
        vramNote = " (max)";
      }
      std::snprintf(label, sizeof(label), "%d MB%s", kVramOptions[i], vramNote);
    }
    pickerLines.emplace_back(label);
  }
  for (int i = 0; i < pickerCount; i++) {
    std::string label;
    std::string value;
    splitMenuLine(pickerLines[static_cast<size_t>(i)], label, value);
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, rowY0 + i * rowStep, menuW, label, value,
                       i == m_PickerSelected, hi, dim, sub);
  }
  drawNavFooter(m_App->Graph, m_App->Res, m_App->Ctrl, geo, screenH);
  return 0;
}

void LinuxLoaderView::BeginLaunchBlockUi(const char *phaseLine) {
  m_LaunchBlockUi = true;
  m_LaunchFailed = false;
  m_BootInProgress = false;
  m_LaunchBlockStart = sceKernelGetProcessTime();
  m_LaunchPhaseLine = phaseLine;
}

void LinuxLoaderView::EndLaunchBlockUiFailed(const char *detail) {
  m_LaunchFailed = true;
  m_BootInProgress = false;
  m_LaunchBlockUi = true;
  m_FailChoice = 0;
  m_LaunchPhaseLine = detail;
  APP_LOG_WARN("Launch blocked UI failure: %s", detail);
}

float LinuxLoaderView::LaunchProgress01() const {
  if (m_LaunchFailed) {
    return 0.0f;
  }
  const uint64_t now = sceKernelGetProcessTime();
  const float elapsedSec =
      m_LaunchBlockStart > 0 ? static_cast<float>(now - m_LaunchBlockStart) / 1000000.0f : 0.0f;
  if (m_Launching) {
    const float pulse = 0.12f + 0.08f * (static_cast<int>(elapsedSec) % 2);
    return pulse;
  }
  if (m_BootInProgress) {
    // Indeterminate through ~5 min, then hold near full while HDMI install continues off-console.
    return elapsedSec < 300.0f ? 0.18f + (elapsedSec / 300.0f) * 0.77f : 0.95f;
  }
  return 0.05f;
}

int LinuxLoaderView::RenderLaunchBlockUi() {
  const int h = m_App->Graph->GetScreenHeight();
  const int w = m_App->Graph->GetScreenWidth();
  const MenuGeom geo = menuGeom(w);
  Color sub = PS4LINUX_SUB;
  Color warn = {0xFF, 0xAA, 0x44, 0xFF};
  Color barBg = {0x10, 0x32, 0x72, 0xFF};
  Color hi = PS4LINUX_FOCUS;
  Color dim = PS4LINUX_DIM;

  m_App->Graph->FrameBufferFill(PS4LINUX_UI_BG);
  char brandSub[128];
  std::snprintf(brandSub, sizeof(brandSub), "Linux on PS4 Pro (%s) · internal HDD · no USB during boot",
                m_Platform.southbridgeName.empty() ? "Baikal" : m_Platform.southbridgeName.c_str());
  drawBrand(m_App->Graph, m_App->Res, geo, brandSub);

  char chipA[96];
  char chipB[96];
  std::snprintf(chipA, sizeof(chipA), "Initramfs %s",
                m_InitramfsReport.activeId.empty() ? "unknown" : m_InitramfsReport.activeId.c_str());
  std::snprintf(chipB, sizeof(chipB), "Need %s",
                m_InitramfsReport.requiredId.empty() ? "?" : m_InitramfsReport.requiredId.c_str());
  const bool initOk = m_InitramfsReport.ok;
  int chipTotal = chipWidth(m_App->Graph, m_App->Res, chipA) + PS4LINUX_CHIP_GAP +
                  chipWidth(m_App->Graph, m_App->Res, chipB);
  int cx = geo.menuX + (geo.menuW - chipTotal) / 2;
  if (cx < geo.menuX) {
    cx = geo.menuX;
  }
  drawChip(m_App->Graph, m_App->Res, cx, 122, chipA, initOk ? hi : warn, initOk);
  cx += chipWidth(m_App->Graph, m_App->Res, chipA) + PS4LINUX_CHIP_GAP;
  drawChip(m_App->Graph, m_App->Res, cx, 122, chipB, initOk ? hi : warn, initOk);

  drawSectionLabel(m_App->Graph, m_App->Res, geo.menuX, 164, geo.menuW,
                   m_LaunchFailed ? "LAUNCH FAILED" : "BOOT");
  drawTextCenteredInWidth(m_App->Graph, m_App->Res, geo.menuX, geo.menuW, 196, DEFAULT_FONT_SIZE - 2,
                          m_LaunchPhaseLine, m_LaunchFailed ? warn : sub);

  int y = 220;
  if (!m_LaunchFailed) {
    const int barH = PS4LINUX_HINT_ROW_H;
    const float progress = LaunchProgress01();
    m_App->Graph->DrawRectangle(geo.menuX, y, geo.menuW, barH, barBg);
    const int fillW = static_cast<int>((geo.menuW - 8) * progress);
    if (fillW > 0) {
      m_App->Graph->DrawRectangle(geo.menuX + 4, y + 4, fillW, barH - 8, PS4LINUX_FOCUS);
    }
    char pct[32];
    std::snprintf(pct, sizeof(pct), "%d%%", static_cast<int>(progress * 100.0f + 0.5f));
    drawTextCenteredInBox(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, barH, DEFAULT_FONT_SIZE - 2, pct, sub,
                          barBg);
    y += barH + PS4LINUX_MENU_ROW_GAP;
  }

  const int rowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
  if (m_LaunchFailed) {
    char detected[96];
    std::snprintf(detected, sizeof(detected), "%lld B", static_cast<long long>(m_InitramfsReport.bytes));
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "Detected initramfs", detected, false, hi,
                       dim, sub);
    y += rowStep;
    drawSectionLabel(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "RECOVERY");
    y += PS4LINUX_SECTION_H;
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "Boot anyway", "use detected image",
                       m_FailChoice == 0, hi, dim, sub);
    y += rowStep;
    const char *freshVal = "correct image";
    for (const auto &o : m_InitramfsOptions) {
      if (o.id == m_InitramfsReport.requiredId) {
        freshVal = o.canDownload ? "HTTPS download" : (o.onDisk ? "disk copy" : "Mac sync");
        break;
      }
    }
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "Download fresh correct one", freshVal,
                       m_FailChoice == 1, hi, dim, sub);
  } else if (m_BootInProgress) {
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW,
                       m_LastLaunchIntent == LaunchIntent::Boot ? "Booting installed Linux" : "Installing on HDD",
                       "HDMI may blank", false, hi, dim, sub);
    y += rowStep;
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "Do not power off",
                       m_LastLaunchIntent == LaunchIntent::Boot ? "desktop in 1–3 min" : "install 30–90 min", false,
                       hi, dim, warn);
  } else if (m_Launching) {
    drawMenuRowLabeled(m_App->Graph, m_App->Res, geo.menuX, y, geo.menuW, "Preparing boot files", "menu locked", false,
                       hi, dim, sub);
  }

  drawNavFooter(m_App->Graph, m_App->Res, m_App->Ctrl, geo, h);
  return 0;
}

bool LinuxLoaderView::LaunchLinuxPayload(LaunchIntent intent) {
  const bool bootAnyway = m_BootAnyway;
  m_BootAnyway = false;
  m_LastLaunchIntent = intent;
  const char *intentTok = "install";
  switch (intent) {
  case LaunchIntent::Boot:
    intentTok = "boot";
    break;
  case LaunchIntent::Reinstall:
    intentTok = "reinstall";
    break;
  case LaunchIntent::Install:
  default:
    intentTok = "install";
    break;
  }

  // EVERY boot-sequence operation requires FULL jailbreak FS permissions (0777/0666).
  m_LaunchPhaseLine = "Ensuring FULL filesystem permissions…";
  if (!Utility::EnsureBootSequenceFullPermissions()) {
    APP_LOG_ERROR("LaunchLinux: FULL permissions unavailable (not jailbroken or boot dirs locked)");
    EndLaunchBlockUiFailed("FULL permissions required — enable GoldHEN / jailbreak, then retry");
    return false;
  }

  if (intent == LaunchIntent::Reinstall) {
    m_LaunchPhaseLine = "Removing target slot image for replace…";
    if (m_Config.installMode == InstallModeKind::Replace) {
      if (!WipeLinuxSlotForReinstall(LinuxBootConfig::DistroId(m_Config.distro))) {
        APP_LOG_ERROR("LaunchLinux: wipe for reinstall failed");
        EndLaunchBlockUiFailed("Could not delete target image — check GoldHEN FTP paths");
        return false;
      }
    } else {
      APP_LOG_INFO("LaunchLinux: new_slot — skipping wipe of sibling image");
    }
    // Boot the distro we are installing.
    m_Config.activeSlot = m_Config.distro;
    RefreshPaths();
  }

  m_LaunchPhaseLine = "Writing launch intent and boot files…";
  if (intent == LaunchIntent::Boot && m_Install.IsReady()) {
    const int curGb = ActiveSlotCurrentGb();
    if (curGb > 0 && m_Config.archGb > curGb) {
      char growLine[128];
      std::snprintf(growLine, sizeof(growLine), "Arming offline partition grow (%d -> %d GB) + boot files…", curGb,
                    m_Config.archGb);
      m_LaunchPhaseLine = growLine;
    }
    (void)m_Config.WriteGrowPartitionFlag(curGb, m_Config.archGb);
  } else {
    (void)m_Config.WriteGrowPartitionFlag(0, 0);
  }
  if (!m_Config.WriteLaunchIntent(intentTok)) {
    APP_LOG_ERROR("LaunchLinux: launch intent write failed — refusing kexec (stale install stamp can wipe Arch.img)");
    EndLaunchBlockUiFailed("Could not write boot intent — retry Boot, do not continue");
    return false;
  }

  if (m_PayloadPath.empty()) {
    APP_LOG_ERROR("LaunchLinux: no payload path");
    EndLaunchBlockUiFailed("No linux loader in /data/payloads/ — run Mac sync");
    return false;
  }

  m_LaunchPhaseLine = "Writing selection stamps for this boot…";
  if (!m_Config.WriteBootFiles()) {
    APP_LOG_ERROR("LaunchLinux: WriteBootFiles failed before initramfs build");
    EndLaunchBlockUiFailed("Could not write /data/linux/boot/ — run Mac sync");
    return false;
  }

  m_LaunchPhaseLine = "Building initramfs for selection…";
  {
    const BootStackStatus pre = InspectBootStack();
    const char *kern = pre.kernelId.empty() ? nullptr : pre.kernelId.c_str();
    const char *disp = BootDisplay::FileToken(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot));
    const char *distro = LinuxBootConfig::DistroId(m_Config.distro);
    InitramfsSelect::SovereigntyReport sov;
    if (!InitramfsSelect::EnsureForSelection(m_Platform.southbridge, kern, disp, distro, &sov)) {
      const int64_t liveBytes = Utility::FileSizeBytes(InitramfsSelect::kActivePath);
      unsigned char mag[2] = {0, 0};
      FILE *gf = std::fopen(InitramfsSelect::kActivePath, "rb");
      if (gf) {
        (void)std::fread(mag, 1, 2, gf);
        std::fclose(gf);
      }
      const bool liveGzip = liveBytes >= 3000000 && mag[0] == 0x1f && mag[1] == 0x8b;
      if (bootAnyway && liveGzip) {
        APP_LOG_WARN("LaunchLinux: boot anyway — initramfs %s (%lld B)", sov.reason.c_str(),
                     static_cast<long long>(liveBytes));
      } else {
        APP_LOG_ERROR("LaunchLinux: initramfs sovereignty failed: %s", sov.reason.c_str());
        m_InitramfsReport = sov;
        EndLaunchBlockUiFailed(sov.reason.empty() ? "Initramfs does not match selection" : sov.reason.c_str());
        return false;
      }
    } else {
      m_InitramfsReport = sov;
    }
  }
  m_BootAnyway = false;

  const BootStackStatus stack = InspectBootStack();
  if (!stack.ReadyForLaunch()) {
    const std::string reason = stack.LaunchBlockReason();
    APP_LOG_WARN("LaunchLinux: boot stack not ready: %s", reason.c_str());
    EndLaunchBlockUiFailed(reason.c_str());
    return false;
  }

  m_LaunchPhaseLine = "Sending kexec loader to GoldHEN (127.0.0.1:9090 / :9021)…";

  std::string socketPath = pickGoldHenSocketBin();
  if (socketPath.empty()) {
    socketPath = binPathForGoldHen(m_PayloadPath);
  }
  const std::string shellcodePath = elfPathForShellcode(m_PayloadPath);
  const bool socketOk = failSafeIsKexecBinPayload(socketPath.c_str());
  const bool shellcodeOk = pathReadable(shellcodePath.c_str());

  if (!socketOk && !shellcodeOk) {
    APP_LOG_ERROR("LaunchLinux: no valid loader (.bin or .elf) under /data/payloads/");
    EndLaunchBlockUiFailed("Missing valid kexec .bin — run Mac sync to /data/payloads/");
    return false;
  }

  logKernel(LL_Info, "PS4 Linux payload socket=%s shellcode=%s", socketPath.c_str(), shellcodePath.c_str());
  APP_LOG_INFO("LaunchLinux socket=%s (ok=%d) shellcode=%s (ok=%d) profile=%s vram=%d", socketPath.c_str(),
               socketOk ? 1 : 0, shellcodePath.c_str(), shellcodeOk ? 1 : 0, m_Config.PayloadProfileLabel().c_str(),
               m_Config.vramMb);

  if (!Utility::IsPS5()) {
    bool sent = false;
    bool viaSocket = false;
    if (socketOk) {
      const bool hen = Utility::SendPayloadSocket(m_App, "127.0.0.1", 9090, socketPath);
      viaSocket = hen || Utility::SendPayloadSocket(m_App, "127.0.0.1", 9021, socketPath);
      sent = viaSocket;
    }
    if (!sent) {
      APP_LOG_ERROR("LaunchLinux: GoldHEN/Mira payload socket refused (errno 61)");
      EndLaunchBlockUiFailed(
          "Connection refused on 127.0.0.1:9090 — enable GoldHEN BinLoader, then retry.");
      return false;
    }
    APP_LOG_INFO("LaunchLinux: sent via %s", viaSocket ? "socket" : "shellcode");
    m_BootInProgress = true;
    if (intent == LaunchIntent::Boot) {
      m_LaunchPhaseLine = "Kexec sent — booting installed Linux on internal HDD…";
    } else {
      m_LaunchPhaseLine = "Kexec sent — waiting for Linux on HDMI (internal HDD install next)…";
    }
  } else {
    APP_LOG_ERROR("LaunchLinux: PS5 not supported");
    EndLaunchBlockUiFailed("PS5 is not supported");
    return false;
  }

  m_LastLaunchTime = sceKernelGetProcessTime();
  return true;
}

int LinuxLoaderView::Update() {
  TickUiIntro();
  if (m_SubScreen != SubScreen::None) {
    return UpdateSubScreen();
  }

  if (m_LaunchBlockUi) {
    if (m_LaunchFailed) {
      if (m_App->Ctrl->GetMenuBackPressed()) {
        m_LaunchBlockUi = false;
        m_LaunchFailed = false;
        m_BootInProgress = false;
        APP_LOG_INFO("User dismissed launch failure screen");
        return 0;
      }
      if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_UP) && m_FailChoice > 0) {
        m_FailChoice--;
      }
      if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_DOWN) && m_FailChoice < 1) {
        m_FailChoice++;
      }
      if (m_App->Ctrl->GetMenuConfirmPressed()) {
        m_App->Ctrl->ConsumeMenuConfirm();
        if (m_FailChoice == 0) {
          APP_LOG_INFO("User chose boot anyway");
          m_BootAnyway = true;
          m_LaunchFailed = false;
          BeginLaunchBlockUi("Booting anyway with detected initramfs…");
          m_Launching = true;
          LaunchLinuxPayload(m_LastLaunchIntent);
          m_Launching = false;
        } else {
          APP_LOG_INFO("User chose download fresh initramfs");
          m_LaunchFailed = false;
          BeginLaunchBlockUi("Getting the correct initramfs…");
          m_Launching = true;
          if (DownloadFreshInitramfs()) {
            LaunchLinuxPayload(m_LastLaunchIntent);
          }
          m_Launching = false;
        }
      }
      return 0;
    }
    if (m_BootInProgress && m_App->Ctrl->GetMenuBackPressed()) {
      m_LaunchBlockUi = false;
      m_BootInProgress = false;
      APP_LOG_INFO("User cancelled boot-wait screen");
      return 0;
    }
    return 0;
  }

  if (m_Launching) {
    return 0;
  }

  const bool confirm = m_App->Ctrl->GetMenuConfirmPressed();

  if (!confirm) {
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_UP) && m_MenuIndex > 0) {
      m_MenuIndex--;
    }
    if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_DOWN) && m_MenuIndex + 1 < MainMenuCount()) {
      m_MenuIndex++;
    }
  }

  if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_SQUARE)) {
    RefreshPaths(true);
    notifi(NULL, "%s", m_Install.diskLine.empty() ? "Disk & status refreshed" : m_Install.diskLine.c_str());
    return 0;
  }

  {
    const int mainRowY0 = 210;
    const int mainRowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
    TickSelectionHighlight(static_cast<float>(mainRowY0 + m_MenuIndex * mainRowStep));
  }

#if !defined(PS4LINUX_NO_SETTINGS)
  if (m_App->Ctrl->GetButtonPressed(ORBIS_PAD_BUTTON_TRIANGLE)) {
    SettingsView *settings = new SettingsView(m_App, this);
    m_App->ChangeView(settings);
    return 0;
  }
#endif

  if (!confirm) {
    return 0;
  }

  const MainMenuAction action = ActionForMenuIndex(m_MenuIndex);
  switch (action) {
  case MainMenuAction::InstallGb:
    OpenInstallGbPicker();
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Vram:
    OpenVramPicker();
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::BootDisplay:
    m_Config.verboseBoot = !m_Config.verboseBoot;
    PersistConfigChoice(BootDisplay::MenuLabel(BootDisplay::FromVerboseBootFlag(m_Config.verboseBoot)));
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Kernel:
    OpenKernelPicker();
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Initramfs:
    OpenInitramfsPicker();
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Distro:
    ResetSelectionHighlight();
    m_SubScreen = SubScreen::PickDistro;
    m_PickerSelected = (m_Config.distro == DistroKind::Ubuntu) ? 1 : 0;
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::InstallMode:
    ResetSelectionHighlight();
    m_SubScreen = SubScreen::PickInstallMode;
    m_PickerSelected = (m_Config.installMode == InstallModeKind::NewSlot) ? 1 : 0;
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::BootSlot:
    ResetSelectionHighlight();
    m_SubScreen = SubScreen::PickBootSlot;
    m_PickerSelected = (m_Install.activeSlot == "ubuntu") ? 1 : 0;
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Refresh:
    RefreshPaths(true);
    notifi(NULL, "%s", m_Install.diskLine.empty() ? "Disk & status refreshed" : m_Install.diskLine.c_str());
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::Advanced:
    OpenAdvancedMenu();
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::NewInstallWipe:
    ResetSelectionHighlight();
    m_SubScreen = SubScreen::ConfirmReinstall;
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  case MainMenuAction::PrimaryLaunch:
    break;
  }

  APP_LOG_INFO("Menu confirm primary launch index=%d (installed=%d partial=%d)", m_MenuIndex,
               m_Install.IsReady() ? 1 : 0, m_Install.IsPartial() ? 1 : 0);

  const uint64_t now = sceKernelGetProcessTime();
  if (m_LastLaunchTime != 0 && now < m_LastLaunchTime + (5 * 1000000ULL)) {
    m_App->Ctrl->ConsumeMenuConfirm();
    return 0;
  }
  LaunchIntent intent = LaunchIntent::Install;
  if (m_Install.IsReady()) {
    intent = LaunchIntent::Boot;
  } else if (m_Install.IsPartial()) {
    intent = LaunchIntent::Reinstall;
  }
  BeginLaunchBlockUi(intent == LaunchIntent::Boot ? "Booting installed Linux on internal HDD…"
                                                  : "Starting internal HDD Linux install…");
  m_Launching = true;
  LaunchLinuxPayload(intent);
  m_Launching = false;
  m_App->Ctrl->ConsumeMenuConfirm();

  return 0;
}

int LinuxLoaderView::Render() {
  if (m_SubScreen != SubScreen::None) {
    return RenderSubScreen();
  }

  if (m_LaunchBlockUi) {
    return RenderLaunchBlockUi();
  }

  const int h = m_App->Graph->GetScreenHeight();
  const int w = m_App->Graph->GetScreenWidth();

  Color bg = PS4LINUX_UI_BG;
  Color titleC = {0xFF, 0xFF, 0xFF, 0xFF};
  Color sub = PS4LINUX_SUB;
  Color warn = {0xFF, 0xAA, 0x44, 0xFF};
  Color hi = PS4LINUX_FOCUS;
  Color dim = PS4LINUX_DIM;

  m_App->Graph->FrameBufferFill(bg);

  // Brand spans full safe width; chips + menu are mockup-narrow (~720) and centered.
  const int brandX = PS4LINUX_SAFE_X;
  const int brandW = (w - brandX * 2 > PS4LINUX_CONTENT_MAX_W) ? PS4LINUX_CONTENT_MAX_W : (w - brandX * 2);
  const int menuW = (brandW > PS4LINUX_HOME_MENU_MAX_W) ? PS4LINUX_HOME_MENU_MAX_W : brandW;
  const int menuX = brandX + (brandW - menuW) / 2;

  drawTextCenteredInWidth(m_App->Graph, m_App->Res, brandX, brandW, 56, HEADER_FONT_SIZE, "PS4 Linux", titleC);
  {
    char subBrand[128];
    std::snprintf(subBrand, sizeof(subBrand),
                  "Linux on PS4 Pro (%s) · internal HDD · no USB during boot",
                  m_Platform.southbridgeName.empty() ? "Baikal" : m_Platform.southbridgeName.c_str());
    drawTextCenteredInWidth(m_App->Graph, m_App->Res, brandX, brandW, 92, DEFAULT_FONT_SIZE - 2, subBrand, sub);
  }

  const bool stackOk = InspectBootStack().ReadyForLaunch();
  // Real pill chips (mockup), not plain status text.
  {
    std::vector<std::string> chips;
    std::vector<bool> chipOk;
    chips.reserve(4);
    chipOk.reserve(4);
    const int curGb = ActiveSlotCurrentGb();
    const int freeGb = m_Install.disk.FreeGbFloor();
    const char *imgName = (m_Config.distro == DistroKind::Ubuntu) ? "Ubuntu.img" : "Arch.img";
    char buf[96];
    if (m_Install.IsReady()) {
      std::snprintf(buf, sizeof(buf), "Ready · %s", m_Config.DistroLabel().c_str());
      chips.emplace_back(buf);
      chipOk.push_back(true);
      if (curGb > 0) {
        std::snprintf(buf, sizeof(buf), "%s %d GB", imgName, curGb);
        chips.emplace_back(buf);
        chipOk.push_back(false);
      }
      if (freeGb >= 0) {
        std::snprintf(buf, sizeof(buf), "HDD free %d GB", freeGb);
        chips.emplace_back(buf);
        chipOk.push_back(false);
      }
      if (!stackOk) {
        chips.emplace_back("Boot stack check");
        chipOk.push_back(false);
      } else if (m_InitramfsReport.ok) {
        std::snprintf(buf, sizeof(buf), "Initramfs %s", m_InitramfsReport.activeId.c_str());
        chips.emplace_back(buf);
        chipOk.push_back(true);
      } else {
        chips.emplace_back("Initramfs check");
        chipOk.push_back(false);
      }
    } else if (m_Install.IsPartial()) {
      chips.emplace_back("Partial install — fix required");
      chipOk.push_back(false);
      if (freeGb >= 0) {
        std::snprintf(buf, sizeof(buf), "HDD free %d GB", freeGb);
        chips.emplace_back(buf);
        chipOk.push_back(false);
      }
      std::snprintf(buf, sizeof(buf), "Size %d GB", m_Config.archGb);
      chips.emplace_back(buf);
      chipOk.push_back(false);
    } else {
      chips.emplace_back("Not installed");
      chipOk.push_back(false);
      if (freeGb >= 0) {
        std::snprintf(buf, sizeof(buf), "HDD free %d GB", freeGb);
        chips.emplace_back(buf);
        chipOk.push_back(false);
      }
      std::snprintf(buf, sizeof(buf), "Size %d GB · RAM %d MB%s", m_Config.archGb, m_Config.vramMb,
                    m_Config.vramMb >= 4096 ? " (max)" : "");
      chips.emplace_back(buf);
      chipOk.push_back(false);
    }

    const int chipGap = PS4LINUX_CHIP_GAP;
    const int chipY = 122;
    int totalW = 0;
    for (size_t i = 0; i < chips.size(); i++) {
      if (i)
        totalW += chipGap;
      totalW += chipWidth(m_App->Graph, m_App->Res, chips[i]);
    }
    int cx = menuX + (menuW - totalW) / 2;
    if (cx < menuX)
      cx = menuX;
    for (size_t i = 0; i < chips.size(); i++) {
      const Color fg = chipOk[i] ? hi : (m_Install.IsReady() ? sub : warn);
      drawChip(m_App->Graph, m_App->Res, cx, chipY, chips[i], fg, chipOk[i]);
      cx += chipWidth(m_App->Graph, m_App->Res, chips[i]) + chipGap;
    }
  }

  const int rowStep = PS4LINUX_MENU_ROW_H + PS4LINUX_MENU_ROW_GAP;
  int y = 168;
  const int menuCount = MainMenuCount();
  for (int i = 0; i < menuCount; i++) {
    if (const char *sec = SectionAboveMenuIndex(i)) {
      if (i > 0)
        y += 4;
      drawSectionLabel(m_App->Graph, m_App->Res, menuX, y, menuW, sec);
      y += PS4LINUX_SECTION_H;
    }
    std::string label;
    std::string value;
    BuildMenuParts(i, label, value);
    drawMenuRowLabeled(m_App->Graph, m_App->Res, menuX, y, menuW, label, value, i == m_MenuIndex, hi, dim, sub);
    y += rowStep;
  }

  // Single compact footer (mockup pad legend). DualShock wins over USB KB when both present.
  {
    const char *nav = PS4LINUX_PAD_LEGEND;
    if (m_App->Ctrl->HasDualShockPad()) {
      nav = PS4LINUX_PAD_LEGEND;
    } else if (m_App->Ctrl->HasTvRemotePad()) {
      nav = PS4LINUX_TV_LEGEND;
    } else if (m_App->Ctrl->HasUsbKeyboard()) {
      nav = PS4LINUX_KB_LEGEND;
    }
    char footer[192];
    std::snprintf(footer, sizeof(footer), "%s  ·  v%s APP %s", nav, PS4_LINUX_PKG_VERSION, PS4_LINUX_PKG_APP_VER);
    drawTextCenteredInWidth(m_App->Graph, m_App->Res, brandX, brandW, h - 40, DEFAULT_FONT_SIZE - 4, footer, dim);
  }
  return 0;
}
