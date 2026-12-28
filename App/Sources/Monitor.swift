import AppKit
import BlinkengraphsCore
import BlinkengraphsNet
import Foundation
import MacMetrics
import Network
import Observation

/// Reads the local Metrics every Diagnostics `interval_ms` into the kit's `ProbeEngine`, which
/// also sends the network Probes, keeps History on disk and settles the Verdict (docs/adr/0008,
/// 0011).
@MainActor @Observable
final class Monitor {
    /// After a wake or a return, the Pause lasts this much longer, so Probes sent before the
    /// network is usable aren't counted (spec rules/history.md, "Pauses"); the spec vectors' 2 s.
    static let resumeSettle = 2.0

    /// Sends the network Probes and holds History, Episodes and the settled Verdict.
    let engine: ProbeEngine
    /// What the Meters draw; the menu bar redraws when it changes.
    private(set) var meters = Meters()
    private var reading: Reading?
    private var followedAdapter: String?
    private var followedKind: String?
    private var addresses: [String] = []
    /// The Process Snapshot, read only while the Panel is open (win ADR 0003).
    private var processes: [ProcessRow] = []
    var panelOpen = false {
        didSet {
            if !panelOpen {
                processes = []
                lastProcesses = nil
            }
        }
    }

    private let defaults = SpecResources.defaults
    /// The last route reported, applied again when measuring resumes.
    @ObservationIgnored private var route: PathState?
    /// The last Link reported per kind of adapter, applied again with the route.
    @ObservationIgnored private var links: [LinkKind: LinkPath] = [:]
    @ObservationIgnored private var measuring = false
    private let counters = SystemCounters()
    private let snapshot = ProcessSnapshot()
    @ObservationIgnored private var lastProcesses: (at: Double, rows: [ProcessCounters])?
    @ObservationIgnored private var last: Counters?
    @ObservationIgnored private var timer: Timer?
    private let pathMonitor = NWPathMonitor()
    private let linkWatcher = LinkWatcher(kinds: LinkWatcher.kinds)
    /// Diagnostics' `via` as the engine runs it.
    @ObservationIgnored private var via = AppSettings.via
    /// The busiest network rates seen: the Network Meter's full height and the Verdict's upload_peak_bps.
    @ObservationIgnored private var peakDown = 0.0
    @ObservationIgnored private var peakUp = 0.0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        engine = ProbeEngine(
            defaults: SpecResources.defaults, config: AppSettings.probeConfig,
            store: HistoryStore(directory: Monitor.historyDirectory), resumeSettle: Self.resumeSettle,
            supports: SpecResources.supports)
        // The Followed Adapter alone is measured (docs/adr/0011).
        engine.measuresLink = { _ in false }
    }

    func start() {
        // The first start loads History; a launch at sign-in is a wake (spec rules/history.md).
        resume(Self.launchedAtLogin ? .wake : .other)
        // The Followed Adapter is the one carrying the default route; the OS lists it first.
        pathMonitor.pathUpdateHandler = { [weak self] update in
            let state = PathState(update)
            Task { @MainActor in self?.apply(state) }
        }
        pathMonitor.start(queue: .main)
        linkWatcher.start { [weak self] kind, link in
            Task { @MainActor in
                guard let self else { return }
                self.links[kind] = link
                self.engine.apply(kind, link)
                self.showFollowed()
            }
        }
        observePauses()
        let interval = Double(defaults.diagnostics.intervalMs) / 1000
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
    }

    /// Saves what's unsaved and closes the open stretch as a Pause: the app is quitting.
    func stop() async {
        measuring = false
        await engine.stop().value
    }

    /// Everything shown, now.
    var dashboard: Dashboard {
        Dashboard(
            network: engine.snapshot, schedule: engine.schedule, history: engine.history, episodes: engine.episodes,
            link: engine.route.link, now: now, meters: meters, reading: reading, processes: processes,
            hopNames: engine.hopNames, followedAdapter: followedAdapter, followedKind: followedKind, addresses: addresses)
    }

    /// The metered Probe's last round on the Meter's scale, or `Meters.lost`; nil before its first round.
    private var latencyColumn: Double? {
        guard let probe = engine.schedule.metered, let last = engine.snapshot.window[probe]?.last else { return nil }
        guard let rtt = last.rttMs else { return Meters.lost }
        return Meter.latency(rtt, baselineMs: engine.snapshot.stats[probe]?.baselineMs)
    }

    private func apply(_ state: PathState) {
        route = state
        engine.apply(state.route)
        showFollowed()
    }

    /// The Followed Adapter: the one Diagnostics pins, else the default route's.
    private func showFollowed() {
        let kind = LinkKind(rawValue: via)
        let name = kind.map { links[$0]?.link.interface } ?? route?.route.interfaceName
        followedAdapter = name
        followedKind = kind?.rawValue ?? route?.kind
        addresses = name.map(InterfaceAddresses.read) ?? []
    }

    private func settingsChanged() {
        guard AppSettings.via != via else { return }
        via = AppSettings.via
        engine.setConfig(AppSettings.probeConfig)
        showFollowed()
        // Rates counted on the adapter followed before say nothing about this one.
        last = nil
    }

    private var now: Double { Date().timeIntervalSince1970 }

    private func step() {
        // Polled: `defaults write` and a configuration profile write from another process, which
        // posts no notification here.
        settingsChanged()
        let counted = counters.read()
        guard let previous = last else {
            last = counted
            return
        }
        last = counted
        let r = Rates.reading(from: previous, to: counted, followed: followedAdapter)
        reading = r
        if panelOpen { readProcesses(cores: max(r.detail.cores.count, 1)) }
        peakDown = max(peakDown, r.net.down ?? 0)
        peakUp = max(peakUp, r.net.up ?? 0)
        // One write, so what watches the Meters redraws once a tick.
        var meters = meters
        meters.push(.cpu, (r.cpu.busy ?? 0) / 100)
        meters.push(.memory, r.memoryUsed ?? 0)
        meters.push(.disk, ((r.disk.disks ?? []).map(\.busy).max() ?? 0) / 100)
        meters.push(.network, Meter.cubeRoot((r.net.down ?? 0) + (r.net.up ?? 0), max: peakDown + peakUp))
        meters.push(.latency, latencyColumn ?? 0)
        self.meters = meters
        record(r, at: now)
    }

    /// The engine judges and saves on its own clock; this only feeds it the local Probes.
    private func record(_ r: Reading, at t: Double) {
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = engine.schedule.probe(role), let details = r.details(role) { engine.setLast(details, of: probe) }
        }
        for (role, series, value) in r.series {
            if let probe = engine.schedule.probe(role), let value {
                engine.recordLocal(probe, series: series, value: value, at: t)
            }
        }
        engine.setUploadPeak(peakUp)
    }

    // MARK: - Pauses (win ADR 0019)

    /// Measuring stops while the Mac sleeps, its displays sleep, or the user switches away, so the
    /// graphs and the Verdict skip time nobody saw.
    private func observePauses() {
        let center = NSWorkspace.shared.notificationCenter
        let stops: [Notification.Name] = [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        let starts: [(Notification.Name, Pause.Resume)] = [
            (NSWorkspace.didWakeNotification, .wake), (NSWorkspace.screensDidWakeNotification, .other),
            (NSWorkspace.sessionDidBecomeActiveNotification, .other),
        ]
        for name in stops {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.pause() }
                })
        }
        for (name, kind) in starts {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resume(kind) }
                })
        }
    }

    /// Stopping the engine records the Pause and saves it.
    private func pause() {
        guard measuring else { return }
        measuring = false
        engine.stop()
    }

    private func resume(_ kind: Pause.Resume) {
        guard !measuring else { return }
        measuring = true
        engine.start(after: kind)
        // The engine waits for a route report after each start; the path may not change again.
        for (kind, link) in links { engine.apply(kind, link) }
        if let route { engine.apply(route.route) }
        // Rates across a Pause mean nothing; start counting again.
        last = counters.read()
    }

    // MARK: - Disk

    /// The kit's `HistoryStore.applicationSupport` is the iOS container's; an unsandboxed Mac app
    /// shares Application Support with every other app, so History gets its own folder.
    nonisolated static var historyDirectory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("blinkengraphs/history", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Launched as a login item: the Mac just started, so the Wake Delay applies.
    private static var launchedAtLogin: Bool { ProcessInfo.processInfo.systemUptime < 300 }

    // MARK: - Processes

    private func readProcesses(cores: Int) {
        let at = ProcessInfo.processInfo.systemUptime
        let rows = snapshot.read()
        if let last = lastProcesses {
            processes = ProcessRates.rows(from: last.rows, to: rows, dt: at - last.at, cores: cores)
        }
        lastProcesses = (at, rows)
    }
}
