#if defined(PS4LINUX_BOOT_CONFIG_LITE)
// Built from LinuxBootConfigLite.cpp when PS4LINUX_BOOT_CONFIG_LITE is set.
#else

// P0 SoT: downloads/ps4-linux-baikal/overlays/PS4-BOOT-ORDER — WriteBootFiles
// bootargs via BootDisplayMode (MUST acpi=noirq; NEVER acpi=off / pci=noacpi).
#include "LinuxBootConfig.h"

#include <unistd.h>

#include <ctime>

#include <cerrno>
#include <cstdio>
#include <string>

#include "ArchGrowLogic.h"
#include "BootDisplayMode.h"
#include "Utility.h"
#include "nlohmann_json.hpp"

#include "AppFileLog.h"
#include "Ps4NetworkInherit.h"

static bool pathReadable(const char *p) { return p != nullptr && access(p, R_OK) == 0; }

static bool writeOrbisUtcStamp() {
  const std::time_t now = std::time(nullptr);
  if (now <= 0) {
    return false;
  }
  std::string line;
  Utility::StrSprintf(line, "%lld\n", static_cast<long long>(now));
  bool ok = Utility::WriteTextFile("/data/linux/boot/ps4-linux-orbis-utc.txt", line);
  if (!Utility::WriteTextFile("/user/system/boot/ps4-linux-orbis-utc.txt", line)) {
    APP_LOG_WARN("WriteBootFiles: ps4-linux-orbis-utc not on /user/system/boot");
  } else {
    ok = true;
  }
  return ok;
}

int LinuxBootConfig::ClampArchGb(int gb) { return ArchGrow::ClampArchGb(gb); }

const char *LinuxBootConfig::DistroId(DistroKind d) {
  return d == DistroKind::Ubuntu ? "ubuntu" : "psxitarch";
}

DistroKind LinuxBootConfig::DistroFromId(const char *id) {
  if (id != nullptr && (id[0] == 'u' || id[0] == 'U')) {
    return DistroKind::Ubuntu;
  }
  return DistroKind::Psxitarch;
}

void LinuxBootConfig::Normalize() {
  archGb = ClampArchGb(archGb);
  if (vramMb != 512 && vramMb != 1024 && vramMb != 2048 && vramMb != 4096) {
    vramMb = (vramMb < 768) ? 512 : 1024;
  }
}

void LinuxBootConfig::Load() {
  std::string raw;
  if (!Utility::ReadTextFile(kConfigPath, raw)) {
    return;
  }
  nlohmann::json j = nlohmann::json::parse(raw, nullptr, false, true);
  if (j.is_discarded() || !j.is_object()) {
    APP_LOG_ERROR("LinuxBootConfig::Load malformed JSON at %s", kConfigPath);
    return;
  }
  if (j.contains("vram_mb")) {
    vramMb = j["vram_mb"].get<int>();
  }
  if (j.contains("arch_gb")) {
    archGb = j["arch_gb"].get<int>();
  }
  if (j.contains("verbose_boot")) {
    verboseBoot = j["verbose_boot"].get<bool>();
  }
  if (j.contains("payload")) {
    const std::string p = j["payload"].get<std::string>();
    if (p == "pro_baikal_1gb") {
      payload = PayloadProfile::ProBaikal1Gb;
    } else if (p == "generic_1024") {
      payload = PayloadProfile::Generic1024Mb;
    } else {
      payload = PayloadProfile::Auto;
    }
  }
  if (j.contains("install_target")) {
    const std::string t = j["install_target"].get<std::string>();
    installTarget = (t == "usb") ? InstallTarget::UsbStick : InstallTarget::InternalHdd;
  }
  if (j.contains("distro")) {
    distro = DistroFromId(j["distro"].get<std::string>().c_str());
  }
  if (j.contains("install_mode")) {
    installMode = (j["install_mode"].get<std::string>() == "new_slot") ? InstallModeKind::NewSlot
                                                                        : InstallModeKind::Replace;
  }
  if (j.contains("active_slot")) {
    activeSlot = DistroFromId(j["active_slot"].get<std::string>().c_str());
  }
  Normalize();
}

bool LinuxBootConfig::Save() const {
  nlohmann::json j;
  j["vram_mb"] = vramMb;
  j["arch_gb"] = archGb;
  j["verbose_boot"] = verboseBoot;
  j["distro"] = DistroId(distro);
  j["install_mode"] = (installMode == InstallModeKind::NewSlot) ? "new_slot" : "replace";
  j["active_slot"] = DistroId(activeSlot);
  switch (payload) {
  case PayloadProfile::ProBaikal1Gb:
    j["payload"] = "pro_baikal_1gb";
    break;
  case PayloadProfile::Generic1024Mb:
    j["payload"] = "generic_1024";
    break;
  default:
    j["payload"] = "auto";
    break;
  }
  j["install_target"] = (installTarget == InstallTarget::UsbStick) ? "usb" : "internal_hdd";
  if (!Utility::WriteTextFile(kConfigPath, j.dump(2))) {
    APP_LOG_ERRNO("LinuxBootConfig::Save", errno);
    APP_LOG_ERROR("path=%s", kConfigPath);
    return false;
  }
  return true;
}

std::string LinuxBootConfig::PayloadProfileLabel() const {
  switch (payload) {
  case PayloadProfile::ProBaikal1Gb:
    return "Pro Baikal 1GB";
  case PayloadProfile::Generic1024Mb:
    return "Generic 1024MB";
  default:
    return "Auto (best for board)";
  }
}

std::string LinuxBootConfig::InstallTargetLabel() const {
  return (installTarget == InstallTarget::UsbStick) ? "USB stick (not synced)" : "Internal HDD";
}

std::string LinuxBootConfig::DistroLabel() const {
  return distro == DistroKind::Ubuntu ? "Ubuntu 24.04 XFCE" : "psxitarch (Arch)";
}

std::string LinuxBootConfig::InstallModeLabel() const {
  return installMode == InstallModeKind::NewSlot ? "Allocate new slot" : "Replace existing";
}

std::string LinuxBootConfig::ResolvePayloadPath() const {
  auto pick = [](const char *a, const char *b, const char *c, const char *d) -> std::string {
    if (pathReadable(a)) {
      return a;
    }
    if (pathReadable(b)) {
      return b;
    }
    if (pathReadable(c)) {
      return c;
    }
    if (pathReadable(d)) {
      return d;
    }
    return {};
  };

  PayloadProfile use = payload;
  if (use == PayloadProfile::Auto) {
    use = PayloadProfile::Generic1024Mb;
  }

  if (use == PayloadProfile::ProBaikal1Gb) {
    return pick("/data/payloads/linux-1024mb.bin", "/data/payloads/payload-1100-1gb-pro-baikal.bin",
                "/data/payloads/linux-1gb-pro-baikal.bin", "/data/payloads/linux-1024mb.elf");
  }
  return pick("/data/payloads/linux-1024mb.bin", "/data/payloads/payload-1100-1gb-pro-baikal.bin",
              "/data/payloads/linux-1gb-pro-baikal.bin", "/data/payloads/linux-1024mb.elf");
}

std::string LinuxBootConfig::BuildBootargs() const {
  // Display policy lives ONLY in BootDisplayMode.cpp (Animation vs HdmiLogs).
  // NEVER cgroupv1 / acpi=off / drm.edid_firmware on Baikal — see BootDisplay::CommonBootargsBase.
  return BootDisplay::BuildBootargs(BootDisplay::FromVerboseBootFlag(verboseBoot));
}

static bool writeInstallGbOrUseExisting(const std::string &gb) {
  if (Utility::WriteTextFile("/data/linux/boot/ps4-install-gb.txt", gb)) {
    return true;
  }
  if (Utility::WriteTextFile("/user/system/boot/ps4-install-gb.txt", gb)) {
    return true;
  }
  if (pathReadable("/data/linux/boot/ps4-install-gb.txt") ||
      pathReadable("/user/system/boot/ps4-install-gb.txt")) {
    APP_LOG_WARN("WriteBootFiles: ps4-install-gb not writable; using existing file from sync");
    return true;
  }
  APP_LOG_ERRNO("WriteBootFiles ps4-install-gb.txt", errno);
  return false;
}

bool LinuxBootConfig::WriteDistroMarkers() const {
  std::string distroLine = DistroId(distro);
  distroLine += "\n";
  std::string modeLine = (installMode == InstallModeKind::NewSlot) ? "new_slot\n" : "replace\n";
  std::string slotLine = DistroId(activeSlot);
  slotLine += "\n";
  bool ok = false;
  for (const char *dir : {"/data/linux/boot/", "/user/system/boot/"}) {
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-distro.txt", distroLine) || ok;
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-install-mode.txt", modeLine) || ok;
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-active-slot.txt", slotLine) || ok;
  }
  return ok;
}

bool LinuxBootConfig::WriteLaunchIntent(const char *intent) const {
  if (intent == nullptr || intent[0] == '\0') {
    return false;
  }
  std::string line(intent);
  if (line.back() != '\n') {
    line += "\n";
  }
  // Init reads /data first. A /user-only write can leave a stale /data "install"
  // stamp, and the next Boot would wipe Arch.img. /data must succeed.
  const bool dataOk = Utility::WriteTextFile("/data/linux/boot/ps4-linux-launch-intent.txt", line);
  if (!Utility::WriteTextFile("/user/system/boot/ps4-linux-launch-intent.txt", line)) {
    APP_LOG_WARN("WriteLaunchIntent: /user intent mirror failed — retry");
    (void)Utility::WriteTextFile("/user/system/boot/ps4-linux-launch-intent.txt", line);
  }
  (void)Utility::WriteTextFile("/user/home/ps4-linux-launch-intent.txt", line);
  (void)Utility::WriteTextFile("/data/pkg/ps4-linux-launch-intent.txt", line);
  (void)WriteDistroMarkers();
  if (!dataOk) {
    APP_LOG_WARN("WriteLaunchIntent: /data intent write failed");
  } else {
    APP_LOG_INFO("WriteLaunchIntent=%s (FULL perms)", intent);
  }
  return dataOk;
}

bool LinuxBootConfig::WriteBootFiles() const {
  std::string vram;
  Utility::StrSprintf(vram, "%d\n", vramMb);
  std::string gb;
  Utility::StrSprintf(gb, "%d\n", archGb);
  // Embed wall clock on cmdline so initramfs stamps work BEFORE /ps4hdd|/data mounts.
  std::string bootargs = BuildBootargs();
  {
    const std::time_t now = std::time(nullptr);
    if (now > 1700000000) {
      char utcArg[48];
      std::snprintf(utcArg, sizeof(utcArg), " ps4_orbis_utc=%lld", static_cast<long long>(now));
      bootargs += utcArg;
    }
  }
  if (!Utility::WriteTextFile("/data/linux/boot/vram.txt", vram)) {
    APP_LOG_ERRNO("WriteBootFiles vram.txt", errno);
    return false;
  }
  if (!Utility::WriteTextFile("/data/linux/boot/bootargs.txt", bootargs)) {
    APP_LOG_ERRNO("WriteBootFiles bootargs.txt", errno);
    return false;
  }
  if (!Utility::WriteTextFile("/user/system/boot/bootargs.txt", bootargs)) {
    APP_LOG_WARN("WriteBootFiles: /user bootargs mirror failed — retry");
    (void)Utility::WriteTextFile("/user/system/boot/bootargs.txt", bootargs);
  }
  // Separate product markers for initramfs (ps4-boot-display.sh).
  {
    const BootDisplayMode mode = BootDisplay::FromVerboseBootFlag(verboseBoot);
    std::string token = BootDisplay::FileToken(mode);
    token += "\n";
    (void)Utility::WriteTextFile("/data/linux/boot/ps4-boot-display.txt", token);
    (void)Utility::WriteTextFile("/user/system/boot/ps4-boot-display.txt", token);
  }
  if (installTarget == InstallTarget::InternalHdd && !writeInstallGbOrUseExisting(gb)) {
    return false;
  }
  if (!WritePs4NetworkInheritConf()) {
    APP_LOG_WARN("WriteBootFiles: ps4-net-inherit.conf not written (install netdebug may use DHCP)");
  }
  if (!writeOrbisUtcStamp()) {
    APP_LOG_WARN("WriteBootFiles: ps4-linux-orbis-utc.txt not written (install logs may show 1970)");
  }
  (void)WriteDistroMarkers();
  if (!Save()) {
    return false;
  }
  APP_LOG_INFO("WriteBootFiles OK vram=%d arch_gb=%d verbose=%d distro=%s", vramMb, archGb, verboseBoot ? 1 : 0,
               DistroId(distro));
  return true;
}

bool LinuxBootConfig::WriteGrowPartitionFlag(int currentGb, int targetGb) const {
  // Size SoT (ps4-arch-size-gb) is the durable control — written when we have a real GB.
  // Legacy grow-gb is armed only when image still needs extend; cleared by e2fsck on success.
  // NEVER-AGAIN: flag only on /data left grow invisible to UFS-first readers.
  // NEVER-AGAIN: (0,0) clear must NOT Clamp(0)→50 and overwrite a completed 150G SoT.
  const ArchGrow::FlagDecision d = ArchGrow::GrowFlagAction(currentGb, targetGb);
  const int sizeGb = ArchGrow::SizeSoTGbToWrite(currentGb, targetGb, d);
  bool ok = false;
  if (sizeGb > 0) {
    const std::string sizeLine = std::to_string(sizeGb) + "\n";
    for (int i = 0; i < ArchGrow::kOrbisSizeSoTPathCount; ++i) {
      ok = Utility::WriteTextFile(ArchGrow::kOrbisSizeSoTPaths[i], sizeLine) || ok;
    }
    // Keep install-gb in lockstep (same desired GB).
    (void)Utility::WriteTextFile("/user/system/boot/ps4-install-gb.txt", sizeLine);
    (void)Utility::WriteTextFile("/data/linux/boot/ps4-install-gb.txt", sizeLine);
  }
  if (d.action == ArchGrow::FlagAction::Unlink) {
    for (int i = 0; i < ArchGrow::kOrbisGrowFlagPathCount; ++i) {
      (void)unlink(ArchGrow::kOrbisGrowFlagPaths[i]);
    }
    APP_LOG_INFO("WriteGrowPartitionFlag: size SoT=%d GB (no grow needed, cur=%d)", sizeGb, currentGb);
    return true;
  }
  const std::string line = std::to_string(d.writeGb) + "\n";
  for (int i = 0; i < ArchGrow::kOrbisGrowFlagPathCount; ++i) {
    ok = Utility::WriteTextFile(ArchGrow::kOrbisGrowFlagPaths[i], line) || ok;
  }
  // Invalidate stale DONE status so UI / next Boot see NEEDED for the new target
  // (NEVER-AGAIN 2026-12-18: DONE target=150 hid a re-armed 160 grow).
  {
    char statusBody[256];
    ArchGrow::FormatGrowStatusBody(statusBody, sizeof(statusBody), "NEEDED", currentGb, d.writeGb,
                                   "orbis launcher armed grow");
    for (int i = 0; i < ArchGrow::kOrbisGrowStatusPathCount; ++i) {
      (void)Utility::WriteTextFile(ArchGrow::kOrbisGrowStatusPaths[i], statusBody);
    }
  }
  if (!ok) {
    APP_LOG_WARN("WriteGrowPartitionFlag: failed to write size/grow (%d -> %d GB)", currentGb, d.writeGb);
    return false;
  }
  APP_LOG_INFO("WriteGrowPartitionFlag: size SoT + grow armed %d GB -> %d GB", currentGb, d.writeGb);
  return true;
}

#endif // !PS4LINUX_BOOT_CONFIG_LITE
