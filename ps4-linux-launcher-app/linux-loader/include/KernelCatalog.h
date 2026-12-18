#ifndef KERNEL_CATALOG_H
#define KERNEL_CATALOG_H

#include <cstdint>

#include "PlatformDetect.h"

/// Bitmask of southbridges a catalog kernel is known to support.
enum KernelSbMask : unsigned {
  kKernelSbNone = 0u,
  kKernelSbAeolia = 1u << 0,
  kKernelSbBelize = 1u << 1,
  kKernelSbBaikal = 1u << 2,
  kKernelSbLivermore = 1u << 3,
  kKernelSbAeoliaBelize = kKernelSbAeolia | kKernelSbBelize,
  kKernelSbAll = kKernelSbAeolia | kKernelSbBelize | kKernelSbBaikal | kKernelSbLivermore,
};

struct KernelCatalogEntry {
  const char *id;
  const char *title;
  const char *url;
  const char *destPath;
  int64_t expectedBytes;
  int64_t minBytes;
  int64_t maxBytes;
  unsigned southbridges; // KernelSbMask bits
  bool recommended;      // UI hint; DefaultKernelIdFor prefers newest releasedYmd
  unsigned releasedYmd;  // YYYYMMDD — 0 unknown; app defaults to highest among compatible
};

namespace KernelCatalog {
int Count();
const KernelCatalogEntry &Entry(int index);
const KernelCatalogEntry *FindById(const char *id);

/// Map detected southbridge → catalog filter mask. Unknown → show all.
unsigned MaskForSouthbridge(SouthbridgeKind kind);

bool Compatible(const KernelCatalogEntry &entry, SouthbridgeKind kind);

/// Count / indexed access for kernels compatible with `kind` (Unknown = all).
int CountFor(SouthbridgeKind kind);
/// Returns absolute catalog index for filtered row `filteredIndex`, or -1.
int AbsoluteIndexFor(SouthbridgeKind kind, int filteredIndex);
const KernelCatalogEntry &EntryFor(SouthbridgeKind kind, int filteredIndex);

/// Recommended catalog id for this board (falls back to first compatible).
const char *DefaultKernelIdFor(SouthbridgeKind kind);
const char *DefaultKernelId();
} // namespace KernelCatalog

#endif
