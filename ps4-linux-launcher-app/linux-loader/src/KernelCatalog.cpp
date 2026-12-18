#include "KernelCatalog.h"

#include <cstring>

// Curated feeRnt / community bzImages — tagged by southbridge so the Orbis app
// only offers downloads that match DetectPlatform(). Dest always primary boot
// slot; KernelDownload mirrors to /user/system/boot/.
//
// Baikal neocine family (pick in Kernel menu; default = newest releasedYmd):
//   neocine-1.1-mts-cec  — LAN + CEC build (local Mac sync)
//   neocine-1.1-mts      — LAN via ps4_gbe (local Mac sync; proven)
//   feernt-5.4.247-neocine — stock feeRnt (HTTPS; no copper LAN)

static const KernelCatalogEntry kCatalog[] = {
    // --- Baikal neocine family (newest first in source for readability) ---
    {
        "neocine-1.1-mts-cec",
        "neocine mts-cec (LAN+CEC) *",
        "",
        "/data/linux/boot/bzImage",
        7816704,
        7000000,
        12000000,
        kKernelSbBaikal,
        true,
        20261218u,
    },
    {
        "neocine-1.1-mts",
        "neocine mts (LAN)",
        "",
        "/data/linux/boot/bzImage",
        9180160,
        8000000,
        12000000,
        kKernelSbBaikal,
        false,
        20261216u,
    },
    {
        "feernt-5.4.247-neocine",
        "feeRnt neocine stock",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__neocine-1.1/bzImage_GCC-11",
        "/data/linux/boot/bzImage",
        9872896,
        8000000,
        12000000,
        kKernelSbBaikal,
        false,
        20260311u,
    },
    {
        "feernt-5.4.247-baikal-mt76",
        "feeRnt Baikal mt76",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__baikal_mt76/bzImage",
        "/data/linux/boot/bzImage",
        9094144,
        7500000,
        12000000,
        kKernelSbBaikal,
        false,
        20250301u,
    },
    {
        "feernt-5.4.247-baikal-dfaus",
        "feeRnt Baikal dfaus",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__baikal/bzImage",
        "/data/linux/boot/bzImage",
        7775232,
        7000000,
        11000000,
        kKernelSbBaikal,
        false,
        20250201u,
    },

    // --- Aeolia / Belize ---
    {
        "feernt-6.15.4-crashnt-4.8.3",
        "feeRnt crashnt-4.8.3 *",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v6.15.4__crashnt-4.8.3/bzImage",
        "/data/linux/boot/bzImage",
        18088960,
        14000000,
        22000000,
        kKernelSbAeoliaBelize,
        true,
        20250601u,
    },
    {
        "feernt-5.15.15-obsidianx-4.0",
        "feeRnt obsidianx-4.0",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.15.15__obsidianx-4.0/bzImage_GCC-11",
        "/data/linux/boot/bzImage",
        14053152,
        11000000,
        18000000,
        kKernelSbBelize,
        false,
        20240101u,
    },
};

namespace KernelCatalog {

int Count() { return static_cast<int>(sizeof(kCatalog) / sizeof(kCatalog[0])); }

const KernelCatalogEntry &Entry(int index) {
  if (index < 0 || index >= Count()) {
    return kCatalog[0];
  }
  return kCatalog[index];
}

const KernelCatalogEntry *FindById(const char *id) {
  if (id == nullptr || id[0] == '\0') {
    return nullptr;
  }
  for (const auto &e : kCatalog) {
    if (std::strcmp(e.id, id) == 0) {
      return &e;
    }
  }
  return nullptr;
}

unsigned MaskForSouthbridge(SouthbridgeKind kind) {
  switch (kind) {
  case SouthbridgeKind::Aeolia:
    return kKernelSbAeolia;
  case SouthbridgeKind::Belize:
    return kKernelSbBelize;
  case SouthbridgeKind::Baikal:
    return kKernelSbBaikal;
  case SouthbridgeKind::Livermore:
    return kKernelSbLivermore;
  case SouthbridgeKind::Unknown:
  default:
    return kKernelSbAll;
  }
}

bool Compatible(const KernelCatalogEntry &entry, SouthbridgeKind kind) {
  if (kind == SouthbridgeKind::Unknown) {
    return true;
  }
  return (entry.southbridges & MaskForSouthbridge(kind)) != 0;
}

int CountFor(SouthbridgeKind kind) {
  int n = 0;
  for (int i = 0; i < Count(); i++) {
    if (Compatible(kCatalog[i], kind)) {
      n++;
    }
  }
  return n;
}

int AbsoluteIndexFor(SouthbridgeKind kind, int filteredIndex) {
  if (filteredIndex < 0) {
    return -1;
  }
  int seen = 0;
  for (int i = 0; i < Count(); i++) {
    if (!Compatible(kCatalog[i], kind)) {
      continue;
    }
    if (seen == filteredIndex) {
      return i;
    }
    seen++;
  }
  return -1;
}

const KernelCatalogEntry &EntryFor(SouthbridgeKind kind, int filteredIndex) {
  const int abs = AbsoluteIndexFor(kind, filteredIndex);
  return Entry(abs >= 0 ? abs : 0);
}

const char *DefaultKernelIdFor(SouthbridgeKind kind) {
  // Always prefer newest compatible (highest releasedYmd); then recommended; then first.
  const KernelCatalogEntry *best = nullptr;
  for (const auto &e : kCatalog) {
    if (!Compatible(e, kind)) {
      continue;
    }
    if (best == nullptr) {
      best = &e;
      continue;
    }
    if (e.releasedYmd > best->releasedYmd) {
      best = &e;
      continue;
    }
    if (e.releasedYmd == best->releasedYmd && e.recommended && !best->recommended) {
      best = &e;
    }
  }
  if (best != nullptr) {
    return best->id;
  }
  return kCatalog[0].id;
}

const char *DefaultKernelId() { return DefaultKernelIdFor(SouthbridgeKind::Baikal); }

} // namespace KernelCatalog
