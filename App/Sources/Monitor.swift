import BlinkengraphsCore
import Foundation
import MacMetrics
import Network
import Observation

/// Reads the local Metrics every Diagnostics `interval_ms`, keeps a short history per Section for the
/// Meters, and evaluates the Verdict. Probes come later; until then only the Local rules can fire.
@MainActor @Observable
final class Monitor {
    enum Section: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "Memory"
        case disk = "Disk"
        case network = "Network"
        var id: Self { self }
        var token: String { "color.section.\(rawValue.lowercased())" }
    }

    static let historyLength = 30

    private(set) var reading: Reading?
    /// The settled Verdict (spec rules/verdict.md, "Settling").
    private(set) var findings: [Finding] = [.allClear]
    /// Each rule's stretch in the settled Verdict, newest last (spec rules/episodes.md).
    private(set) var episodes = Episodes()
    /// 0–1 per Section, oldest first, at most `historyLength`.
    private(set) var history: [Section: [Double]] = [:]
    private(set) var followedAdapter: String?

    private let counters = SystemCounters()
    @ObservationIgnored private var last: Counters?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var settler = Settler()
    /// Settling runs on a clock that only moves forward, unlike the wall clock.
    @ObservationIgnored private let started = ContinuousClock.now
    private let path = NWPathMonitor()
    /// The busiest network rates seen: the Network Meter's full height and the Verdict's upload_peak_bps.
    @ObservationIgnored private var peakDown = 0.0
    @ObservationIgnored private var peakUp = 0.0

    func start() {
        // The Followed Adapter is the one carrying the default route; the OS lists it first.
        path.pathUpdateHandler = { [weak self] update in
            let name = update.availableInterfaces.first?.name
            Task { @MainActor in self?.followedAdapter = name }
        }
        path.start(queue: .main)
        last = counters.read()
        let interval = Double(SpecResources.defaults.diagnostics.intervalMs) / 1000
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let now = counters.read()
        guard let previous = last else {
            last = now
            return
        }
        last = now
        let r = Rates.reading(from: previous, to: now, followed: followedAdapter)
        reading = r
        peakDown = max(peakDown, r.net.down ?? 0)
        peakUp = max(peakUp, r.net.up ?? 0)
        push(.cpu, (r.cpu.busy ?? 0) / 100)
        push(.memory, r.memoryUsed ?? 0)
        push(.disk, ((r.disk.disks ?? []).map(\.busy).max() ?? 0) / 100)
        push(.network, Meter.cubeRoot((r.net.down ?? 0) + (r.net.up ?? 0), max: peakDown + peakUp))
        let diagnostics = SpecResources.defaults.diagnostics
        // With Diagnostics off there is no Verdict, and Settling and every Episode end (spec rules/verdict.md).
        guard diagnostics.enabled else {
            settler.reset()
            episodes.pause()
            findings = []
            return
        }
        let raw = Verdict.evaluate(VerdictInput(diagnostics: r.members(diagnostics), uploadPeakBps: peakUp))
        let elapsed = (ContinuousClock.now - started) / .seconds(1)
        findings = settler.settle(at: elapsed, findings: raw, timing: SpecResources.defaults.verdict)
        episodes.observe(at: Int(Date().timeIntervalSince1970), shown: findings)
    }

    private func push(_ section: Section, _ value: Double) {
        var h = history[section, default: []]
        h.append(value)
        if h.count > Self.historyLength { h.removeFirst(h.count - Self.historyLength) }
        history[section] = h
    }
}
