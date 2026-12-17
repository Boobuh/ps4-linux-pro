import Foundation

/// Mirrors `LinuxLoaderView` main menu mapping (redesign: Advanced submenu).
public enum LinuxMainMenuAction: Equatable {
    case primaryLaunch
    case newInstallWipe
    case distro
    case installMode
    case bootSlot
    case installGb
    case vram
    case advanced
}

public enum LinuxMenuLogic {
    /// Ready: Boot, Install/replace, Distro, [Boot slot], Grow/Size, RAM, Advanced
    /// Fresh: Install, Distro, Mode, Size, RAM, Advanced
    public static func mainMenuCount(installReady: Bool, hasBothSlots: Bool = false) -> Int {
        if installReady {
            return hasBothSlots ? 7 : 6
        }
        return 6
    }

    public static func action(
        installReady: Bool,
        index: Int,
        hasBothSlots: Bool = false
    ) -> LinuxMainMenuAction? {
        let count = mainMenuCount(installReady: installReady, hasBothSlots: hasBothSlots)
        guard index >= 0, index < count else { return nil }
        if installReady {
            var i = 0
            if index == i { return .primaryLaunch }
            i += 1
            if index == i { return .newInstallWipe }
            i += 1
            if index == i { return .distro }
            i += 1
            if hasBothSlots {
                if index == i { return .bootSlot }
                i += 1
            }
            if index == i { return .installGb }
            i += 1
            if index == i { return .vram }
            return .advanced
        }
        switch index {
        case 0: return .primaryLaunch
        case 1: return .distro
        case 2: return .installMode
        case 3: return .installGb
        case 4: return .vram
        default: return .advanced
        }
    }

    public static func advancedMenuCount(installReady: Bool) -> Int {
        installReady ? 5 : 4
    }

    public static func primaryMenuTitle(level: LinuxInstallLevel) -> String {
        switch level {
        case .ready:
            return "Boot Linux"
        case .partial:
            return "Setup new install (fix partial)"
        case .none:
            return "Install Linux on HDD"
        }
    }

    public static func primaryLaunchWipesArch(level: LinuxInstallLevel) -> Bool {
        level == .partial
    }

    public static func archPresetGigabytes() -> [Int] {
        [50, 75, 100, 125, 150, 200]
    }

    public static func vramMegabytesOptions() -> [Int] {
        LinuxBootConfigLogic.allowedVramMb
    }
}
