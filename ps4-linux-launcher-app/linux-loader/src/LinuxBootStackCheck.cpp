#include "LinuxBootStackCheck.h"

#include <unistd.h>

#include <cstdio>

#include "KernelCatalog.h"
#include "KernelDetect.h"
#include "Utility.h"

namespace {

static constexpr int64_t kKernelMinBytes = 8'000'000;
static constexpr int64_t kInitramfsMinBytes = 3'000'000;

static bool fileStat(const char *path, int64_t *outBytes) {
  if (path == nullptr) {
    return false;
  }
  const int64_t bytes = Utility::FileSizeBytes(path);
  if (bytes < 0) {
    return false;
  }
  if (outBytes != nullptr) {
    *outBytes = bytes;
  }
  return true;
}

static bool kernelBytesValid(int64_t bytes) {
  // Catalog first — curated entries may be under the generic 8 MiB floor
  // (e.g. neocine-1.1-mts-cec ≈ 7.8 MiB). Rejecting before catalog made the
  // app show "Kernel bad size — re-download" with nothing to download (empty URL).
  for (int i = 0; i < KernelCatalog::Count(); i++) {
    const KernelCatalogEntry &e = KernelCatalog::Entry(i);
    if (e.expectedBytes > 0 && bytes == e.expectedBytes) {
      return true;
    }
    if (e.minBytes > 0 && e.maxBytes > 0 && bytes >= e.minBytes && bytes <= e.maxBytes) {
      return true;
    }
  }
  if (bytes < kKernelMinBytes) {
    return false;
  }
  // 6.x Aeolia/Belize feeRnt images are ~18 MB.
  return bytes <= 22'000'000;
}

} // namespace

BootStackStatus InspectBootStack() {
  BootStackStatus s;
  s.kernelPresent = fileStat(BootStackStatus::kBzImagePath, &s.kernelBytes);
  s.kernelSizeOk = s.kernelPresent && kernelBytesValid(s.kernelBytes);
  s.initramfsPresent = fileStat(BootStackStatus::kInitramfsPath, &s.initramfsBytes);
  s.initramfsSizeOk = s.initramfsPresent && s.initramfsBytes >= kInitramfsMinBytes;

  if (s.kernelPresent) {
    const DetectedKernel det = KernelDetect::Detect(BootStackStatus::kBzImagePath, BootStackStatus::kKernelIdPath);
    s.kernelId = det.id;
    s.kernelVersion = det.version;
    s.kernelName = det.name;
    s.kernelLabel = det.MenuLabel();
  }
  return s;
}

std::string BootStackStatus::StatusLine() const {
  char buf[288];
  if (ReadyForLaunch()) {
    if (!kernelLabel.empty() && kernelLabel != "missing") {
      std::snprintf(buf, sizeof(buf), "Boot stack OK — %s (%lld B), initramfs %lld B", kernelLabel.c_str(),
                    static_cast<long long>(kernelBytes), static_cast<long long>(initramfsBytes));
    } else if (!kernelId.empty()) {
      std::snprintf(buf, sizeof(buf), "Boot stack OK — kernel %lld B (%s), initramfs %lld B", static_cast<long long>(kernelBytes),
                    kernelId.c_str(), static_cast<long long>(initramfsBytes));
    } else {
      std::snprintf(buf, sizeof(buf), "Boot stack OK — bzImage %lld B, initramfs %lld B", static_cast<long long>(kernelBytes),
                    static_cast<long long>(initramfsBytes));
    }
    return buf;
  }
  if (!kernelPresent) {
    return "Kernel missing — Download kernel menu or Mac sync → /data/linux/boot/bzImage";
  }
  if (!kernelSizeOk) {
    std::snprintf(buf, sizeof(buf), "Kernel bad size %lld B — re-download bzImage", static_cast<long long>(kernelBytes));
    return buf;
  }
  if (!initramfsPresent) {
    return "initramfs missing — Mac sync → /data/linux/boot/initramfs.cpio.gz";
  }
  if (!initramfsSizeOk) {
    std::snprintf(buf, sizeof(buf), "initramfs too small (%lld B) — re-run Mac sync", static_cast<long long>(initramfsBytes));
    return buf;
  }
  return "Boot stack incomplete";
}

std::string BootStackStatus::LaunchBlockReason() const {
  if (ReadyForLaunch()) {
    return {};
  }
  return StatusLine();
}