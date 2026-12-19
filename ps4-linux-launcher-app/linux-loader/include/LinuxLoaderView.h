#ifndef LINUX_LOADER_VIEW_H
#define LINUX_LOADER_VIEW_H

#include <cstdint>
#include <string>
#include <vector>

#include "Graphics.h"
#include "InitramfsSelect.h"
#include "KernelDownload.h"
#include "LinuxBootConfig.h"
#include "LinuxInstallDetect.h"
#include "PlatformDetect.h"
#include "View.h"

class Application;

class LinuxLoaderView : public View {
public:
  explicit LinuxLoaderView(Application *p_App);
  ~LinuxLoaderView() = default;

  int Update(void) override;
  int Render(void) override;

private:
  Application *m_App;
  LinuxBootConfig m_Config;
  LinuxInstallState m_Install;
  PlatformInfo m_Platform;
  std::string m_PayloadPath;
  std::string m_StatusLine;
  std::string m_BootCheckLine;
  std::string m_HardwareLine;
  std::string m_KernelLabel; // autodetected name + version for Kernel menu
  std::vector<KernelOption> m_KernelOptions;
  std::string m_InitramfsLabel;
  std::vector<InitramfsOption> m_InitramfsOptions;
  InitramfsSelect::SovereigntyReport m_InitramfsReport;
  int m_FailChoice;
  bool m_BootAnyway;
  enum class LaunchIntent { Boot, Install, Reinstall };
  LaunchIntent m_LastLaunchIntent = LaunchIntent::Install;
  bool m_Launching;
  bool m_BootInProgress;
  bool m_LaunchBlockUi;
  bool m_LaunchFailed;
  std::string m_LaunchPhaseLine;
  uint64_t m_LastLaunchTime;
  uint64_t m_LaunchBlockStart;
  int m_MenuIndex;

  enum class SubScreen {
    None,
    PickInstallGb,
    PickVram,
    PickKernel,
    PickInitramfs,
    PickDistro,
    PickInstallMode,
    PickBootSlot,
    AdjustInstallGb,
    ConfirmReinstall,
    AdvancedMenu
  };
  enum class MainMenuAction {
    PrimaryLaunch,
    NewInstallWipe,
    Distro,
    InstallMode,
    BootSlot,
    InstallGb,
    Vram,
    Advanced,
    BootDisplay,
    Kernel,
    Initramfs,
    Refresh
  };
  SubScreen m_SubScreen;
  int m_PickerSelected;
  int m_ManualArchGb;
  /// Digits typed on Custom GB screen (USB keyboard / numpad).
  std::string m_ManualArchGbText;
  /// First digit replaces the seeded value (calculator-style).
  bool m_ManualArchGbFresh;
  /// `forceDiskRefresh` re-probes HDD free space + slot sizes and rewrites
  /// `/data/linux/boot/ps4-linux-disk-cache.txt`.
  void RefreshPaths(bool forceDiskRefresh = false);
  void PersistConfigChoice(const char *what);
  void LeaveSubScreen();
  void SyncManualArchGbFromText();
  void SeedManualArchGbText(int gb);
  int ActiveSlotCurrentGb() const;
  int MinAllowedArchGb() const;
  int MaxAllowedArchGb() const;
  int UpdateSubScreen();
  int RenderSubScreen();
  void OpenInstallGbPicker();
  void OpenVramPicker();
  void OpenKernelPicker();
  void OpenInitramfsPicker();
  void RunKernelPick(int optionIndex);
  void RunInitramfsPick(int optionIndex);
  void RefreshKernelOptions();
  void RefreshInitramfsOptions();
  int MainMenuCount() const;
  MainMenuAction ActionForMenuIndex(int index) const;
  void BuildMenuLine(int index, bool selected, std::string &outLine) const;
  /// Mockup: left label + right value (value may be empty).
  void BuildMenuParts(int index, std::string &outLabel, std::string &outValue) const;
  /// Section title drawn above this menu index, or nullptr.
  const char *SectionAboveMenuIndex(int index) const;
  int AdvancedMenuCount() const;
  MainMenuAction ActionForAdvancedIndex(int index) const;
  void BuildAdvancedLine(int index, std::string &outLine) const;
  void OpenAdvancedMenu();
  void ApplyAdvancedAction(MainMenuAction action);
  void BeginLaunchBlockUi(const char *phaseLine);
  void EndLaunchBlockUiFailed(const char *detail);
  void CacheInitramfsReport();
  bool DownloadFreshInitramfs();
  float LaunchProgress01() const;
  int RenderLaunchBlockUi();
  bool LaunchLinuxPayload(LaunchIntent intent);
  /// Kept at 1.f — intro slide disabled (static menu).
  float m_UiIntroT;
  void TickUiIntro();
  static float EaseOutCubic(float t);
  /// Selection Y (snap only — no slide animation).
  float m_SelectionHighlightY;
  void TickSelectionHighlight(float targetY);
  void ResetSelectionHighlight();
  void DrawMenuRowsWithSlidingSelect(int menuX, int menuW, int rowY0, int rowStep,
                                     const std::vector<std::string> &labels, int selectedIndex, Color fgHi,
                                     Color fgDim);
};

#endif
