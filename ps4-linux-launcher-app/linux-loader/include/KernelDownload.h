#ifndef KERNEL_DOWNLOAD_H
#define KERNEL_DOWNLOAD_H

#include <cstdint>
#include <string>
#include <vector>

#include "KernelCatalog.h"
#include "PlatformDetect.h"

struct KernelDownloadResult {
  bool ok = false;
  std::string error;
  int64_t bytesWritten = 0;
};

struct KernelOption {
  std::string id;
  std::string title;
  std::string path; // named copy under /data/linux/boot (or active bzImage)
  std::string url;
  int64_t bytes = -1;
  int64_t minBytes = 0;
  int64_t maxBytes = 0;
  int64_t expectedBytes = 0;
  bool isActive = false;
  bool onDisk = false;
  bool canDownload = false;
  bool recommended = false;
  unsigned releasedYmd = 0; // YYYYMMDD — list/default newest first
};

namespace KernelDownload {
static constexpr const char *kBootDir = "/data/linux/boot";
static constexpr const char *kUserBootDir = "/user/system/boot";
static constexpr const char *kActivePath = "/data/linux/boot/bzImage";
static constexpr const char *kUserActivePath = "/user/system/boot/bzImage";
static constexpr const char *kIdPath = "/data/linux/boot/ps4-kernel-id.txt";
static constexpr const char *kUserIdPath = "/user/system/boot/ps4-kernel-id.txt";
static constexpr const char *kExtraCatalogPath = "/data/linux/boot/ps4-kernel-catalog.txt";

/// Built-in catalog + extra catalog file + local `bzImage*` files for this southbridge.
std::vector<KernelOption> ListOptions(SouthbridgeKind sb);

std::string ActiveId();

/// Copy named/local path → active bzImage (both boot slots) + write id.
bool Activate(const char *srcPath, const char *id);

/// HTTPS download into option path, then Activate.
KernelDownloadResult DownloadAndActivate(const KernelOption &opt);

/// Legacy: download catalog entry (named cache + activate).
KernelDownloadResult DownloadEntry(const KernelCatalogEntry &entry);
} // namespace KernelDownload

#endif
