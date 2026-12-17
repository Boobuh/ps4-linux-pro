#include "BootDisplayMode.h"

namespace BootDisplay {

BootDisplayMode FromVerboseBootFlag(bool verboseBoot) {
  return verboseBoot ? BootDisplayMode::HdmiLogs : BootDisplayMode::Animation;
}

bool ToVerboseBootFlag(BootDisplayMode mode) { return mode == BootDisplayMode::HdmiLogs; }

const char *FileToken(BootDisplayMode mode) {
  switch (mode) {
  case BootDisplayMode::HdmiLogs:
    return "logs";
  case BootDisplayMode::Animation:
  default:
    return "animation";
  }
}

const char *MenuLabel(BootDisplayMode mode) {
  switch (mode) {
  case BootDisplayMode::HdmiLogs:
    return "Boot logs (from start)";
  case BootDisplayMode::Animation:
  default:
    return "Boot animation";
  }
}

const char *StatusChip(BootDisplayMode mode) {
  switch (mode) {
  case BootDisplayMode::HdmiLogs:
    return "boot: logs from start";
  case BootDisplayMode::Animation:
  default:
    return "boot animation";
  }
}

std::string CommonBootargsBase() {
  // Shared Baikal HDMI-safe kernel args only — NO display policy (quiet/fbcon/loglevel).
  // libata.force=noncq: prevents SATA NCQ WRITE FPDMA QUEUED timeouts dropping sda offline under heavy writes.
  return "panic=0 console=tty0 consoleblank=0 net.ifnames=0 rdinit=/init enforcing=0 "
         "acpi=noirq clocksource=tsc amdgpu.dpm=0 libata.force=noncq "
         "video=HDMI-A-1:1920x1080@60";
}

std::string CmdlineSuffix(BootDisplayMode mode) {
  switch (mode) {
  case BootDisplayMode::HdmiLogs:
    // Own file: logs policy. Ring buffer from t=0 (loglevel=6); HDMI paint waits for
    // amdgpu fbcon then ps4-boot-log.sh start-logs replays dmesg (Baikal ~11s blind).
    // Do not share anim quiet/defer knobs. scrollback keeps lines after paint.
    return " ps4_bootdisp=logs vt.global_cursor_default=1 loglevel=6 fbcon=scrollback:1024k";
  case BootDisplayMode::Animation:
  default:
    // Own file: animation policy — splash owns HDMI. Tune fps/frames elsewhere.
    return " ps4_bootdisp=anim fbcon=defer vt.global_cursor_default=0 quiet loglevel=0";
  }
}

std::string BuildBootargs(BootDisplayMode mode) { return CommonBootargsBase() + CmdlineSuffix(mode); }

} // namespace BootDisplay
