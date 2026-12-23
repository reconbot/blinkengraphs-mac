import AppKit
import Observation
import Releases
import Sparkle

/// Finds a newer release on GitHub and offers it in the Panel with its change log (docs/adr/0015).
/// Sparkle installs it (docs/adr/0005), or the release's page opens where this build can't update
/// itself; nothing installs until the person clicks.
@MainActor @Observable
final class Updates: NSObject {
    /// An administrator's switch, set by a configuration profile (docs/adr/0006).
    static let policyKey = "DisableUpdates"
    static let prereleaseKey = "UpdatesIncludePrereleases"
    /// The appcast channel prereleases carry (`scripts/appcast.py`).
    static let prereleaseChannel = "prerelease"

    /// Sparkle's own key, so a build with the updater and one without share the setting.
    static let automaticKey = "SUEnableAutomaticChecks"

    enum Status: Equatable {
        case idle, checking, newest
        case failed(String)
    }

    /// True when a managed profile forces updates off: no check, no offer.
    let managed: Bool
    /// The newest release after this one; a failed check keeps the last one found.
    private(set) var offer: Offer?
    private(set) var status = Status.idle
    private(set) var lastChecked: Date?

    var automaticallyChecks: Bool {
        get {
            access(keyPath: \.automaticallyChecks)
            return UserDefaults.standard.object(forKey: Self.automaticKey) as? Bool ?? true
        }
        set {
            withMutation(keyPath: \.automaticallyChecks) {
                UserDefaults.standard.set(newValue, forKey: Self.automaticKey)
                controller?.updater.automaticallyChecksForUpdates = newValue
            }
            if newValue { check() }
        }
    }

    var includePrereleases: Bool {
        get {
            access(keyPath: \.includePrereleases)
            return UserDefaults.standard.bool(forKey: Self.prereleaseKey)
        }
        set {
            withMutation(keyPath: \.includePrereleases) { UserDefaults.standard.set(newValue, forKey: Self.prereleaseKey) }
            // Look again now, as Windows does when the prerelease choice changes (win ADR 0028).
            check()
        }
    }

    /// False for a build that can't update itself: managed, or built without the update key.
    var installs: Bool { controller != nil }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?

    /// `offline` never checks, and shows `offer` and `status` as they are: for screenshots.
    init(offline: Bool = false, offer: Offer? = nil, status: Status = .idle) {
        let defaults = UserDefaults.standard
        managed = defaults.objectIsForced(forKey: Self.policyKey) && defaults.bool(forKey: Self.policyKey)
        super.init()
        self.offer = offer
        self.status = status
        guard !managed, !offline else { return }
        // A build without the key (a local one, or before the key existed) can't verify an update.
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        if !key.isEmpty {
            controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        }
        Task { await checkDaily() }
    }

    /// At launch, then a day after the last check, or an hour after a failed one, such as at login
    /// before the network is up.
    private func checkDaily() async {
        while true {
            let every: TimeInterval = if case .failed = status { 3600 } else { 86_400 }
            // `abs`: a clock set back must not put the next check off.
            let due = lastChecked.map { abs($0.timeIntervalSinceNow) >= every } ?? true
            if automaticallyChecks, due { await look() }
            try? await Task.sleep(for: .seconds(600))
        }
    }

    /// Asks GitHub for the newest release now, and offers it.
    func check() {
        Task { await look() }
    }

    private func look() async {
        guard !managed, status != .checking else { return }
        status = .checking
        while true {
            let prereleases = includePrereleases
            let result = await Self.newest(prereleases: prereleases)
            // The choice changed while GitHub was answering.
            guard prereleases == includePrereleases else { continue }
            lastChecked = Date()
            switch result {
            case .success(let found):
                offer = found
                status = found == nil ? .newest : .idle
            case .failure(let error):
                status = .failed(error.localizedDescription)
            }
            return
        }
    }

    private static func newest(prereleases: Bool) async -> Result<Offer?, any Error> {
        do {
            var request = URLRequest(url: Offer.list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Refused(status: http.statusCode) }
            return .success(try Offer.pick(data, current: AppVersion.display, prereleases: prereleases))
        } catch {
            return .failure(error)
        }
    }

    private struct Refused: LocalizedError {
        let status: Int
        var errorDescription: String? { "GitHub answered \(status)" }
    }

    /// Sparkle's own window, which downloads, verifies and relaunches; without the updater, the
    /// release's page.
    func install() {
        guard let controller else {
            openPage()
            return
        }
        // A menu-bar app isn't active, so Sparkle's window would open behind the front app.
        NSApp.activate()
        controller.updater.checkForUpdates()
    }

    func openPage() {
        if let page = offer?.page { NSWorkspace.shared.open(page) }
    }
}

extension Updates: SPUUpdaterDelegate {
    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        includePrereleases ? [Self.prereleaseChannel] : []
    }
}

// Sparkle calls its user driver on the main thread; the header doesn't say so to Swift.
extension Updates: @preconcurrency SPUStandardUserDriverDelegate {
    // A menu-bar app has no window to raise, and the Panel already offers what its own check found,
    // so Sparkle's scheduled find opens nothing (Sparkle's "gentle reminders").
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }
}

enum AppVersion {
    /// The release workflow's one version (docs/adr/0005), or the project's for a local build.
    static let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
}
