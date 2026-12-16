#ifndef KERNEL_DETECT_H
#define KERNEL_DETECT_H

#include <cstdint>
#include <string>

struct DetectedKernel {
  std::string id;       // catalog id when known (e.g. feernt-5.4.247-neocine)
  std::string version;  // e.g. 5.4.247-neocine-1.1
  std::string name;     // short display name (e.g. feeRnt neocine)
  std::string title;    // full catalog title when known
  int64_t bytes = -1;
  bool present = false;

  /// One line for menus: "feeRnt 5.4.247-neocine-1.1" or "5.4.x…" or "missing"
  std::string MenuLabel() const;
};

namespace KernelDetect {
/// Autodetect from /data/linux/boot/bzImage (+ optional ps4-kernel-id.txt).
DetectedKernel Detect(const char *bzImagePath = nullptr, const char *kernelIdPath = nullptr);

/// Scan raw bzImage bytes/file for embedded UTS release (e.g. 5.4.247-neocine-1.1).
std::string ScanVersionInFile(const char *path);
} // namespace KernelDetect

#endif
