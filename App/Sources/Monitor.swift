import AppKit
import BlinkengraphsCore
import BlinkengraphsNet
import Foundation
import MacMetrics
import Network
import Observation

/// Reads the local Metrics every Diagnostics `interval_ms` into the kit's `ProbeEngine`, which
/// also sends the network Probes, keeps History on disk and settles the Verdict (docs/adr/0008,
/// 0011). The Network View window reads the same `engine`.
@MainActor @Observable
final class Monitor {
    enum Section: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        case disk = "Disk"
        case network = "Network"
        case latency = "Latency"
        var id: Self { self }
        /// The spec's Section name, as tokens and Themes spell it.
        var name: String { rawValue.lowercased() }
        var token: String { "color.section.\(name)" }
    }

    /// Two minutes at the default interval: the Meters and tiles; ranged graphs read History.
    static let historyLength = 120
    /// After a wake or a return, the Pause lasts this much longer, so Probes sent before the
    /// network is usable aren't counted (spec rules/history.md, "Pauses"); the spec vectors' 2 s.
    static let resumeSettle = 2.0

    /// Sends the network Probes and holds History, Episodes and the settled Verdict.
    let engine: ProbeEngine
    private(set) var reading: Reading?
    /// The settled Verdict (spec rules/verdict.md, "Settling"); empty with Diagnostics off.
    var findings: [Finding] {
        if let shown { return shown }
        let s = engine.snapshot
        return s.diagnosticsOff ? [] : s.findings
    }
    var paused: Bool { fixture == nil && engine.snapshot.paused }
    /// Each rule's stretch in the settled Verdict (spec rules/episodes.md).
    var episodes: Episodes {
        _ = tick
        return fixture?.episodes ?? engine.episodes
    }
    /// 0–1 per Section, oldest first, at most `historyLength`: the Meters. A lost round on the
    /// Latency Meter is `Monitor.lost`.
    private(set) var history: [Section: [Double]] = [:]
    /// Bumped each tick, so ranged graphs read History again.
    private(set) var tick = 0
    private(set) var followedAdapter: String?
    /// The Followed Adapter's kind, as NWPath names it: Wi-Fi, Ethernet, Cellular.
    private(set) var followedKind: String?
    private(set) var addresses: [String] = []
    /// The Process Snapshot, read only while the Panel is open (win ADR 0003).
    private(set) var processes: [ProcessRow] = []
    var panelOpen = false {
        didSet {
            if !panelOpen {
                processes = []
                lastProcesses = nil
            }
        }
    }

    private let defaults = SpecResources.defaults
    /// A fixture scenario's Measurements and Verdict, shown instead of the engine's (CI screenshots).
    @ObservationIgnored private var fixture: Measurements?
    private var shown: [Finding]?
    /// The last route reported, applied again when measuring resumes.
    @ObservationIgnored private var route: PathState?
    /// The default route as last reported; up and unnamed before the first report.
    var path: PathState { route ?? PathState() }
    @ObservationIgnored private var measuring = false
    private let counters = SystemCounters()
    private let snapshot = ProcessSnapshot()
    @ObservationIgnored private var lastProcesses: (at: Double, rows: [ProcessCounters])?
    @ObservationIgnored private var last: Counters?
    @ObservationIgnored private var timer: Timer?
    private let pathMonitor = NWPathMonitor()
    /// The busiest network rates seen: the Network Meter's full height and the Verdict's upload_peak_bps.
    @ObservationIgnored private var peakDown = 0.0
    @ObservationIgnored private var peakUp = 0.0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        engine = ProbeEngine(
            defaults: SpecResources.defaults, config: SpecResources.defaults.probeConfig,
            store: HistoryStore(directory: Monitor.historyDirectory), resumeSettle: Self.resumeSettle,
            supports: SpecResources.supports)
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

    /// A Section's History over `range`, 0–1 where `scale` gives full height.
    func graph(_ probe: Probe, series: String, range: GraphRange) -> [GraphPoint] {
        _ = tick
        return Graph.points(
            range, now: Int(Date().timeIntervalSince1970),
            source: (fixture?.history ?? engine.history).source(HistoryKey(link: .local, probe: probe, series: series)),
            aggregate: defaults.graphAggregate)
    }

    /// A Latency Meter column for a round that got no reply: drawn full height in the loss colour.
    static let lost = Double.infinity

    /// The Probe the Latency Meter follows: the first with latency on its Meter (spec defaults.json).
    var meteredProbe: Probe? { engine.schedule.first { $0.meter.contains(Probe.latency) }?.probe }

    /// The metered Probe's last round on the Meter's scale, or `lost`; nil before its first round.
    private var latencyColumn: Double? {
        guard let probe = meteredProbe, let last = engine.snapshot.window[probe]?.last else { return nil }
        guard let rtt = last.rttMs else { return Self.lost }
        return Meter.latency(rtt, baselineMs: engine.snapshot.stats[probe]?.baselineMs)
    }

    /// The network Probes as the Panel shows them: labels, order and colour slots.
    var layout: ProbeLayout { ProbeLayout(engine.schedule) }

    /// The engine's latest refresh; nil while a fixture is shown, which carries no network Probes.
    var network: Measurements.Snapshot? { fixture == nil ? engine.snapshot : nil }

    /// A network Probe's latency on the followed Link over `range`, in ms.
    func latency(_ probe: Probe, range: GraphRange) -> [GraphPoint] {
        _ = tick
        let key = HistoryKey(link: engine.route.link, probe: probe)
        return Graph.points(
            range, now: Int(Date().timeIntervalSince1970), source: engine.history.source(key),
            aggregate: defaults.graphAggregate)
    }

    /// The local Diagnostics member of `role`, as Diagnostics names its URL.
    func probe(_ role: Role) -> Probe? { defaults.diagnostics.members.first { $0.role == role }?.entry.url }

    private func apply(_ state: PathState) {
        route = state
        followedAdapter = state.route.interfaceName
        followedKind = state.kind
        addresses = state.route.interfaceName.map(InterfaceAddresses.read) ?? []
        engine.apply(state.route)
    }

    private var now: Double { Date().timeIntervalSince1970 }

    private func step() {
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
        push(.cpu, (r.cpu.busy ?? 0) / 100)
        push(.memory, r.memoryUsed ?? 0)
        push(.disk, ((r.disk.disks ?? []).map(\.busy).max() ?? 0) / 100)
        push(.network, Meter.cubeRoot((r.net.down ?? 0) + (r.net.up ?? 0), max: peakDown + peakUp))
        push(.latency, latencyColumn ?? 0)
        record(r, at: now)
        tick += 1
    }

    /// The engine judges and saves on its own clock; this only feeds it the local Probes.
    private func record(_ r: Reading, at t: Double) {
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = probe(role), let details = r.details(role) { engine.setLast(details, of: probe) }
        }
        for (role, series, value) in Self.series(r) {
            if let probe = probe(role), let value { engine.recordLocal(probe, series: series, value: value, at: t) }
        }
        engine.setUploadPeak(peakUp)
    }

    /// The series each local scheme yields (spec rules/probe.md, "Schemes"). Memory in use stands
    /// in for `commit`, which macOS lacks (docs/adr/0008).
    static func series(_ r: Reading) -> [(Role, String, Double?)] {
        let worst = (r.disk.disks ?? []).max { $0.busy < $1.busy }
        return [
            (.cpu, "busy", r.cpu.busy),
            (.memory, "commit", r.memoryUsed.map { $0 * 100 }),
            (.memory, "page_ins", r.memory.pageIns),
            (.disk, "busy", worst?.busy),
            (.disk, "response_ms", worst?.responseMs),
            (.net, "down", r.net.down),
            (.net, "up", r.net.up),
        ]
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

    // MARK: - Fixtures

    /// Shows a spec fixture scenario instead of this Mac (spec fixtures/), for CI screenshots:
    /// each 0–1 series becomes the Meters, History ending now, and a Reading from its last value.
    func show(_ f: Fixture, processes rows: [ProcessRow], name: String, kind: String, addresses: [String]) {
        var measurements = Measurements(defaults: defaults, settle: 0)
        let end = now
        let n = f.cpu.count
        let fullNet = 12_500_000.0  // 100 Mbit/s fills the Network Meter.
        for i in 0..<n {
            var r = Reading(memoryUsed: f.memory[i])
            r.cpu.busy = f.cpu[i] * 100
            r.disk.disks = [ProbeDetails.Disk(busy: f.disk[i] * 100, responseMs: 1 + f.disk[i] * 40)]
            r.net.down = f.down[i] * fullNet
            r.net.up = f.up[i] * fullNet
            r.memory.pressure = f.memory[i] > 0.9 ? .critical : f.memory[i] > 0.75 ? .warn : .normal
            let t = end - Double(n - 1 - i) * f.intervalS
            for (role, series, value) in Self.series(r) {
                if let probe = probe(role), let value { measurements.recordLocal(probe, series: series, value: value, at: t) }
            }
            push(.cpu, f.cpu[i])
            push(.memory, f.memory[i])
            push(.disk, f.disk[i])
            push(.network, Meter.cubeRoot(f.down[i] + f.up[i], max: 1))
            push(.latency, f.rtt[i] ?? Self.lost)
            reading = r
        }
        guard let r = reading else { return }
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = probe(role), let details = r.details(role) { measurements.setLast(details, of: probe) }
        }
        measurements.advance(now: end)
        fixture = measurements
        shown = Verdict.evaluate(VerdictInput(diagnostics: r.members(defaults.diagnostics), uploadPeakBps: fullNet))
        processes = rows
        followedAdapter = name
        followedKind = kind
        self.addresses = addresses
        tick += 1
    }

    private func push(_ section: Section, _ value: Double) {
        var h = history[section, default: []]
        h.append(value)
        if h.count > Self.historyLength { h.removeFirst(h.count - Self.historyLength) }
        history[section] = h
    }
}
