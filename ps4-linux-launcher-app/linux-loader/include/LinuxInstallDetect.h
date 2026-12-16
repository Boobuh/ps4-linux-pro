#ifndef LINUX_INSTALL_DETECT_H
#define LINUX_INSTALL_DETECT_H

#include <cstdint>
#include <string>

enum class LinuxInstallLevel { None, Partial, Ready };

/// Single SoT cache on Orbis: `/data/linux/boot/ps4-linux-disk-cache.txt`
struct LinuxDiskCache {
  static constexpr const char *kPath = "/data/linux/boot/ps4-linux-disk-cache.txt";

  int64_t probedAtUnix = 0;
  int64_t userTotalBytes = -1;
  int64_t userFreeBytes = -1; // f_bavail (usable)
  int64_t archLogicalBytes = -1;
  int64_t archOnDiskBytes = -1;
  int64_t ubuntuLogicalBytes = -1;
  int64_t ubuntuOnDiskBytes = -1;
  bool archSlotReady = false;
  bool ubuntuSlotReady = false;
  std::string activeSlot; // psxitarch | ubuntu
  bool fsProbeOk = false;
  bool slotsProbeOk = false;
  bool loadedFromCache = false;

  int FreeGbFloor() const;
  int ArchLogicalGbCeil() const;
  int UbuntuLogicalGbCeil() const;
  /// One-line UI summary: free + per-slot logical (and on-disk when known).
  std::string FormatDiskLine() const;
};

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

  /// Precise HDD / slot allocation (from live probe or disk cache file).
  LinuxDiskCache disk;
  std::string diskLine;

  bool IsReady() const { return level == LinuxInstallLevel::Ready; }
  bool IsPartial() const { return level == LinuxInstallLevel::Partial; }
  bool HasBothSlots() const { return archSlotReady && ubuntuSlotReady; }
};

/// Probe `/user` free space + Arch.img / Ubuntu.img sizes; write one cache file.
/// `forceRefresh=true` always re-stats and rewrites the cache (Refresh / Square).
LinuxDiskCache ProbeLinuxDiskCache(bool forceRefresh);

/// Detect install readiness; always attaches disk cache (probes if missing/forced).
LinuxInstallState DetectLinuxInstallOnHdd(bool forceDiskRefresh = false);
/// Wipe only the target slot image + its meta (sibling slot preserved).
bool WipeLinuxInstallForReinstall();
bool WipeLinuxSlotForReinstall(const char *distroId);

#endif
