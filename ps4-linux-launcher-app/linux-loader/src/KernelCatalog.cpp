#include "KernelCatalog.h"

#include <cstring>

// Curated feeRnt / community bzImages — tagged by southbridge so the Orbis app
// only offers downloads that match DetectPlatform(). Sizes from GitHub release
// assets (feeRnt/ps4-linux-12xx). Dest always primary boot slot; KernelDownload
// mirrors to /user/system/boot/.

static const KernelCatalogEntry kCatalog[] = {
    // --- Baikal (PS4 Slim/Pro Gladius path) ---
    {
        "feernt-5.4.247-neocine",
        "feeRnt 5.4.247 neocine (Baikal Pro) *",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__neocine-1.1/bzImage_GCC-11",
        "/data/linux/boot/bzImage",
        9872896,
        8000000,
        12000000,
        kKernelSbBaikal,
        true,
    },
    {
        "feernt-5.4.247-baikal-mt76",
        "feeRnt 5.4.247 Baikal MT7668 / blackscreen",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__baikal_mt76/bzImage",
        "/data/linux/boot/bzImage",
        9094144,
        7500000,
        12000000,
        kKernelSbBaikal,
        false,
    },
    {
        "feernt-5.4.247-baikal-dfaus",
        "feeRnt 5.4.247 Baikal dfaus (blackscreen)",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.4.247__baikal/bzImage",
        "/data/linux/boot/bzImage",
        7775232,
        7000000,
        11000000,
        kKernelSbBaikal,
        false,
    },

    // --- Aeolia / Belize ---
    {
        "feernt-6.15.4-crashnt-4.8.3",
        "feeRnt 6.15.4 crashnt-4.8.3 (Aeolia/Belize) *",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v6.15.4__crashnt-4.8.3/bzImage",
        "/data/linux/boot/bzImage",
        18088960,
        14000000,
        22000000,
        kKernelSbAeoliaBelize,
        true,
    },
    {
        "feernt-5.15.15-obsidianx-4.0",
        "feeRnt 5.15.15 obsidianx-4.0 (Belize)",
        "https://github.com/feeRnt/ps4-linux-12xx/releases/download/v5.15.15__obsidianx-4.0/bzImage_GCC-11",
        "/data/linux/boot/bzImage",
        14053152,
        11000000,
        18000000,
        kKernelSbBelize,
        false,
    },

    // --- Legacy fallback (any board; not recommended) ---
    {
        "fluffy-5.4.170-ps4",
        "Fluffy 5.4.170-ps4 (legacy)",
        "https://github.com/iscsi-osx/ps4linux/releases/download/5.4.170-ps4/bzImage",
        "/data/linux/boot/bzImage",
        0,
        7500000,
        16000000,
        kKernelSbAll,
        false,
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
  // Prefer recommended for this board.
  for (const auto &e : kCatalog) {
    if (Compatible(e, kind) && e.recommended) {
      return e.id;
    }
  }
  for (const auto &e : kCatalog) {
    if (Compatible(e, kind)) {
      return e.id;
    }
  }
  return kCatalog[0].id;
}

const char *DefaultKernelId() { return DefaultKernelIdFor(SouthbridgeKind::Baikal); }

} // namespace KernelCatalog
