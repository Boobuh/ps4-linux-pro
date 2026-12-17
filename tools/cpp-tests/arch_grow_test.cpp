// Host-side C++ unit tests for ArchGrowLogic.h (doctest).
#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "third_party/doctest.h"

#include <cstdint>
#include <string>

#include "ArchGrowLogic.h"

TEST_CASE("ClampArchGb min/max/default band") {
  CHECK(ArchGrow::ClampArchGb(10) == 50);
  CHECK(ArchGrow::ClampArchGb(50) == 50);
  CHECK(ArchGrow::ClampArchGb(100) == 100);
  CHECK(ArchGrow::ClampArchGb(150) == 150);
  CHECK(ArchGrow::ClampArchGb(999) == 512);
}

TEST_CASE("GrowFlagAction arms 100->150") {
  auto d = ArchGrow::GrowFlagAction(100, 150);
  CHECK(d.action == ArchGrow::FlagAction::Write);
  CHECK(d.writeGb == 150);
  CHECK(ArchGrow::ShouldArmGrow(100, 150));
}

TEST_CASE("GrowFlagAction unlinks when not increasing") {
  CHECK(ArchGrow::GrowFlagAction(150, 150).action == ArchGrow::FlagAction::Unlink);
  CHECK(ArchGrow::GrowFlagAction(150, 100).action == ArchGrow::FlagAction::Unlink);
  CHECK(ArchGrow::GrowFlagAction(0, 150).action == ArchGrow::FlagAction::Unlink);
  CHECK_FALSE(ArchGrow::ShouldArmGrow(100, 100));
}

TEST_CASE("GrowFlagAction clamps target before compare") {
  auto hi = ArchGrow::GrowFlagAction(100, 999);
  CHECK(hi.action == ArchGrow::FlagAction::Write);
  CHECK(hi.writeGb == 512);
  CHECK(ArchGrow::GrowFlagAction(100, 10).action == ArchGrow::FlagAction::Unlink);
}

TEST_CASE("AddMb and free-space headroom for 100->150") {
  const std::int64_t cur = ArchGrow::BytesForGb(100);
  const int add = ArchGrow::AddMb(cur, 150);
  CHECK(add == 51200);
  CHECK(ArchGrow::NeedsExtend(cur, 150));
  CHECK_FALSE(ArchGrow::NeedsExtend(cur, 100));
  CHECK(ArchGrow::HasEnoughFreeSpace(127499, add));
  CHECK_FALSE(ArchGrow::HasEnoughFreeSpace(50000, add));
}

TEST_CASE("UFS extend seek is last byte") {
  const std::int64_t seek = ArchGrow::UfsExtendSeekOffset(150);
  CHECK(seek == ArchGrow::BytesForGb(150) - 1);
  CHECK(seek > 0);
}

TEST_CASE("Watchdog and image size") {
  CHECK(ArchGrow::ImageSizeGb(ArchGrow::BytesForGb(100)) == 100);
  CHECK(ArchGrow::RecommendedWatchdogSec(false) == 300);
  CHECK(ArchGrow::RecommendedWatchdogSec(true) == 900);
  CHECK(ArchGrow::OldBlocks(ArchGrow::BytesForGb(100)) == 26214400);
}

TEST_CASE("Dual flag path tables") {
  CHECK(ArchGrow::kOrbisSizeSoTPathCount == 2);
  CHECK(ArchGrow::kOrbisGrowFlagPathCount == 2);
  CHECK(ArchGrow::kInitramfsGrowFlagPathCount == 6);
  CHECK(std::string(ArchGrow::kOrbisSizeSoTPaths[0]) == "/user/system/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kOrbisSizeSoTPaths[1]) == "/data/linux/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kOrbisGrowFlagPaths[0]) == "/user/system/boot/ps4-arch-grow-gb");
  CHECK(std::string(ArchGrow::kOrbisGrowFlagPaths[1]) == "/data/linux/boot/ps4-arch-grow-gb");
  CHECK(std::string(ArchGrow::kInitramfsGrowFlagPaths[0]) == "/ps4hdd/system/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kInitramfsGrowFlagPaths[2]) == "/ps4hdd/system/boot/ps4-install-gb.txt");
}
