import Foundation
import IOKit.pwr_mgt

@MainActor
enum SystemTools {
    private static var awakeAssertion: IOPMAssertionID = 0

    /// Keeps the Mac awake while on, and its display unless it may sleep. Returns the new state.
    /// Asked again while on, it takes the new kind before letting go of the old one.
    static func setKeepAwake(_ on: Bool, displaySleeps: Bool = false) -> Bool {
        let before = awakeAssertion
        defer { if on, before != 0, awakeAssertion != before { IOPMAssertionRelease(before) } }
        if on {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(
                (displaySleeps ? kIOPMAssertionTypePreventUserIdleSystemSleep : kIOPMAssertionTypePreventUserIdleDisplaySleep) as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Stay Awake (Kanif)" as CFString,
                &id
            )
            guard result == kIOReturnSuccess else { return before != 0 }
            awakeAssertion = id
            return true
        }
        if awakeAssertion != 0 {
            IOPMAssertionRelease(awakeAssertion)
            awakeAssertion = 0
        }
        return false
    }

    static func hiddenFilesVisible() async -> Bool {
        let result = await Shell.run("/usr/bin/defaults", ["read", "com.apple.finder", "AppleShowAllFiles"])
        let value = result.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["1", "true", "yes"].contains(value)
    }

    /// Returns the new state (unchanged if the setting could not be written).
    static func setHiddenFiles(_ visible: Bool) async -> Bool {
        let write = await Shell.run("/usr/bin/defaults", ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", visible ? "true" : "false"])
        guard write.status == 0 else { return !visible }
        await Shell.run("/usr/bin/killall", ["Finder"]) // the Finder reopens with the new setting
        return visible
    }

    static func sleepDisplay() async {
        await Shell.run("/usr/bin/pmset", ["displaysleepnow"])
    }
}
