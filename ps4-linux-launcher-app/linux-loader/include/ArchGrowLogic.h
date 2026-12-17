#pragma once
// Pure host/Orbis-safe decisions for offline Arch.img grow.
// Mirrored by tools/PS4LinuxTools ArchGrowLogic.swift — keep in lockstep (doctest + XCTest).

#include <cstdint>

namespace ArchGrow {

constexpr int kArchGbMin = 50;
constexpr int kArchGbDefault = 100;
constexpr int kArchGbMax = 512;
constexpr int kFreeSpaceHeadroomMb = 10 * 1024;
constexpr int kWatchdogSecDefault = 300;
constexpr int kWatchdogSecWhenGrowArmed = 900;

inline int ClampArchGb(int gb) {
  if (gb < kArchGbMin) {
    return kArchGbMin;
  }
  if (gb > kArchGbMax) {
    return kArchGbMax;
  }
  return gb;
}

enum class FlagAction { Unlink,
                        Write };

struct FlagDecision {
  FlagAction action;
  int writeGb; // valid when action == Write
};

inline FlagDecision GrowFlagAction(int currentGb, int targetGb) {
  if (currentGb <= 0 || targetGb <= currentGb) {
    return {FlagAction::Unlink, 0};
  }
  const int clamped = ClampArchGb(targetGb);
  if (clamped <= currentGb) {
    return {FlagAction::Unlink, 0};
  }
  return {FlagAction::Write, clamped};
}

inline bool ShouldArmGrow(int currentGb, int targetGb) {
  return GrowFlagAction(currentGb, targetGb).action == FlagAction::Write;
}

inline std::int64_t BytesForGb(int gb) {
  return static_cast<std::int64_t>(gb) * 1024LL * 1024LL * 1024LL;
}

inline int ImageSizeGb(std::int64_t bytes) {
  if (bytes <= 0) {
    return 0;
  }
  return static_cast<int>(bytes / (1024LL * 1024LL * 1024LL));
}

inline int AddMb(std::int64_t currentBytes, int targetGb) {
  const int curMb = static_cast<int>(currentBytes / (1024LL * 1024LL));
  const int targetMb = targetGb * 1024;
  return targetMb - curMb;
}

inline bool NeedsExtend(std::int64_t currentBytes, int targetGb) {
  return AddMb(currentBytes, targetGb) > 0;
}

inline bool HasEnoughFreeSpace(int availMb, int addMb, int headroomMb = kFreeSpaceHeadroomMb) {
  return availMb >= (addMb + headroomMb);
}

// UFS-safe one-byte-at-EOF seek — never dd count=0.
inline std::int64_t UfsExtendSeekOffset(int targetGb) {
  const std::int64_t bytes = BytesForGb(targetGb);
  return bytes > 0 ? bytes - 1 : 0;
}

inline int RecommendedWatchdogSec(bool growArmed) {
  return growArmed ? kWatchdogSecWhenGrowArmed : kWatchdogSecDefault;
}

inline int OldBlocks(std::int64_t bytes, int blockSize = 4096) {
  if (blockSize <= 0 || bytes <= 0) {
    return 0;
  }
  return static_cast<int>(bytes / blockSize);
}

// Size SoT (desired GB) — NEVER unlink on grow success. Written every Boot.
constexpr const char *kOrbisSizeSoTPaths[] = {
    "/user/system/boot/ps4-arch-size-gb",
    "/data/linux/boot/ps4-arch-size-gb",
};
constexpr int kOrbisSizeSoTPathCount = 2;

// Legacy one-shot grow flag (cleared after verified grow). Still dual-written when arming.
constexpr const char *kOrbisGrowFlagPaths[] = {
    "/user/system/boot/ps4-arch-grow-gb",
    "/data/linux/boot/ps4-arch-grow-gb",
};
constexpr int kOrbisGrowFlagPathCount = 2;

// Initramfs read order for target GB (size SoT first, then install-gb, then grow-gb).
constexpr const char *kInitramfsGrowFlagPaths[] = {
    "/ps4hdd/system/boot/ps4-arch-size-gb",
    "/data/linux/boot/ps4-arch-size-gb",
    "/ps4hdd/system/boot/ps4-install-gb.txt",
    "/data/linux/boot/ps4-install-gb.txt",
    "/ps4hdd/system/boot/ps4-arch-grow-gb",
    "/data/linux/boot/ps4-arch-grow-gb",
};
constexpr int kInitramfsGrowFlagPathCount = 6;

} // namespace ArchGrow
