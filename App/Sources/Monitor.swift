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
    @ObservationIgnored private var fixtureShot: Measurements.Snapshot?
    @ObservationIgnored private var fixtureLink: Link?
    private var shown: [Finding]?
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
    private let linkWatcher = LinkWatcher()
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

    /// A Section's History over `range`, 0–1 where `scale` gives full height.
    func graph(_ probe: Probe, series: String, range: GraphRange, now: Int? = nil) -> [GraphPoint] {
        _ = tick
        return Graph.points(
            range, now: now ?? Int(Date().timeIntervalSince1970),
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
    var network: Measurements.Snapshot? { fixture == nil ? engine.snapshot : fixtureShot }

    /// A network Probe's latency on the followed Link over `range`, in ms.
    func latency(_ probe: Probe, range: GraphRange, now: Int? = nil) -> [GraphPoint] {
        _ = tick
        let key = HistoryKey(link: fixtureLink ?? engine.route.link, probe: probe)
        return Graph.points(
            range, now: now ?? Int(Date().timeIntervalSince1970), source: (fixture?.history ?? engine.history).source(key),
            aggregate: defaults.graphAggregate)
    }

    /// The Diagnostics member of `role` as it runs, `via` included: `net://auto` follows it too.
    func probe(_ role: Role) -> Probe? { engine.schedule.first { $0.role == role }?.probe }

    /// Where Sign in sends the browser: the Captive-portal member's URL, even with the member
    /// off, which a portal intercepts with its sign-in page (spec rules/verdict.md, Captive
    /// Portal). Nil unless it is plain web.
    var signInURL: URL? {
        guard let probe = defaults.diagnostics.member(.captivePortal)?.entry.url, probe.scheme == .http || probe.scheme == .https
        else { return nil }
        return URL(string: probe.url)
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
        // Polled: `blinkengraphs set` writes from another process, which posts no notification here.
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

    // MARK: - Fixtures

    /// Shows a spec fixture scenario instead of this Mac (spec fixtures/), for CI screenshots:
    /// each 0–1 series becomes the Meters, History ending now, and a Reading from its last value.
    /// The `rtt` series drives the Diagnostics' network Probes and a Hop Trace, as Windows' fixtures do.
    func show(_ f: Fixture, processes rows: [ProcessRow], name: String, kind: String, addresses: [String]) {
        var measurements = Measurements(defaults: defaults, settle: 0)
        let end = now
        let n = f.cpu.count
        let link = Link(interface: name, gateway: "192.168.1.1")
        measurements.setPath(link: link, up: true, viaVPN: false, at: end - Double(n) * f.intervalS)
        measurements.resume(at: end - Double(n) * f.intervalS)
        var random = Seeded()
        let fullNet = 12_500_000.0  // 100 Mbit/s fills the Network Meter.
        for i in 0..<n {
            var r = Reading(memoryUsed: f.memory[i])
            r.cpu.busy = f.cpu[i] * 100
            r.disk.disks = [ProbeDetails.Disk(busy: f.disk[i] * 100, responseMs: 1 + f.disk[i] * 40)]
            r.net.down = f.down[i] * fullNet
            r.net.up = f.up[i] * fullNet
            r.memory.pressure = f.memory[i] > 0.9 ? .critical : f.memory[i] > 0.75 ? .warn : .normal
            // System's details, scaled as Windows' fixtures scale them, so no card reads "–".
            r.memory.pageIns = f.memory[i] > 0.8 ? 5_734_400 : 81_920
            r.detail.cores = (0..<8).map { min(100, f.cpu[i] * 100 * (0.6 + 0.1 * Double($0))) }
            r.detail.compressedBytes = UInt64(f.memory[i] * 2e9)
            r.detail.swapUsedBytes = f.memory[i] > 0.8 ? 512_000_000 : 0
            r.detail.diskRead = f.disk[i] * 80e6
            r.detail.diskWrite = f.disk[i] * 30e6
            let t = end - Double(n - 1 - i) * f.intervalS
            for (role, series, value) in Self.series(r) {
                if let probe = probe(role), let value { measurements.recordLocal(probe, series: series, value: value, at: t) }
            }
            push(.cpu, f.cpu[i])
            push(.memory, f.memory[i])
            push(.disk, f.disk[i])
            push(.network, Meter.cubeRoot(f.down[i] + f.up[i], max: 1))
            push(.latency, f.rtt[i] ?? Self.lost)
            fixtureRounds(&measurements, rtt: f.rtt[i].map { $0 * 120 }, at: t, link: link, random: &random)
            reading = r
        }
        guard let r = reading else { return }
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = probe(role), let details = r.details(role) { measurements.setLast(details, of: probe) }
        }
        measurements.setUploadPeak(fullNet)
        measurements.setPublicAddress(.init(state: .single, address: "203.0.113.24"), family: .ipv4, lookedUpOn: link)
        // Documentation addresses (RFC 3849), as the IPv6 Probes that reply imply an IPv6 path.
        measurements.setPublicAddress(.init(state: .single, address: "2001:db8::24"), family: .ipv6, lookedUpOn: link)
        measurements.advance(now: end)
        measurements.judgeSettled(now: end)
        let shot = measurements.snapshot(now: end)
        fixture = measurements
        fixtureShot = shot
        fixtureLink = link
        var state = PathState()
        state.route = RoutePath(
            satisfied: true, link: link, interfaceName: name, gateway: link.gateway, ipv4: true, ipv6: true)
        state.kind = kind
        route = state
        shown = shot.findings
        processes = rows
        followedAdapter = name
        followedKind = kind
        self.addresses = addresses
        tick += 1
    }

    /// One second of the default Diagnostics' network Probes, from the fixture's latency in ms
    /// (nil when lost), with Windows' offsets per Probe and a six-hop path to 1.1.1.1.
    private func fixtureRounds(
        _ m: inout Measurements, rtt: Double?, at t: Double, link: Link, random: inout Seeded
    ) {
        // The Diagnostics' own Probes, so their stats key matches the schedule's.
        func member(_ url: String) -> Probe? { defaults.diagnostics.members.first { $0.entry.url.url == url }?.entry.url }
        let results: [(String, Double?)] = [
            ("icmp://gateway", 1.5 + random.next() * 3),
            ("icmp://1.1.1.1", rtt),
            ("icmp://[2606:4700:4700::1111]", rtt.map { $0 + 2.5 }),
            ("https://1.1.1.1/", rtt.map { $0 * 3 + 4 }),
            ("https://[2606:4700:4700::1111]/", rtt.map { $0 * 3 + 6 }),
            ("dns://1.1.1.1", rtt.map { $0 + 0.8 }),
            ("dns://system", rtt.map { $0 + 6 }),
        ]
        for (url, ms) in results {
            guard let probe = member(url) else { continue }
            let outcome: Measurements.Outcome = ms.map { .success(ms: $0) } ?? .failure
            m.commit(.init(start: t, end: t + (ms ?? 1000) / 1000, link: link, probe: probe, outcome: outcome))
        }
        let path = ["192.168.1.1", "100.64.0.1", "68.86.92.25", "96.110.40.17", "173.245.63.1", "1.1.1.1"]
        let hops = path.enumerated().map { n, addr in
            let share = Double(n + 1) / Double(path.count)
            let lost = n >= 2 && rtt == nil
            return HopResult(
                ttl: n + 1, addr: addr, rttMs: lost ? nil : (rtt ?? 30) * share + random.next(), reached: n + 1 == path.count)
        }
        if let trace = member("trace://1.1.1.1") {
            m.recordSweep(hops, probe: trace, sentOn: link, start: t, end: t + 0.5)
        }
        let path6 = ["fd00::1", "2001:db8:100::1", "2001:db8:200::1", "2001:db8:300::1", "2606:4700:4700::1111"]
        let hops6 = path6.enumerated().map { n, addr in
            let share = Double(n + 1) / Double(path6.count)
            let lost = n >= 2 && rtt == nil
            return HopResult(
                ttl: n + 1, addr: addr, rttMs: lost ? nil : (rtt ?? 30) * share + 2.5 + random.next(),
                reached: n + 1 == path6.count)
        }
        if let trace = member("trace://[2606:4700:4700::1111]") {
            m.recordSweep(hops6, probe: trace, sentOn: link, start: t, end: t + 0.5)
        }
    }

    private func push(_ section: Section, _ value: Double) {
        var h = history[section, default: []]
        h.append(value)
        if h.count > Self.historyLength { h.removeFirst(h.count - Self.historyLength) }
        history[section] = h
    }
}

/// A fixed sequence in 0–1, so every screenshot run draws the same jitter.
struct Seeded {
    private var state: UInt64 = 0x2545_F491_4F6C_DD1D

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
}
