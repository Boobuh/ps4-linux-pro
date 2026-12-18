#pragma once
// Pure host/Orbis-safe decisions for offline Arch.img grow.
// Mirrored by tools/PS4LinuxTools ArchGrowLogic.swift — keep in lockstep (doctest + XCTest).

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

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

// UI / RefreshPaths: never let a pending grow-gb or larger size SoT get downgraded
// back to current image GB (NEVER-AGAIN 2026-12-18: pick 160 → RefreshPaths kept
// archGb=150 while grow-gb=160 sat on disk invisible in the menu).
inline int DesiredArchGbFromPending(int configGb, int currentGb, int growFlagGb, int sizeSoTGb) {
  int want = configGb > 0 ? configGb : 0;
  if (growFlagGb > want) {
    want = growFlagGb;
  }
  if (sizeSoTGb > want && (currentGb <= 0 || sizeSoTGb > currentGb)) {
    want = sizeSoTGb;
  }
  if (want <= 0) {
    return configGb;
  }
  return ClampArchGb(want);
}

// Format durable grow-status body for Orbis dual-write (NEEDED when re-arming).
inline void FormatGrowStatusBody(char *out, std::size_t outLen, const char *state, int imgGb, int targetGb,
                                 const char *reason) {
  if (out == nullptr || outLen == 0) {
    return;
  }
  if (state == nullptr) {
    state = "UNKNOWN";
  }
  if (reason == nullptr) {
    reason = "";
  }
  std::snprintf(out, outLen,
                "STATE=%s\nIMG_GB=%d\nTARGET_GB=%d\nWHEN=orbis\nREASON=%s\n"
                "VERDICT: %s img=%dG target=%dG — %s\n",
                state, imgGb, targetGb, reason, state, imgGb, targetGb, reason);
}

// Size SoT GB to dual-write when clearing/arming. 0 = leave existing size SoT untouched
// (NEVER-AGAIN: WriteGrowPartitionFlag(0,0) used to Clamp(0)→50 and trash a 150G SoT).
inline int SizeSoTGbToWrite(int currentGb, int targetGb, FlagDecision d) {
  if (d.action == FlagAction::Write) {
    return d.writeGb;
  }
  if (targetGb > 0) {
    return ClampArchGb(targetGb);
  }
  if (currentGb > 0) {
    return ClampArchGb(currentGb);
  }
  return 0;
}

enum class GrowState { Unknown,
                       Done,
                       Needed,
                       Failed,
                       Running,
                       SkipAlready };

struct GrowStatusInfo {
  GrowState state = GrowState::Unknown;
  int imgGb = 0;
  int targetGb = 0;
};

inline bool GrowStateIsComplete(GrowState s) {
  return s == GrowState::Done || s == GrowState::SkipAlready;
}

inline GrowState ParseGrowStateToken(const char *tok) {
  if (tok == nullptr || tok[0] == '\0') {
    return GrowState::Unknown;
  }
  if (std::strcmp(tok, "DONE") == 0) {
    return GrowState::Done;
  }
  if (std::strcmp(tok, "SKIP_ALREADY") == 0) {
    return GrowState::SkipAlready;
  }
  if (std::strcmp(tok, "NEEDED") == 0) {
    return GrowState::Needed;
  }
  if (std::strcmp(tok, "FAILED") == 0) {
    return GrowState::Failed;
  }
  if (std::strcmp(tok, "RUNNING") == 0) {
    return GrowState::Running;
  }
  return GrowState::Unknown;
}

// Parse durable ps4-arch-grow-status body (STATE=/IMG_GB=/TARGET_GB= lines).
inline GrowStatusInfo ParseGrowStatusText(const char *text) {
  GrowStatusInfo out;
  if (text == nullptr || text[0] == '\0') {
    return out;
  }
  const char *p = text;
  while (*p != '\0') {
    const char *eol = std::strchr(p, '\n');
    const std::size_t len = eol != nullptr ? static_cast<std::size_t>(eol - p) : std::strlen(p);
    char line[128];
    if (len >= sizeof(line)) {
      p = eol != nullptr ? eol + 1 : p + len;
      continue;
    }
    std::memcpy(line, p, len);
    line[len] = '\0';
    if (len > 0 && line[len - 1] == '\r') {
      line[len - 1] = '\0';
    }
    if (std::strncmp(line, "STATE=", 6) == 0) {
      out.state = ParseGrowStateToken(line + 6);
    } else if (std::strncmp(line, "IMG_GB=", 7) == 0) {
      out.imgGb = std::atoi(line + 7);
    } else if (std::strncmp(line, "TARGET_GB=", 10) == 0) {
      out.targetGb = std::atoi(line + 10);
    }
    if (eol == nullptr) {
      break;
    }
    p = eol + 1;
  }
  return out;
}

// Combine Orbis-probed / meta GB with durable grow-status + size SoT.
// NEVER-AGAIN: Orbis often cannot stat Arch.img (sandbox) and meta still says arch_gb=100
// after a real 150G grow — UI showed 100→150 and re-armed grow-gb.
// Prefer DONE IMG_GB; else if grow-gb absent and size SoT > probe, trust size SoT.
inline int EffectiveCurrentGb(int probedGb, int statusImgGb, bool statusComplete, int sizeSoTGb,
                              bool growFlagPresent = true) {
  const int cur = probedGb > 0 ? probedGb : 0;
  if (statusComplete && statusImgGb > 0) {
    // Stale DONE after reinstall / lowered size SoT — do not trust status above SoT.
    if (sizeSoTGb > 0 && statusImgGb > sizeSoTGb) {
      return cur > 0 ? cur : sizeSoTGb;
    }
    if (statusImgGb >= cur) {
      return statusImgGb;
    }
    return cur;
  }
  // Grow finished (flag cleared) but meta/probe still stale — size SoT is actual size.
  if (!growFlagPresent && sizeSoTGb > cur) {
    return sizeSoTGb;
  }
  return cur;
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
// /data first: Orbis title sandbox often cannot open /user/system/boot (same as install meta).
constexpr const char *kOrbisSizeSoTPaths[] = {
    "/data/linux/boot/ps4-arch-size-gb",
    "/user/system/boot/ps4-arch-size-gb",
};
constexpr int kOrbisSizeSoTPathCount = 2;

// Legacy one-shot grow flag (cleared after verified grow). Still dual-written when arming.
constexpr const char *kOrbisGrowFlagPaths[] = {
    "/data/linux/boot/ps4-arch-grow-gb",
    "/user/system/boot/ps4-arch-grow-gb",
};
constexpr int kOrbisGrowFlagPathCount = 2;

// Durable grow verdict (e2fsck / online grow) — UI prefers IMG_GB when STATE=DONE.
// /data first — NEVER-AGAIN: status only on /user left Orbis UI stuck at meta arch_gb=100.
constexpr const char *kOrbisGrowStatusPaths[] = {
    "/data/linux/boot/ps4-arch-grow-status",
    "/user/system/boot/ps4-arch-grow-status",
};
constexpr int kOrbisGrowStatusPathCount = 2;

// Initramfs read order for target GB (Orbis-writable /ps4hdd/data/linux/boot/* FIRST,
// then /data and /ps4hdd/system/boot; initramfs scans all and takes max GB).
constexpr const char *kInitramfsGrowFlagPaths[] = {
    "/ps4hdd/data/linux/boot/ps4-arch-grow-gb",
    "/ps4hdd/data/linux/boot/ps4-arch-size-gb",
    "/ps4hdd/data/linux/boot/ps4-install-gb.txt",
    "/data/linux/boot/ps4-arch-grow-gb",
    "/data/linux/boot/ps4-arch-size-gb",
    "/data/linux/boot/ps4-install-gb.txt",
    "/ps4hdd/system/boot/ps4-arch-grow-gb",
    "/ps4hdd/system/boot/ps4-arch-size-gb",
    "/ps4hdd/system/boot/ps4-install-gb.txt",
};
constexpr int kInitramfsGrowFlagPathCount = 9;

} // namespace ArchGrow
