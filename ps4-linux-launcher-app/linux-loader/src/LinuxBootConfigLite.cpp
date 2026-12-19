// Slim LinuxBootConfig for ship eboot (no nlohmann — keeps CSTP00003 under OneFamily FSELF ceiling).
// P0 SoT: overlays/PS4-BOOT-ORDER — bootargs via BootDisplayMode (acpi=noirq MUST).
#include "LinuxBootConfig.h"

#include <unistd.h>

#include <ctime>

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <string>

#include "AppFileLog.h"
#include "ArchGrowLogic.h"
#include "BootDisplayMode.h"
#include "Ps4NetworkInherit.h"
#include "Utility.h"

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
  if (id != nullptr && (std::strcmp(id, "ubuntu") == 0 || std::strcmp(id, "Ubuntu") == 0)) {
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

static bool readIntField(const std::string &raw, const char *key, int *out) {
  const std::string needle = std::string("\"") + key + "\":";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  const char *p = raw.c_str() + pos + needle.size();
  while (*p == ' ' || *p == '\t') {
    p++;
  }
  return std::sscanf(p, "%d", out) == 1;
}

static bool readBoolField(const std::string &raw, const char *key, bool *out) {
  const std::string needle = std::string("\"") + key + "\":";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  const char *p = raw.c_str() + pos + needle.size();
  while (*p == ' ' || *p == '\t') {
    p++;
  }
  if (std::strncmp(p, "true", 4) == 0) {
    *out = true;
    return true;
  }
  if (std::strncmp(p, "false", 5) == 0) {
    *out = false;
    return true;
  }
  return false;
}

static bool readQuotedField(const std::string &raw, const char *key, std::string *out) {
  const std::string needle = std::string("\"") + key + "\":";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  const size_t q = raw.find('"', pos + needle.size());
  if (q == std::string::npos) {
    return false;
  }
  const size_t q2 = raw.find('"', q + 1);
  if (q2 == std::string::npos) {
    return false;
  }
  *out = raw.substr(q + 1, q2 - q - 1);
  return true;
}

void LinuxBootConfig::Load() {
  std::string raw;
  if (!Utility::ReadTextFile(kConfigPath, raw)) {
    return;
  }
  (void)readIntField(raw, "vram_mb", &vramMb);
  (void)readIntField(raw, "arch_gb", &archGb);
  (void)readBoolField(raw, "verbose_boot", &verboseBoot);
  std::string payloadStr;
  if (readQuotedField(raw, "payload", &payloadStr)) {
    if (payloadStr == "pro_baikal_1gb") {
      payload = PayloadProfile::ProBaikal1Gb;
    } else if (payloadStr == "generic_1024") {
      payload = PayloadProfile::Generic1024Mb;
    } else {
      payload = PayloadProfile::Auto;
    }
  }
  std::string targetStr;
  if (readQuotedField(raw, "install_target", &targetStr)) {
    installTarget = (targetStr == "usb") ? InstallTarget::UsbStick : InstallTarget::InternalHdd;
  }
  std::string distroStr;
  if (readQuotedField(raw, "distro", &distroStr)) {
    distro = DistroFromId(distroStr.c_str());
  }
  std::string modeStr;
  if (readQuotedField(raw, "install_mode", &modeStr)) {
    installMode = (modeStr == "new_slot") ? InstallModeKind::NewSlot : InstallModeKind::Replace;
  }
  std::string slotStr;
  if (readQuotedField(raw, "active_slot", &slotStr)) {
    activeSlot = DistroFromId(slotStr.c_str());
  }
  Normalize();
}

bool LinuxBootConfig::Save() const {
  const char *payloadStr = "auto";
  switch (payload) {
  case PayloadProfile::ProBaikal1Gb:
    payloadStr = "pro_baikal_1gb";
    break;
  case PayloadProfile::Generic1024Mb:
    payloadStr = "generic_1024";
    break;
  default:
    break;
  }
  const char *targetStr = (installTarget == InstallTarget::UsbStick) ? "usb" : "internal_hdd";
  const char *modeStr = (installMode == InstallModeKind::NewSlot) ? "new_slot" : "replace";
  char buf[768];
  const int n = std::snprintf(
      buf, sizeof(buf),
      "{\n  \"vram_mb\": %d,\n  \"arch_gb\": %d,\n  \"verbose_boot\": %s,\n  "
      "\"payload\": \"%s\",\n  \"install_target\": \"%s\",\n  \"distro\": \"%s\",\n  "
      "\"install_mode\": \"%s\",\n  \"active_slot\": \"%s\"\n}\n",
      vramMb, archGb, verboseBoot ? "true" : "false", payloadStr, targetStr, DistroId(distro), modeStr,
      DistroId(activeSlot));
  if (n <= 0 || static_cast<size_t>(n) >= sizeof(buf)) {
    return false;
  }
  if (!Utility::WriteTextFile(kConfigPath, std::string(buf))) {
    APP_LOG_ERRNO("LinuxBootConfig::Save", errno);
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
  // Animation vs HdmiLogs policies are isolated in BootDisplayMode.cpp.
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
  const char *dirs[] = {"/data/linux/boot/", "/user/system/boot/"};
  for (const char *dir : dirs) {
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-distro.txt", distroLine) || ok;
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-install-mode.txt", modeLine) || ok;
    ok = Utility::WriteTextFile(std::string(dir) + "ps4-linux-active-slot.txt", slotLine) || ok;
  }
  APP_LOG_INFO("WriteDistroMarkers distro=%s mode=%s active=%s ok=%d", DistroId(distro),
               installMode == InstallModeKind::NewSlot ? "new_slot" : "replace", DistroId(activeSlot), ok ? 1 : 0);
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
  // Init reads /data first. Require that write so a stale "install" stamp cannot survive Boot.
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
  // LIVE + HDD mirror must match — stale HDD "animation" used to override menu "logs".
  // NEVER-AGAIN 2026-12-19: /user write is best-effort (`void`) left dual-slot utc split after Boot.
  if (!Utility::WriteTextFile("/user/system/boot/bootargs.txt", bootargs)) {
    APP_LOG_WARN("WriteBootFiles: /user bootargs mirror failed — retry");
    (void)Utility::WriteTextFile("/user/system/boot/bootargs.txt", bootargs);
  }
  if (!Utility::WriteTextFile("/user/system/boot/vram.txt", vram)) {
    APP_LOG_WARN("WriteBootFiles: /user vram mirror failed");
  }
  {
    const BootDisplayMode mode = BootDisplay::FromVerboseBootFlag(verboseBoot);
    std::string token = BootDisplay::FileToken(mode);
    token += "\n";
    if (!Utility::WriteTextFile("/data/linux/boot/ps4-boot-display.txt", token)) {
      APP_LOG_WARN("WriteBootFiles: ps4-boot-display on /data failed");
    }
    if (!Utility::WriteTextFile("/user/system/boot/ps4-boot-display.txt", token)) {
      APP_LOG_WARN("WriteBootFiles: ps4-boot-display on /user failed");
    }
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
  // Size SoT durable; legacy grow-gb only when extend still needed.
  // NEVER-AGAIN: (0,0) clear must not Clamp(0)→50 over a completed size SoT.
  const ArchGrow::FlagDecision d = ArchGrow::GrowFlagAction(currentGb, targetGb);
  const int sizeGb = ArchGrow::SizeSoTGbToWrite(currentGb, targetGb, d);
  bool ok = false;
  if (sizeGb > 0) {
    const std::string sizeLine = std::to_string(sizeGb) + "\n";
    for (int i = 0; i < ArchGrow::kOrbisSizeSoTPathCount; ++i) {
      ok = Utility::WriteTextFile(ArchGrow::kOrbisSizeSoTPaths[i], sizeLine) || ok;
    }
    (void)Utility::WriteTextFile("/user/system/boot/ps4-install-gb.txt", sizeLine);
    (void)Utility::WriteTextFile("/data/linux/boot/ps4-install-gb.txt", sizeLine);
  }
  if (d.action == ArchGrow::FlagAction::Unlink) {
    for (int i = 0; i < ArchGrow::kOrbisGrowFlagPathCount; ++i) {
      (void)unlink(ArchGrow::kOrbisGrowFlagPaths[i]);
    }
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
