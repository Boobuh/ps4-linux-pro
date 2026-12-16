#ifndef LINUX_INSTALL_DETECT_H
#define LINUX_INSTALL_DETECT_H

#include <cstdint>
#include <string>

enum class LinuxInstallLevel { None, Partial, Ready };

struct LinuxInstallState {
  LinuxInstallLevel level = LinuxInstallLevel::None;
  int archImgSizeGb = 0;
  int metaArchGb = 0;
  std::string distro;
  std::string summaryLine;
  /// Orbis path used for Arch.img (e.g. `/user/home/Arch.img`).
  std::string archImgPath;
  /// True when the image has a Linux ext2 superblock (not native PS4 UFS).
  bool hasLinuxExt2Partition = false;
  bool archSlotReady = false;
  bool ubuntuSlotReady = false;
  std::string activeSlot; // psxitarch | ubuntu

  bool IsReady() const { return level == LinuxInstallLevel::Ready; }
  bool IsPartial() const { return level == LinuxInstallLevel::Partial; }
  bool HasBothSlots() const { return archSlotReady && ubuntuSlotReady; }
};

LinuxInstallState DetectLinuxInstallOnHdd();
/// Wipe only the target slot image + its meta (sibling slot preserved).
bool WipeLinuxInstallForReinstall();
bool WipeLinuxSlotForReinstall(const char *distroId);

#endif