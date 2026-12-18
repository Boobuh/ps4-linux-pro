#include "LinuxInstallDetect.h"

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#if __has_include(<sys/statvfs.h>)
#include <sys/statvfs.h>
#define PS4LINUX_HAVE_STATVFS 1
#elif __has_include(<sys/mount.h>)
#include <sys/mount.h>
#include <sys/param.h>
#define PS4LINUX_HAVE_STATFS 1
#endif

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <string>

#include "AppFileLog.h"
#include "ArchGrowLogic.h"
#include "Utility.h"

namespace {

static constexpr const char *kArchImgPaths[] = {
    "/user/home/Arch.img",
    "/user/home/Ubuntu.img",
};

static constexpr const char *kActiveSlotPaths[] = {
    "/data/linux/boot/ps4-linux-active-slot.txt",
    "/user/system/boot/ps4-linux-active-slot.txt",
};

static constexpr const char *kHomeScanDir = "/user/home";

// Homebrew often cannot open /user/home or /user/system/boot — prefer app-writable /data/linux/boot.
// Some installs wrote `.meta.txt` / arch-marker; accept all known names.
static constexpr const char *kInstallMetaPaths[] = {
    "/data/linux/boot/ps4-linux-installed.meta",
    "/data/linux/boot/ps4-linux-installed.meta.txt",
    "/user/system/boot/ps4-linux-installed.meta",
    "/user/system/boot/ps4-linux-installed.meta.txt",
};

static constexpr const char *kArchMarkerPaths[] = {
    "/data/linux/boot/ps4-linux-arch-marker.txt",
    "/user/system/boot/ps4-linux-arch-marker.txt",
};

static constexpr const char *kInstallStatusPaths[] = {
    "/data/linux/boot/install-status.txt",
    "/user/system/boot/install-status.txt",
};

static constexpr int64_t kOneGb = 1024LL * 1024LL * 1024LL;
static constexpr int64_t kMinPartialBytes = 256LL * 1024LL * 1024LL;
static constexpr off_t kExt2MagicOffset = 1024 + 56;

bool fileExists(const char *path) { return path != nullptr && access(path, R_OK) == 0; }

int64_t fileSizeBytes(const char *path) { return Utility::FileSizeBytes(path); }

bool probeFsSpace(int64_t *totalOut, int64_t *freeOut) {
  if (totalOut) {
    *totalOut = -1;
  }
  if (freeOut) {
    *freeOut = -1;
  }
  static const char *kRoots[] = {"/user", "/user/home", "/data", "/"};
  for (const char *root : kRoots) {
#if defined(PS4LINUX_HAVE_STATVFS)
    struct statvfs v {};
    if (statvfs(root, &v) != 0) {
      continue;
    }
    const int64_t bsize = static_cast<int64_t>(v.f_frsize ? v.f_frsize : v.f_bsize);
    if (bsize <= 0) {
      continue;
    }
    if (totalOut) {
      *totalOut = static_cast<int64_t>(v.f_blocks) * bsize;
    }
    if (freeOut) {
      *freeOut = static_cast<int64_t>(v.f_bavail) * bsize;
    }
    APP_LOG_INFO("Disk probe: statvfs(%s) total=%lld free=%lld", root,
                 static_cast<long long>(totalOut ? *totalOut : -1),
                 static_cast<long long>(freeOut ? *freeOut : -1));
    return true;
#elif defined(PS4LINUX_HAVE_STATFS)
    struct statfs s {};
    if (statfs(root, &s) != 0) {
      continue;
    }
    const int64_t bsize = static_cast<int64_t>(s.f_bsize);
    if (bsize <= 0) {
      continue;
    }
    if (totalOut) {
      *totalOut = static_cast<int64_t>(s.f_blocks) * bsize;
    }
    if (freeOut) {
      *freeOut = static_cast<int64_t>(s.f_bavail) * bsize;
    }
    APP_LOG_INFO("Disk probe: statfs(%s) total=%lld free=%lld", root,
                 static_cast<long long>(totalOut ? *totalOut : -1),
                 static_cast<long long>(freeOut ? *freeOut : -1));
    return true;
#else
    (void)root;
    break;
#endif
  }
  APP_LOG_WARN("Disk probe: no statvfs/statfs — free space unknown");
  return false;
}

bool probeImgUsage(const char *path, int64_t *logicalOut, int64_t *onDiskOut) {
  if (logicalOut) {
    *logicalOut = -1;
  }
  if (onDiskOut) {
    *onDiskOut = -1;
  }
  if (path == nullptr || path[0] == '\0') {
    return false;
  }
  struct stat st {};
  if (stat(path, &st) == 0) {
    if (logicalOut) {
      *logicalOut = static_cast<int64_t>(st.st_size);
    }
    if (onDiskOut) {
      // st_blocks is 512-byte units on BSD/Orbis.
      *onDiskOut = static_cast<int64_t>(st.st_blocks) * 512LL;
    }
    return true;
  }
  // Fallback: open+lseek logical size only.
  const int64_t sz = fileSizeBytes(path);
  if (sz >= 0) {
    if (logicalOut) {
      *logicalOut = sz;
    }
    if (onDiskOut) {
      *onDiskOut = -1;
    }
    return true;
  }
  return false;
}

bool parseCacheI64(const std::string &raw, const char *key, int64_t *out) {
  if (out == nullptr || key == nullptr) {
    return false;
  }
  const std::string needle = std::string(key) + "=";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  size_t start = pos + needle.size();
  size_t end = raw.find('\n', start);
  if (end == std::string::npos) {
    end = raw.size();
  }
  *out = static_cast<int64_t>(std::atoll(raw.substr(start, end - start).c_str()));
  return true;
}

bool parseCacheStr(const std::string &raw, const char *key, std::string *out) {
  if (out == nullptr || key == nullptr) {
    return false;
  }
  const std::string needle = std::string(key) + "=";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  size_t start = pos + needle.size();
  size_t end = raw.find('\n', start);
  if (end == std::string::npos) {
    end = raw.size();
  }
  *out = raw.substr(start, end - start);
  while (!out->empty() && (out->back() == '\r' || out->back() == ' ')) {
    out->pop_back();
  }
  return !out->empty();
}

bool loadDiskCacheFile(LinuxDiskCache *out) {
  if (out == nullptr) {
    return false;
  }
  std::string raw;
  if (!Utility::ReadTextFile(LinuxDiskCache::kPath, raw) || raw.empty()) {
    return false;
  }
  int64_t ver = 0;
  parseCacheI64(raw, "cache_version", &ver);
  if (ver != 1) {
    return false;
  }
  parseCacheI64(raw, "probed_at", &out->probedAtUnix);
  parseCacheI64(raw, "user_total_bytes", &out->userTotalBytes);
  parseCacheI64(raw, "user_free_bytes", &out->userFreeBytes);
  parseCacheI64(raw, "arch_logical_bytes", &out->archLogicalBytes);
  parseCacheI64(raw, "arch_ondisk_bytes", &out->archOnDiskBytes);
  parseCacheI64(raw, "ubuntu_logical_bytes", &out->ubuntuLogicalBytes);
  parseCacheI64(raw, "ubuntu_ondisk_bytes", &out->ubuntuOnDiskBytes);
  int64_t flag = 0;
  if (parseCacheI64(raw, "arch_ready", &flag)) {
    out->archSlotReady = flag != 0;
  }
  if (parseCacheI64(raw, "ubuntu_ready", &flag)) {
    out->ubuntuSlotReady = flag != 0;
  }
  if (parseCacheI64(raw, "fs_ok", &flag)) {
    out->fsProbeOk = flag != 0;
  }
  if (parseCacheI64(raw, "slots_ok", &flag)) {
    out->slotsProbeOk = flag != 0;
  }
  parseCacheStr(raw, "active_slot", &out->activeSlot);
  // NEVER-AGAIN: a failed probe (-1 / slots_ok=0) was cached forever → meta arch_gb=100
  // stuck the Grow UI even after Arch.img was 150G on disk.
  if (!out->slotsProbeOk && out->archLogicalBytes < 0 && out->ubuntuLogicalBytes < 0) {
    out->loadedFromCache = false;
    return false;
  }
  out->loadedFromCache = true;
  return true;
}

bool saveDiskCacheFile(const LinuxDiskCache &c) {
  Utility::EnsureParentDirFullPerms(LinuxDiskCache::kPath);
  char body[768];
  std::snprintf(body, sizeof(body),
                "cache_version=1\n"
                "probed_at=%lld\n"
                "user_total_bytes=%lld\n"
                "user_free_bytes=%lld\n"
                "arch_logical_bytes=%lld\n"
                "arch_ondisk_bytes=%lld\n"
                "ubuntu_logical_bytes=%lld\n"
                "ubuntu_ondisk_bytes=%lld\n"
                "arch_ready=%d\n"
                "ubuntu_ready=%d\n"
                "active_slot=%s\n"
                "fs_ok=%d\n"
                "slots_ok=%d\n",
                static_cast<long long>(c.probedAtUnix), static_cast<long long>(c.userTotalBytes),
                static_cast<long long>(c.userFreeBytes), static_cast<long long>(c.archLogicalBytes),
                static_cast<long long>(c.archOnDiskBytes), static_cast<long long>(c.ubuntuLogicalBytes),
                static_cast<long long>(c.ubuntuOnDiskBytes), c.archSlotReady ? 1 : 0, c.ubuntuSlotReady ? 1 : 0,
                c.activeSlot.empty() ? "psxitarch" : c.activeSlot.c_str(), c.fsProbeOk ? 1 : 0,
                c.slotsProbeOk ? 1 : 0);
  if (!Utility::WriteTextFile(LinuxDiskCache::kPath, body)) {
    APP_LOG_WARN("Disk cache: failed to write %s", LinuxDiskCache::kPath);
    return false;
  }
  APP_LOG_INFO("Disk cache: wrote %s", LinuxDiskCache::kPath);
  return true;
}

bool fileHasExt2Superblock(const char *path) {
  if (path == nullptr || path[0] == '\0') {
    return false;
  }
  const int fd = open(path, O_RDONLY);
  if (fd < 0) {
    return false;
  }
  unsigned char magic[2] = {0, 0};
  bool ok = false;
  if (lseek(fd, kExt2MagicOffset, SEEK_SET) == kExt2MagicOffset) {
    if (read(fd, magic, 2) == 2 && magic[0] == 0x53 && magic[1] == 0xEF) {
      ok = true;
    }
  }
  close(fd);
  return ok;
}

bool readMetaField(const std::string &raw, const char *key, std::string *out) {
  const std::string needle = std::string(key) + "=";
  const size_t pos = raw.find(needle);
  if (pos == std::string::npos) {
    return false;
  }
  size_t start = pos + needle.size();
  size_t end = raw.find('\n', start);
  if (end == std::string::npos) {
    end = raw.size();
  }
  *out = raw.substr(start, end - start);
  return !out->empty();
}

bool installStatusIndicatesComplete(const std::string &status) {
  return status.find("Step 3/3 done") != std::string::npos ||
         status.find("extract finished") != std::string::npos ||
         status.find("switch_root") != std::string::npos ||
         status.find("install_complete=1") != std::string::npos;
}

bool metaLooksComplete(const std::string &meta) {
  if (meta.empty()) {
    return false;
  }
  std::string completeVal;
  if (readMetaField(meta, "install_complete", &completeVal) && completeVal == "1") {
    return true;
  }
  // Short marker files (e.g. "psxitarch" / "installed") without key=value.
  if (meta.find("install_complete") == std::string::npos && meta.size() < 128) {
    if (meta.find("psxitarch") != std::string::npos || meta.find("arch") != std::string::npos ||
        meta.find("installed") != std::string::npos) {
      return true;
    }
  }
  return false;
}

void applyDistroFromMeta(const std::string &meta, LinuxInstallState *out) {
  if (out == nullptr || meta.empty()) {
    return;
  }
  if (!readMetaField(meta, "distro", &out->distro)) {
    if (meta.find("psxitarch") != std::string::npos) {
      out->distro = "psxitarch";
    } else if (meta.find("ubuntu") != std::string::npos) {
      out->distro = "ubuntu";
    }
  }
  std::string gbStr;
  if (readMetaField(meta, "arch_gb", &gbStr)) {
    out->metaArchGb = std::atoi(gbStr.c_str());
  }
  if (out->distro.empty()) {
    out->distro = "psxitarch";
  }
}

bool fillReadyFromMetaStatus(const std::string &meta, const std::string &status, LinuxInstallState *out) {
  if (out == nullptr) {
    return false;
  }
  bool complete = metaLooksComplete(meta);
  applyDistroFromMeta(meta, out);
  if (!complete && !status.empty() && installStatusIndicatesComplete(status)) {
    complete = true;
  }
  if (!complete) {
    return false;
  }
  out->level = LinuxInstallLevel::Ready;
  out->archImgPath = kArchImgPaths[0];
  if (out->metaArchGb >= 50) {
    out->archImgSizeGb = out->metaArchGb;
  }
  if (out->distro.empty()) {
    out->distro = "psxitarch";
  }
  return true;
}

bool endsWithImg(const char *name) {
  if (name == nullptr) {
    return false;
  }
  const size_t len = std::strlen(name);
  return len >= 4 && std::strcmp(name + len - 4, ".img") == 0;
}

bool resolveArchImgPath(std::string *outPath, int64_t *outBytes) {
  int64_t bestBytes = -1;
  std::string best;

  for (const char *path : kArchImgPaths) {
    const int64_t bytes = fileSizeBytes(path);
    if (bytes >= 0 && bytes > bestBytes) {
      bestBytes = bytes;
      best = path;
    }
  }

  DIR *dir = opendir(kHomeScanDir);
  if (dir != nullptr) {
    struct dirent *ent = nullptr;
    while ((ent = readdir(dir)) != nullptr) {
      if (ent->d_name[0] == '.' || !endsWithImg(ent->d_name)) {
        continue;
      }
      char path[320];
      std::snprintf(path, sizeof(path), "%s/%s", kHomeScanDir, ent->d_name);
      const int64_t bytes = fileSizeBytes(path);
      if (bytes >= 0 && bytes > bestBytes) {
        bestBytes = bytes;
        best = path;
      }
    }
    closedir(dir);
  }

  if (bestBytes < 0 || best.empty()) {
    if (outBytes != nullptr) {
      *outBytes = -1;
    }
    return false;
  }
  if (outPath != nullptr) {
    *outPath = best;
  }
  if (outBytes != nullptr) {
    *outBytes = bestBytes;
  }
  return true;
}

bool readFirstExistingText(const char *const *paths, size_t count, std::string *out) {
  for (size_t i = 0; i < count; i++) {
    if (Utility::ReadTextFile(paths[i], *out)) {
      return true;
    }
  }
  out->clear();
  return false;
}

/// Prefer grow-status / size SoT over stale meta arch_gb when Orbis cannot stat Arch.img.
void applyDurableArchImageGb(LinuxInstallState *out) {
  if (out == nullptr) {
    return;
  }
  int probed = out->archImgSizeGb > 0 ? out->archImgSizeGb : 0;
  if (out->disk.archLogicalBytes > 0) {
    const int live = out->disk.ArchLogicalGbCeil();
    if (live > probed) {
      probed = live;
    }
  }
  ArchGrow::GrowStatusInfo st;
  for (int i = 0; i < ArchGrow::kOrbisGrowStatusPathCount; ++i) {
    std::string raw;
    if (!Utility::ReadTextFile(ArchGrow::kOrbisGrowStatusPaths[i], raw) || raw.empty()) {
      continue;
    }
    st = ArchGrow::ParseGrowStatusText(raw.c_str());
    if (st.state != ArchGrow::GrowState::Unknown || st.imgGb > 0) {
      break;
    }
  }
  int sizeSoT = 0;
  for (int i = 0; i < ArchGrow::kOrbisSizeSoTPathCount; ++i) {
    std::string raw;
    if (!Utility::ReadTextFile(ArchGrow::kOrbisSizeSoTPaths[i], raw) || raw.empty()) {
      continue;
    }
    int digits = 0;
    for (char c : raw) {
      if (c >= '0' && c <= '9') {
        digits = digits * 10 + (c - '0');
      } else if (digits > 0) {
        break;
      }
    }
    if (digits > 0) {
      sizeSoT = ArchGrow::ClampArchGb(digits);
      break;
    }
  }
  if (sizeSoT <= 0) {
    static constexpr const char *kInstallGb[] = {"/data/linux/boot/ps4-install-gb.txt",
                                                 "/user/system/boot/ps4-install-gb.txt"};
    for (const char *p : kInstallGb) {
      std::string raw;
      if (!Utility::ReadTextFile(p, raw) || raw.empty()) {
        continue;
      }
      int digits = 0;
      for (char c : raw) {
        if (c >= '0' && c <= '9') {
          digits = digits * 10 + (c - '0');
        } else if (digits > 0) {
          break;
        }
      }
      if (digits > 0) {
        sizeSoT = ArchGrow::ClampArchGb(digits);
        break;
      }
    }
  }
  bool growFlag = false;
  for (int i = 0; i < ArchGrow::kOrbisGrowFlagPathCount; ++i) {
    if (access(ArchGrow::kOrbisGrowFlagPaths[i], R_OK) == 0) {
      growFlag = true;
      break;
    }
  }
  const int effective = ArchGrow::EffectiveCurrentGb(probed, st.imgGb, ArchGrow::GrowStateIsComplete(st.state),
                                                    sizeSoT, growFlag);
  if (effective > 0) {
    out->archImgSizeGb = effective;
    if (out->metaArchGb > 0 && out->metaArchGb < effective) {
      out->metaArchGb = effective;
    }
  }
}

void mirrorInstallMeta(const LinuxInstallState &state) {
  if (!state.IsReady()) {
    return;
  }
  // Prefer durable-corrected archImgSizeGb. NEVER skip when meta already exists —
  // NEVER-AGAIN 2026-12-18: early-return left arch_gb=100 forever after 150G grow.
  const int gb = state.archImgSizeGb > 0 ? state.archImgSizeGb
                                         : (state.metaArchGb > 0 ? state.metaArchGb : 0);
  if (gb < ArchGrow::kArchGbMin) {
    return;
  }
  const char *distro = state.distro.empty() ? "psxitarch" : state.distro.c_str();
  char meta[192];
  std::snprintf(meta, sizeof(meta), "distro=%s\narch_gb=%d\ninstall_complete=1\n", distro, gb);
  const std::string body(meta);
  for (const char *path : kInstallMetaPaths) {
    // Skip rewrite only when on-disk arch_gb already matches (avoid churn).
    std::string existing;
    if (Utility::ReadTextFile(path, existing) && !existing.empty()) {
      std::string oldGb;
      if (readMetaField(existing, "arch_gb", &oldGb) && std::atoi(oldGb.c_str()) == gb) {
        continue;
      }
    }
    if (Utility::WriteTextFile(path, body)) {
      APP_LOG_INFO("Install detect: synced meta arch_gb=%d → %s", gb, path);
    }
  }
}

} // namespace

namespace {

constexpr int64_t kGb = 1024LL * 1024LL * 1024LL;

int64_t bytesToGbFloor(int64_t bytes) { return bytes < 0 ? -1 : bytes / kGb; }
int64_t bytesToGbCeil(int64_t bytes) { return bytes < 0 ? -1 : (bytes + kGb - 1) / kGb; }

void formatBytesAsGb(char *buf, size_t n, int64_t bytes) {
  if (buf == nullptr || n == 0) {
    return;
  }
  if (bytes < 0) {
    std::snprintf(buf, n, "—");
    return;
  }
  const double gb = static_cast<double>(bytes) / static_cast<double>(kGb);
  if (gb >= 100.0) {
    std::snprintf(buf, n, "%.0f GB", gb);
  } else if (gb >= 10.0) {
    std::snprintf(buf, n, "%.1f GB", gb);
  } else {
    std::snprintf(buf, n, "%.2f GB", gb);
  }
}

} // namespace

int LinuxDiskCache::FreeGbFloor() const { return static_cast<int>(bytesToGbFloor(userFreeBytes)); }
int LinuxDiskCache::ArchLogicalGbCeil() const { return static_cast<int>(bytesToGbCeil(archLogicalBytes)); }
int LinuxDiskCache::UbuntuLogicalGbCeil() const { return static_cast<int>(bytesToGbCeil(ubuntuLogicalBytes)); }

std::string LinuxDiskCache::FormatDiskLine() const {
  char freeBuf[32], archBuf[48], ubuBuf[48], archDisk[32], ubuDisk[32];
  formatBytesAsGb(freeBuf, sizeof(freeBuf), userFreeBytes);
  formatBytesAsGb(archBuf, sizeof(archBuf), archLogicalBytes);
  formatBytesAsGb(ubuBuf, sizeof(ubuBuf), ubuntuLogicalBytes);
  formatBytesAsGb(archDisk, sizeof(archDisk), archOnDiskBytes);
  formatBytesAsGb(ubuDisk, sizeof(ubuDisk), ubuntuOnDiskBytes);

  char line[320];
  if (archLogicalBytes >= 0 && ubuntuLogicalBytes >= 0) {
    std::snprintf(line, sizeof(line), "HDD free %s · Arch %s (used %s) · Ubuntu %s (used %s)", freeBuf, archBuf,
                  archDisk, ubuBuf, ubuDisk);
  } else if (archLogicalBytes >= 0) {
    std::snprintf(line, sizeof(line), "HDD free %s · Arch %s (used %s) · Ubuntu —", freeBuf, archBuf, archDisk);
  } else if (ubuntuLogicalBytes >= 0) {
    std::snprintf(line, sizeof(line), "HDD free %s · Arch — · Ubuntu %s (used %s)", freeBuf, ubuBuf, ubuDisk);
  } else {
    std::snprintf(line, sizeof(line), "HDD free %s · no Linux slot images", freeBuf);
  }
  return std::string(line);
}

LinuxDiskCache ProbeLinuxDiskCache(bool forceRefresh) {
  LinuxDiskCache cached;
  if (!forceRefresh && loadDiskCacheFile(&cached)) {
    APP_LOG_INFO("Disk cache: loaded %s (probed_at=%lld)", LinuxDiskCache::kPath,
                 static_cast<long long>(cached.probedAtUnix));
    return cached;
  }

  LinuxDiskCache live;
  live.probedAtUnix = static_cast<int64_t>(time(nullptr));
  live.fsProbeOk = probeFsSpace(&live.userTotalBytes, &live.userFreeBytes);

  int64_t archLog = -1, archDisk = -1, ubuLog = -1, ubuDisk = -1;
  const bool archOk = probeImgUsage("/user/home/Arch.img", &archLog, &archDisk);
  const bool ubuOk = probeImgUsage("/user/home/Ubuntu.img", &ubuLog, &ubuDisk);
  live.archLogicalBytes = archLog;
  live.archOnDiskBytes = archDisk;
  live.ubuntuLogicalBytes = ubuLog;
  live.ubuntuOnDiskBytes = ubuDisk;
  live.slotsProbeOk = archOk || ubuOk || access("/user/home", F_OK) == 0;

  live.archSlotReady = archLog >= kMinPartialBytes && fileHasExt2Superblock("/user/home/Arch.img");
  live.ubuntuSlotReady = ubuLog >= kMinPartialBytes && fileHasExt2Superblock("/user/home/Ubuntu.img");

  std::string slot;
  if (readFirstExistingText(kActiveSlotPaths, sizeof(kActiveSlotPaths) / sizeof(kActiveSlotPaths[0]), &slot)) {
    while (!slot.empty() && (slot.back() == '\n' || slot.back() == '\r' || slot.back() == ' ')) {
      slot.pop_back();
    }
    live.activeSlot = slot;
  } else if (live.ubuntuSlotReady && !live.archSlotReady) {
    live.activeSlot = "ubuntu";
  } else {
    live.activeSlot = "psxitarch";
  }

  live.loadedFromCache = false;
  (void)saveDiskCacheFile(live);
  return live;
}

LinuxInstallState DetectLinuxInstallOnHdd(bool forceDiskRefresh) {
  LinuxInstallState out;
  out.disk = ProbeLinuxDiskCache(forceDiskRefresh);
  out.diskLine = out.disk.FormatDiskLine();
  out.archSlotReady = out.disk.archSlotReady;
  out.ubuntuSlotReady = out.disk.ubuntuSlotReady;
  out.activeSlot = out.disk.activeSlot.empty() ? "psxitarch" : out.disk.activeSlot;
  if (out.disk.archLogicalBytes >= 0) {
    out.archImgSizeGb = out.disk.ArchLogicalGbCeil();
  }

  {
    // Prefer live slot readiness from disk probe; keep previous semantics if probe couldn't open images.
    if (!out.disk.slotsProbeOk) {
      const int64_t archB = fileSizeBytes("/user/home/Arch.img");
      const int64_t ubuB = fileSizeBytes("/user/home/Ubuntu.img");
      out.archSlotReady = archB >= kMinPartialBytes && fileHasExt2Superblock("/user/home/Arch.img");
      out.ubuntuSlotReady = ubuB >= kMinPartialBytes && fileHasExt2Superblock("/user/home/Ubuntu.img");
      std::string slot;
      if (readFirstExistingText(kActiveSlotPaths, sizeof(kActiveSlotPaths) / sizeof(kActiveSlotPaths[0]), &slot)) {
        while (!slot.empty() && (slot.back() == '\n' || slot.back() == '\r' || slot.back() == ' ')) {
          slot.pop_back();
        }
        out.activeSlot = slot;
      } else if (out.ubuntuSlotReady && !out.archSlotReady) {
        out.activeSlot = "ubuntu";
      } else {
        out.activeSlot = "psxitarch";
      }
    }
  }

  int64_t archBytes = -1;
  std::string archPath;
  if (!resolveArchImgPath(&archPath, &archBytes) || archBytes < 0) {
    std::string meta;
    std::string status;
    std::string marker;
    const bool hasMeta =
        readFirstExistingText(kInstallMetaPaths, sizeof(kInstallMetaPaths) / sizeof(kInstallMetaPaths[0]), &meta);
    const bool hasStatus = readFirstExistingText(kInstallStatusPaths,
                                                 sizeof(kInstallStatusPaths) / sizeof(kInstallStatusPaths[0]), &status);
    const bool hasMarker =
        readFirstExistingText(kArchMarkerPaths, sizeof(kArchMarkerPaths) / sizeof(kArchMarkerPaths[0]), &marker);
    if (!hasMeta && hasMarker) {
      meta = marker;
    }
    if (fillReadyFromMetaStatus(meta, status, &out) ||
        (hasMarker && fillReadyFromMetaStatus(marker, status, &out))) {
      applyDurableArchImageGb(&out);
      APP_LOG_INFO("Install detect: ready from boot markers (Arch.img not statted by Orbis app)");
      const int showGb = out.archImgSizeGb > 0 ? out.archImgSizeGb : ((out.metaArchGb > 0) ? out.metaArchGb : 0);
      const char *distro = out.distro.empty() ? "psxitarch" : out.distro.c_str();
      char buf[240];
      std::snprintf(buf, sizeof(buf),
                    "Linux ready: %s on internal HDD (%d GB) — Run from menu (image may be hidden to Orbis)",
                    distro, showGb > 0 ? showGb : 100);
      out.summaryLine = buf;
      mirrorInstallMeta(out);
      return out;
    }
    if (hasMeta || hasStatus || hasMarker) {
      out.summaryLine = "Install markers present but incomplete — Refresh or Setup new";
      out.level = LinuxInstallLevel::Partial;
      applyDistroFromMeta(meta.empty() ? marker : meta, &out);
      APP_LOG_WARN("Install detect: incomplete meta/status/marker without Arch.img (meta=%d status=%d marker=%d)",
                   hasMeta ? 1 : 0, hasStatus ? 1 : 0, hasMarker ? 1 : 0);
      return out;
    }
    if (access(kArchImgPaths[0], F_OK) == 0) {
      APP_LOG_WARN("Install detect: %s exists but size unreadable (errno %d)", kArchImgPaths[0], errno);
      // Exists but unreadable size — treat as installed (psxitarch) so UI shows Run, not Install.
      out.level = LinuxInstallLevel::Ready;
      out.distro = "psxitarch";
      out.archImgPath = kArchImgPaths[0];
      applyDurableArchImageGb(&out);
      out.summaryLine = "Linux ready: psxitarch (Arch.img present) — Run from menu";
      mirrorInstallMeta(out);
      return out;
    }
    // GoldHEN FTP often sees Arch.img while the title sandbox cannot open /user/home.
    // Prefer never showing "No Linux partition" when boot stack is present — UI should offer Boot.
    APP_LOG_WARN("Install detect: no Arch.img/meta/status/marker readable (errno=%d) — check /data/linux/boot markers",
                 errno);
    out.summaryLine = "No Linux partition on PS4 HDD (Arch.img not on /user/home)";
    return out;
  }
  out.archImgPath = archPath;
  out.hasLinuxExt2Partition = fileHasExt2Superblock(archPath.c_str());
  APP_LOG_INFO("Install detect: partition %s %lld B ext2=%d", archPath.c_str(), static_cast<long long>(archBytes),
               out.hasLinuxExt2Partition ? 1 : 0);

  out.archImgSizeGb = static_cast<int>((archBytes + kOneGb - 1) / kOneGb);
  if (archBytes < kMinPartialBytes) {
    out.level = LinuxInstallLevel::Partial;
    out.summaryLine = "Partial Linux partition (image too small — use Setup new)";
    return out;
  }

  std::string meta;
  if (readFirstExistingText(kInstallMetaPaths, sizeof(kInstallMetaPaths) / sizeof(kInstallMetaPaths[0]), &meta)) {
    applyDistroFromMeta(meta, &out);
    if (metaLooksComplete(meta)) {
      out.level = LinuxInstallLevel::Ready;
    }
  }
  std::string marker;
  if (out.distro.empty() &&
      readFirstExistingText(kArchMarkerPaths, sizeof(kArchMarkerPaths) / sizeof(kArchMarkerPaths[0]), &marker)) {
    applyDistroFromMeta(marker, &out);
    if (metaLooksComplete(marker)) {
      out.level = LinuxInstallLevel::Ready;
    }
  }

  std::string status;
  if (readFirstExistingText(kInstallStatusPaths, sizeof(kInstallStatusPaths) / sizeof(kInstallStatusPaths[0]),
                            &status) &&
      installStatusIndicatesComplete(status)) {
    out.level = LinuxInstallLevel::Ready;
  }

  if (out.level != LinuxInstallLevel::Ready && out.archImgSizeGb >= 50 && out.hasLinuxExt2Partition) {
    out.level = LinuxInstallLevel::Ready;
    APP_LOG_INFO("Install detect: ext2 Linux partition %d GB — treating as installed", out.archImgSizeGb);
  }

  if (out.level != LinuxInstallLevel::Ready) {
    out.level = LinuxInstallLevel::Partial;
    if (out.hasLinuxExt2Partition) {
      out.summaryLine = "Linux ext2 partition found — finish install or use Boot (not native PS4 storage)";
    } else if (out.archImgSizeGb >= 10) {
      out.summaryLine = "Linux partition file allocated — formatting/install not finished (Setup new to retry)";
    } else {
      out.summaryLine = "Partial Linux partition — use Setup new to wipe and retry";
    }
    return out;
  }

  applyDurableArchImageGb(&out);
  mirrorInstallMeta(out);

  const int showGb = out.archImgSizeGb > 0 ? out.archImgSizeGb : ((out.metaArchGb > 0) ? out.metaArchGb : 0);
  const char *distro = out.distro.empty() ? "psxitarch" : out.distro.c_str();
  char buf[224];
  std::snprintf(buf, sizeof(buf),
                "Linux partition ready: %s ext2 in Arch.img (%d GB) — separate from native PS4 — boot OK", distro,
                showGb);
  out.summaryLine = buf;
  return out;
}

bool WipeLinuxSlotForReinstall(const char *distroId) {
  const bool ubuntu = distroId != nullptr && std::strcmp(distroId, "ubuntu") == 0;
  const char *img = ubuntu ? "/user/home/Ubuntu.img" : "/user/home/Arch.img";
  const char *metaA = ubuntu ? "/user/system/boot/ps4-linux-ubuntu.meta" : "/user/system/boot/ps4-linux-installed.meta";
  const char *metaB = ubuntu ? "/data/linux/boot/ps4-linux-ubuntu.meta" : "/data/linux/boot/ps4-linux-installed.meta";
  static const char *kShared[] = {
      "/user/system/boot/install-status.txt",
      "/data/linux/boot/install-status.txt",
      "/data/linux/boot/ps4-linux-launch-intent.txt",
      "/user/system/boot/ps4-linux-launch-intent.txt",
  };
  bool any = false;
  if (fileExists(img) && unlink(img) == 0) {
    any = true;
    APP_LOG_INFO("Wipe slot: removed %s", img);
  }
  for (const char *path : {metaA, metaB}) {
    if (fileExists(path) && unlink(path) == 0) {
      any = true;
    }
  }
  if (!ubuntu) {
    for (const char *path : {"/user/system/boot/ps4-linux-installed.meta.txt", "/data/linux/boot/ps4-linux-installed.meta.txt",
                             "/data/linux/boot/ps4-linux-arch-marker.txt", "/user/system/boot/ps4-linux-arch-marker.txt"}) {
      if (fileExists(path) && unlink(path) == 0) {
        any = true;
      }
    }
  }
  for (const char *path : kShared) {
    if (fileExists(path) && unlink(path) == 0) {
      any = true;
    }
  }
  return any;
}

bool WipeLinuxInstallForReinstall() {
  // Legacy entry: wipe Arch slot only (Ubuntu sibling preserved).
  return WipeLinuxSlotForReinstall("psxitarch");
}