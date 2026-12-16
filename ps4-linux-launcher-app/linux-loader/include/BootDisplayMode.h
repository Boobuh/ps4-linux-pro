#ifndef BOOT_DISPLAY_MODE_H
#define BOOT_DISPLAY_MODE_H

#include <string>

/// HDMI boot picture policy — keep logs and splash animation as separate products.
/// JSON still uses `verbose_boot` (true = HdmiLogs) for backward compatibility.
enum class BootDisplayMode {
  Animation, // splash / boot video owns HDMI (adjust independently)
  HdmiLogs,  // kernel+init console from t=0 (no splash)
};

namespace BootDisplay {

BootDisplayMode FromVerboseBootFlag(bool verboseBoot);
bool ToVerboseBootFlag(BootDisplayMode mode);

/// Stable id written to ps4-boot-display.txt and matched by initramfs.
const char *FileToken(BootDisplayMode mode);
/// Human label for menus / notifications.
const char *MenuLabel(BootDisplayMode mode);
/// Short status chip (hardware line).
const char *StatusChip(BootDisplayMode mode);

/// Cmdline fragment AFTER the common Baikal HDMI base (no leading space required from caller —
/// helpers return a string that already starts with a space).
std::string CmdlineSuffix(BootDisplayMode mode);

/// Common Baikal-safe base shared by both modes (no display policy here).
std::string CommonBootargsBase();

/// Full bootargs line for this mode.
std::string BuildBootargs(BootDisplayMode mode);

} // namespace BootDisplay

#endif
