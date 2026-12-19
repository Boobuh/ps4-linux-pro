#ifndef INITRAMFS_SELECT_H
#define INITRAMFS_SELECT_H

#include <cstdint>
#include <string>
#include <vector>

#include "PlatformDetect.h"

struct InitramfsCatalogEntry {
  const char *id;
  const char *title;
  const char *url;      // empty → no HTTPS download (local / Mac sync only)
  const char *fileName; // under /data/linux/boot/
  int64_t expectedBytes;
  int64_t minBytes;
  int64_t maxBytes;
  unsigned southbridges;   // KernelSbMask bits
  const char *kernelIds;   // comma-separated catalog kernel ids; empty = any
  bool recommended;
};

struct InitramfsOption {
  std::string id;
  std::string title;
  std::string path; // absolute path on console
  std::string url;
  int64_t bytes = -1;
  int64_t minBytes = 0;
  int64_t maxBytes = 0;
  int64_t expectedBytes = 0;
  bool isActive = false;
  bool onDisk = false;
  bool canDownload = false;
  bool recommended = false;
};

namespace InitramfsCatalog {
int Count();
const InitramfsCatalogEntry &Entry(int index);
bool CompatibleWithKernel(const InitramfsCatalogEntry &e, const char *kernelId);
bool CompatibleWithSouthbridge(const InitramfsCatalogEntry &e, SouthbridgeKind kind);
} // namespace InitramfsCatalog

namespace InitramfsSelect {
static constexpr const char *kBootDir = "/data/linux/boot";
static constexpr const char *kUserBootDir = "/user/system/boot";
static constexpr const char *kActiveName = "initramfs.cpio.gz";
static constexpr const char *kActivePath = "/data/linux/boot/initramfs.cpio.gz";
static constexpr const char *kUserActivePath = "/user/system/boot/initramfs.cpio.gz";
static constexpr const char *kIdPath = "/data/linux/boot/ps4-initramfs-id.txt";
static constexpr const char *kUserIdPath = "/user/system/boot/ps4-initramfs-id.txt";
static constexpr const char *kMapPath = "/data/linux/boot/ps4-initramfs-by-kernel.txt";
static constexpr const char *kExtraCatalogPath = "/data/linux/boot/ps4-initramfs-catalog.txt";

/// Merge built-in catalog + extra catalog file + local `initramfs*` files.
/// Prefer options compatible with `kernelId` (still lists others after).
std::vector<InitramfsOption> ListOptions(SouthbridgeKind sb, const char *kernelId);

std::string ActiveId();
std::string MappedIdForKernel(const char *kernelId);
bool SetMappedIdForKernel(const char *kernelId, const char *initramfsId);

/// Copy `srcPath` → active boot slots + write id (+ optional kernel map).
bool Activate(const char *srcPath, const char *id, const char *kernelIdForMap);

/// HTTPS download catalog/option URL into its dest path, then Activate.
struct DownloadResult {
  bool ok = false;
  std::string error;
  int64_t bytesWritten = 0;
};
DownloadResult DownloadAndActivate(const InitramfsOption &opt, const char *kernelIdForMap);

/// App-owned initramfs identity. Launch must not trust size alone.
struct SovereigntyReport {
  bool ok = false;
  std::string requiredId;
  std::string activeId;
  std::string reason;
  int64_t bytes = -1;
};

static constexpr const char *kSovereignPath = "/data/linux/boot/ps4-initramfs-sovereign.txt";

/// Catalog/map id that matches the selected kernel + southbridge.
std::string RequiredIdFor(SouthbridgeKind sb, const char *kernelId);

/// Activate the matching on-disk initramfs, bind display/distro stamps, then verify bytes.
bool EnsureForSelection(SouthbridgeKind sb, const char *kernelId, const char *displayTok,
                        const char *distroTok, SovereigntyReport *out);

/// Gzip + /data vs named variant + kernel compatibility. /user mirror is checked
/// only when the title can open it (sandbox often cannot).
SovereigntyReport VerifyActive(SouthbridgeKind sb, const char *kernelId);
} // namespace InitramfsSelect

#endif
