import AppKit
import BlinkengraphsCore
import Foundation
import MacMetrics
import Network
import Observation

/// Reads the local Metrics every Diagnostics `interval_ms` into the kit's `Measurements`, which
/// keeps History and settles the Verdict, and saves History to disk (docs/adr/0008).
@MainActor @Observable
final class Monitor {
    enum Section: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        case disk = "Disk"
        case network = "Network"
        var id: Self { self }
        /// The spec's Section name, as tokens and Themes spell it.
        var name: String { rawValue.lowercased() }
        var token: String { "color.section.\(name)" }
    }

    /// Two minutes at the default interval: the Meters and tiles; ranged graphs read History.
    static let historyLength = 120
    static let saveEvery: TimeInterval = 60

    private(set) var reading: Reading?
    /// The settled Verdict (spec rules/verdict.md, "Settling"); empty with Diagnostics off.
    private(set) var findings: [Finding] = [.allClear]
    private(set) var paused = false
    /// Each rule's stretch in the settled Verdict (spec rules/episodes.md).
    var episodes: Episodes {
        _ = tick
        return measurements.episodes
    }
    /// 0–1 per Section, oldest first, at most `historyLength`: the Meters.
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
    @ObservationIgnored private var measurements: Measurements
    @ObservationIgnored private let store = HistoryStore(directory: Monitor.historyDirectory)
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var lastSave = Date()
    private let counters = SystemCounters()
    private let snapshot = ProcessSnapshot()
    @ObservationIgnored private var lastProcesses: (at: Double, rows: [ProcessCounters])?
    @ObservationIgnored private var last: Counters?
    @ObservationIgnored private var timer: Timer?
    /// Settling runs on a clock that only moves forward, unlike the wall clock.
    @ObservationIgnored private let started = ContinuousClock.now
    private let path = NWPathMonitor()
    /// The busiest network rates seen: the Network Meter's full height and the Verdict's upload_peak_bps.
    @ObservationIgnored private var peakDown = 0.0
    @ObservationIgnored private var peakUp = 0.0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        measurements = Measurements(defaults: SpecResources.defaults, settle: 0)
    }

    func start() {
        // The Followed Adapter is the one carrying the default route; the OS lists it first.
        path.pathUpdateHandler = { [weak self] update in
            let first = update.availableInterfaces.first
            let kind = first.map { Self.kind($0.type) }
            let up = update.status == .satisfied
            Task { @MainActor in self?.route(first?.name, kind: kind, up: up) }
        }
        path.start(queue: .main)
        observePauses()
        last = counters.read()
        Task { await load() }
        let interval = Double(defaults.diagnostics.intervalMs) / 1000
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
    }

    /// Saves what's unsaved and closes the open stretch as a Pause: the app is quitting.
    func stop() async {
        let now = Date().timeIntervalSince1970
        measurements.pause(at: now)
        measurements.mark(at: now)
        await store.append(measurements.takeUnsaved(), now: Int(now))
        await store.saveEpisodes(measurements.episodes.list)
    }

    /// A Section's History over `range`, 0–1 where `scale` gives full height.
    func graph(_ probe: Probe, series: String, range: GraphRange) -> [GraphPoint] {
        _ = tick
        return Graph.points(
            range, now: Int(Date().timeIntervalSince1970),
            source: measurements.history.source(HistoryKey(link: .local, probe: probe, series: series)),
            aggregate: defaults.graphAggregate)
    }

    /// The local Diagnostics member of `role`, as Diagnostics names its URL.
    func probe(_ role: Role) -> Probe? { defaults.diagnostics.members.first { $0.role == role }?.entry.url }

    private func route(_ name: String?, kind: String?, up: Bool) {
        followedAdapter = name
        followedKind = kind
        addresses = name.map(InterfaceAddresses.read) ?? []
        let link = name.map { Link(interface: $0, gateway: nil) } ?? Link(interface: "none", gateway: nil)
        measurements.setPath(link: link, up: up, viaVPN: false, at: now)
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
        record(r, at: now)
        tick += 1
        if loaded, Date().timeIntervalSince(lastSave) >= Self.saveEvery {
            lastSave = Date()
            Task { await save() }
        }
    }

    private func record(_ r: Reading, at t: Double) {
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = probe(role), let details = r.details(role) { measurements.setLast(details, of: probe) }
        }
        for (role, series, value) in Self.series(r) {
            if let probe = probe(role), let value { measurements.recordLocal(probe, series: series, value: value, at: t) }
        }
        measurements.setUploadPeak(peakUp)
        measurements.advance(now: t)
        measurements.judge(now: t, clock: (ContinuousClock.now - started) / .seconds(1))
        let shot = measurements.snapshot(now: t)
        paused = shot.paused
        findings = shot.diagnosticsOff ? [] : shot.findings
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

    private func pause() {
        measurements.pause(at: now)
        Task { await save() }
    }

    private func resume(_ kind: Pause.Resume) {
        measurements.resume(at: now, after: kind)
        // Rates across a Pause mean nothing; start counting again.
        last = counters.read()
    }

    // MARK: - Disk

    /// Restores History once, at launch: a quit or kill leaves a Pause from the newest record to
    /// now, which ends here.
    private func load() async {
        let records = await store.load()
        var restored = History(defaults: defaults)
        restored.replay(records)
        let t = now
        measurements.restore(restored, launch: t)
        measurements.restoreEpisodes(await store.loadEpisodes())
        measurements.resume(at: t, after: Self.launchedAtLogin ? .wake : .other)
        measurements.advance(now: t)
        _ = measurements.takeUnsaved()
        await store.compact(measurements.history.archiveRecords)
        await store.prune(rawCutoff: measurements.history.rawCutoff(now: Int(t)))
        await store.finishLoad()
        loaded = true
    }

    private func save() async {
        guard loaded else { return }
        let t = now
        var records = measurements.takeUnsaved()
        if records.isEmpty {
            measurements.mark(at: t)
            records = measurements.takeUnsaved()
        }
        await store.append(records, now: Int(t))
        await store.prune(rawCutoff: measurements.history.rawCutoff(now: Int(t)))
        await store.saveEpisodes(measurements.episodes.list)
    }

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

    private nonisolated static func kind(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: "Wi-Fi"
        case .wiredEthernet: "Ethernet"
        case .cellular: "Cellular"
        case .loopback: "Loopback"
        default: "Other"
        }
    }

    // MARK: - Fixtures

    /// Shows a spec fixture scenario instead of this Mac (spec fixtures/), for CI screenshots:
    /// each 0–1 series becomes the Meters, History ending now, and a Reading from its last value.
    func show(_ f: Fixture, processes rows: [ProcessRow], name: String, kind: String, addresses: [String]) {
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
            reading = r
        }
        guard let r = reading else { return }
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = probe(role), let details = r.details(role) { measurements.setLast(details, of: probe) }
        }
        measurements.advance(now: end)
        let raw = Verdict.evaluate(VerdictInput(diagnostics: r.members(defaults.diagnostics), uploadPeakBps: fullNet))
        findings = raw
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
