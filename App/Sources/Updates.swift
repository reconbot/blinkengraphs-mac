import AppKit
import Observation
import Sparkle

/// Self-update from GitHub Releases through Sparkle (docs/adr/0005). The Panel offers an update;
/// nothing installs until the person clicks.
@MainActor @Observable
final class Updates: NSObject {
    /// An administrator's switch, set by a configuration profile (docs/adr/0006).
    static let policyKey = "DisableUpdates"
    static let prereleaseKey = "UpdatesIncludePrereleases"
    /// The appcast channel prereleases carry (`scripts/appcast.py`).
    static let prereleaseChannel = "prerelease"

    /// True when a managed profile forces updates off; the updater never starts.
    let managed: Bool
    /// The version a scheduled check found, shown in the Panel until the person acts on it.
    private(set) var available: String?

    var automaticallyChecks: Bool {
        get {
            access(keyPath: \.automaticallyChecks)
            return controller?.updater.automaticallyChecksForUpdates ?? false
        }
        set { withMutation(keyPath: \.automaticallyChecks) { controller?.updater.automaticallyChecksForUpdates = newValue } }
    }

    var includePrereleases: Bool {
        get {
            access(keyPath: \.includePrereleases)
            return UserDefaults.standard.bool(forKey: Self.prereleaseKey)
        }
        set {
            withMutation(keyPath: \.includePrereleases) { UserDefaults.standard.set(newValue, forKey: Self.prereleaseKey) }
            // Look again now, as Windows does when the prerelease choice changes (win ADR 0028).
            if newValue { controller?.updater.checkForUpdatesInBackground() }
        }
    }

    /// False for a build that can't update itself: managed, or built without the update key.
    var enabled: Bool { controller != nil }

    var canCheck: Bool { controller?.updater.canCheckForUpdates ?? false }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    /// `offline` never starts the updater: for screenshots.
    init(offline: Bool = false) {
        let defaults = UserDefaults.standard
        managed = defaults.objectIsForced(forKey: Self.policyKey) && defaults.bool(forKey: Self.policyKey)
        super.init()
        // A build without the key (a local one, or before the key existed) can't verify an update.
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !managed, !offline, !key.isEmpty else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    /// Shows Sparkle's own window: the release notes, then download, verify and relaunch.
    func check() {
        // A menu-bar app isn't active, so Sparkle's window would open behind the front app.
        NSApp.activate()
        controller?.updater.checkForUpdates()
    }
}

extension Updates: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        includePrereleases ? [Self.prereleaseChannel] : []
    }
}

// Sparkle calls its user driver on the main thread; the header doesn't say so to Swift.
extension Updates: @preconcurrency SPUStandardUserDriverDelegate {
    // A menu-bar app has no window to raise, so a scheduled find becomes a line in the Panel
    // instead of a window that may open behind others (Sparkle's "gentle reminders").
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !state.userInitiated { available = update.displayVersionString }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { available = nil }

    func standardUserDriverWillFinishUpdateSession() { available = nil }
}

enum AppVersion {
    /// The release workflow's one version (docs/adr/0005), or the project's for a local build.
    static let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
}
