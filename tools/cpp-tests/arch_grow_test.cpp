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
  CHECK(ArchGrow::kOrbisGrowStatusPathCount == 2);
  CHECK(ArchGrow::kInitramfsGrowFlagPathCount == 6);
  CHECK(std::string(ArchGrow::kOrbisSizeSoTPaths[0]) == "/data/linux/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kOrbisSizeSoTPaths[1]) == "/user/system/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kOrbisGrowFlagPaths[0]) == "/data/linux/boot/ps4-arch-grow-gb");
  CHECK(std::string(ArchGrow::kOrbisGrowFlagPaths[1]) == "/user/system/boot/ps4-arch-grow-gb");
  CHECK(std::string(ArchGrow::kOrbisGrowStatusPaths[0]) == "/data/linux/boot/ps4-arch-grow-status");
  CHECK(std::string(ArchGrow::kInitramfsGrowFlagPaths[0]) == "/ps4hdd/system/boot/ps4-arch-size-gb");
  CHECK(std::string(ArchGrow::kInitramfsGrowFlagPaths[2]) == "/ps4hdd/system/boot/ps4-install-gb.txt");
}

TEST_CASE("SizeSoTGbToWrite leaves SoT alone on 0,0 clear") {
  auto d = ArchGrow::GrowFlagAction(0, 0);
  CHECK(d.action == ArchGrow::FlagAction::Unlink);
  CHECK(ArchGrow::SizeSoTGbToWrite(0, 0, d) == 0);
  CHECK(ArchGrow::SizeSoTGbToWrite(150, 150, ArchGrow::GrowFlagAction(150, 150)) == 150);
  CHECK(ArchGrow::SizeSoTGbToWrite(100, 150, ArchGrow::GrowFlagAction(100, 150)) == 150);
}

TEST_CASE("ParseGrowStatusText DONE 150") {
  const char *body =
      "STATE=DONE\n"
      "IMG_GB=150\n"
      "TARGET_GB=150\n"
      "WHEN=now\n"
      "REASON=ok\n"
      "VERDICT: DONE img=150G target=150G — ok\n";
  auto st = ArchGrow::ParseGrowStatusText(body);
  CHECK(st.state == ArchGrow::GrowState::Done);
  CHECK(st.imgGb == 150);
  CHECK(st.targetGb == 150);
  CHECK(ArchGrow::GrowStateIsComplete(st.state));
}

TEST_CASE("EffectiveCurrentGb trusts DONE over Orbis sparse under-report") {
  // Probed 100, DONE 150, size SoT 150 → 150 (do not re-arm grow)
  CHECK(ArchGrow::EffectiveCurrentGb(100, 150, true, 150) == 150);
  CHECK_FALSE(ArchGrow::ShouldArmGrow(150, 150));
  // Stale DONE after reinstall / lowered SoT → keep probe
  CHECK(ArchGrow::EffectiveCurrentGb(100, 150, true, 100) == 100);
  // No status + grow-gb still armed → probe (do not pretend we finished)
  CHECK(ArchGrow::EffectiveCurrentGb(100, 0, false, 150, true) == 100);
  // No status + grow-gb cleared + size SoT 150 → trust SoT (meta stuck at 100)
  CHECK(ArchGrow::EffectiveCurrentGb(100, 0, false, 150, false) == 150);
  // Mid grow: DONE previous 150, SoT 200, probe 150 → 150
  CHECK(ArchGrow::EffectiveCurrentGb(150, 150, true, 200) == 150);
  CHECK(ArchGrow::ShouldArmGrow(150, 200));
}
