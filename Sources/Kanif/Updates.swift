import AppKit
import Sparkle
import SwiftUI

/// Kanif's updates, through Sparkle (https://sparkle-project.org). Once a day Kanif reads the list
/// of versions on its website (`SUFeedURL` in Info.plist, kanif.tools/appcast.xml). A newer version
/// never opens a window in the middle of work: it shows as a dot on the menu bar icon and an
/// "Update to …" button in the panel ("gentle reminders"). A click there opens Sparkle's window with
/// the release notes, then Install and Relaunch. Nothing installs without that click
/// (`SUAllowsAutomaticUpdates` is off). The dot and the button say one fact: a newer version is
/// known, neither installed nor skipped. Whatever check found it (the daily one or Check Now), they
/// stay until Install (Kanif relaunches as the new version) or Skip, or a check finds nothing newer.
///
/// Every update is checked against Kanif's public key (`SUPublicEDKey`): Sparkle refuses a file
/// that wasn't signed with the matching private key, kept in the keychain of the Mac that makes the
/// releases (DEVELOPMENT.md, "Updates and releases").
///
/// Only the menu bar app checks: the tool apps run the same executable but never create this.
@MainActor
final class Updates: NSObject, ObservableObject {
    /// The newer version known, neither installed nor skipped: the dot and the button.
    @Published private(set) var available: String?
    /// Last time Kanif asked the website, for the settings.
    @Published private(set) var lastCheck: Date?

    private var controller: SPUStandardUpdaterController!
    /// False for a build without a public key (build.sh says so) and for the developer aids.
    private(set) var isActive = false
    /// Called when `available` changes (the menu bar icon follows it).
    var availabilityChanged: (String?) -> Void = { _ in }

    /// Sparkle starts only in an app whose Info.plist has an address and a key: not in the bare
    /// executable of the developer aids (`.build/release/Kanif`), nor in a build made without a key.
    /// It would say what's missing in an alert at every launch.
    override init() {
        super.init()
        isActive = !DeveloperAids.enabled
            && Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
            && Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil
        controller = SPUStandardUpdaterController(startingUpdater: isActive, updaterDelegate: self, userDriverDelegate: self)
        lastCheck = controller.updater.lastUpdateCheckDate
    }

    var automaticChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    /// "Check Now" and Kanif › Check for Updates…: Sparkle answers in its own window, even when
    /// Kanif is up to date. Also brings back an update the dot announced.
    func checkNow() {
        guard isActive else { NSSound.beep(); return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    private func setAvailable(_ version: String?) {
        guard available != version else { return }
        available = version
        availabilityChanged(version)
    }
}

extension Updates: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        MainActor.assumeIsolated { lastCheck = updater.lastUpdateCheckDate }
    }

    /// Skip: Sparkle won't offer that version again, so the dot goes. Later: it stays. Install:
    /// Kanif relaunches as the new version.
    nonisolated func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                             forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState) {
        guard choice == .skip else { return }
        MainActor.assumeIsolated { setAvailable(nil) }
    }

    /// Nothing newer on the website (or only a skipped version): no dot.
    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        MainActor.assumeIsolated { setAvailable(nil) }
    }

    /// Install and Relaunch with a download or a conversion running: it stops, if so wished, and
    /// Kanif relaunches once it has cleaned up (10 s at most), as for a quit; else the update waits
    /// (it installs the next time Kanif quits).
    nonisolated func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                             untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        nonisolated(unsafe) let install = installHandler
        return MainActor.assumeIsolated {
            guard MediaQueue.anyRunning else { return false }
            guard MediaToolBase.confirmStop(what: "Install the update now?", consequence: "A download or a conversion is running. Relaunching Kanif stops it.",
                                            button: "Stop and Relaunch") else { return true }
            Task { @MainActor in
                await MediaQueue.stopAll(within: .seconds(10))
                install()
            }
            return true
        }
    }

    /// Kanif quits for real to relaunch, its windows included.
    nonisolated func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        MainActor.assumeIsolated { AppDelegate.relaunchingForUpdate() }
    }
}

extension Updates: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A scheduled check found a version: Kanif shows it its own way (no window).
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    /// Any check that found a newer version: the daily one (Kanif shows it, no window) or Check Now
    /// (Sparkle's window shows it too).
    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        MainActor.assumeIsolated { setAvailable(version) }
    }
}

// MARK: - In the panel

/// The button left of the gear while a new version waits (with the dot on the menu bar icon). A
/// click opens Sparkle's window: what's new, then Install and Relaunch.
struct UpdatePill: View {
    let version: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Update to \(version)")
                .lineLimit(1)
                .font(.system(size: KanifUI.Size.small, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, KanifUI.Space.s)
                .padding(.vertical, KanifUI.Space.xxs)
                .background(Capsule().fill(KanifUI.blueColor.opacity(hovering ? 0.85 : 1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("See what's new in Kanif \(version), then install")
    }
}
