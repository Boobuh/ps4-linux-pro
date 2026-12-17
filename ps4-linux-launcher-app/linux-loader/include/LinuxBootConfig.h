#ifndef LINUX_BOOT_CONFIG_H
#define LINUX_BOOT_CONFIG_H

#include <string>

#include "PlatformDetect.h"

enum class PayloadProfile { Auto, ProBaikal1Gb, Generic1024Mb };
enum class InstallTarget { InternalHdd, UsbStick };
/// Rootfs to install / prefer.
enum class DistroKind { Psxitarch, Ubuntu };
/// How to place the next install relative to an existing image.
enum class InstallModeKind { Replace, NewSlot };

struct LinuxBootConfig {
  static constexpr int kArchGbMin = 50;
  static constexpr int kArchGbDefault = 100;
  static constexpr int kArchGbMax = 512;

  int vramMb = 1024;
  PayloadProfile payload = PayloadProfile::Auto;
  InstallTarget installTarget = InstallTarget::InternalHdd;
  int archGb = kArchGbDefault;
  /// JSON `verbose_boot`: false = BootDisplay::Animation, true = BootDisplay::HdmiLogs.
  /// Prefer BootDisplay helpers for cmdline/labels — do not mix policies in callers.
  bool verboseBoot = false;
  SouthbridgeKind southbridgeOverride = SouthbridgeKind::Unknown;
  DistroKind distro = DistroKind::Psxitarch;
  InstallModeKind installMode = InstallModeKind::Replace;
  /// Which slot mounts on next boot (`psxitarch` / `ubuntu`).
  DistroKind activeSlot = DistroKind::Psxitarch;

  static constexpr const char *kConfigPath = "/data/linux/boot/ps4-linux-config.json";

  static int ClampArchGb(int gb);
  static const char *DistroId(DistroKind d);
  static DistroKind DistroFromId(const char *id);
  void Normalize();
  void Load();
  bool Save() const;
  /// `boot` | `install` | `reinstall` — read by initramfs / install-HDD.
  bool WriteLaunchIntent(const char *intent) const;
  /// Arm one-shot offline expand before mount (increase only — never shrink).
  bool WriteGrowPartitionFlag(int currentGb, int targetGb) const;
  bool WriteDistroMarkers() const;
  bool WriteBootFiles() const;
  std::string ResolvePayloadPath() const;
  std::string BuildBootargs() const;
  std::string PayloadProfileLabel() const;
  std::string InstallTargetLabel() const;
  std::string DistroLabel() const;
  std::string InstallModeLabel() const;
};

#endif
