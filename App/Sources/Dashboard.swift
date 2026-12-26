import BlinkengraphsCore
import Foundation
import MacMetrics

/// Everything the Meters, the Panel and `status` show, as one value: made by the live `Monitor`,
/// or from a fixture for CI's screenshots (docs/adr/0018).
struct Dashboard {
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

    /// The network Probes' stats, Findings, rule walk, hops and Public Address.
    var network: Measurements.Snapshot
    /// The Probes running, with their intervals.
    var schedule: [ScheduledProbe]
    /// What the ranged graphs read.
    var history: History
    /// Each rule's stretch in the settled Verdict (spec rules/episodes.md).
    var episodes: Episodes
    /// The followed Link, whose latency the graphs draw.
    var link: Link
    /// Unix seconds: the graphs' right edge.
    var now: Double
    var meters = Meters()
    var reading: Reading?
    var processes: [ProcessRow] = []
    var hopNames: [String: String] = [:]
    var followedAdapter: String?
    /// The Followed Adapter's kind, as NWPath names it: Wi-Fi, Ethernet, Cellular.
    var followedKind: String?
    var addresses: [String] = []

    /// The settled Verdict (spec rules/verdict.md, "Settling"); empty with Diagnostics off.
    var findings: [Finding] { network.diagnosticsOff ? [] : network.findings }

    /// The network Probes as the Panel shows them: labels, order and colour slots.
    var layout: ProbeLayout { ProbeLayout(schedule) }

    /// Where Sign in sends the browser: the default member's, as this app has no Diagnostics editor.
    var signInURL: URL? { SpecResources.defaults.diagnostics.signInURL }

    /// A Section's History over `range`, 0–1 where `scale` gives full height.
    func graph(_ probe: Probe, series: String, range: GraphRange, now: Int? = nil) -> [GraphPoint] {
        points(HistoryKey(link: .local, probe: probe, series: series), range, now)
    }

    /// A network Probe's latency on the followed Link over `range`, in ms.
    func latency(_ probe: Probe, range: GraphRange, now: Int? = nil) -> [GraphPoint] {
        points(HistoryKey(link: link, probe: probe), range, now)
    }

    private func points(_ key: HistoryKey, _ range: GraphRange, _ now: Int?) -> [GraphPoint] {
        Graph.points(
            range, now: now ?? Int(self.now), source: history.source(key), aggregate: SpecResources.defaults.graphAggregate)
    }
}

/// 0–1 per Section, oldest first: what the Meters and the Overview's tiles draw.
struct Meters {
    /// Two minutes at the default interval; ranged graphs read History.
    static let length = 120
    /// A Latency Meter column for a round that got no reply: drawn full height in the loss colour.
    static let lost = Double.infinity

    private var values: [Dashboard.Section: [Double]] = [:]

    subscript(_ section: Dashboard.Section) -> [Double] { values[section, default: []] }

    mutating func push(_ section: Dashboard.Section, _ value: Double) {
        values[section, default: []].append(value)
        values[section] = values[section]?.suffix(Self.length)
    }
}

extension [ScheduledProbe] {
    /// The Diagnostics member of `role` as it runs, `via` included: `net://auto` follows it too.
    func probe(_ role: Role) -> Probe? { first { $0.role == role }?.probe }

    /// The Probe the Latency Meter follows: the first with latency on its Meter (spec defaults.json).
    var metered: Probe? { first { $0.meter.contains(Probe.latency) }?.probe }
}

extension Reading {
    /// The series each local scheme yields (spec rules/probe.md, "Schemes"). Memory in use stands
    /// in for `commit`, which macOS lacks (docs/adr/0008).
    var series: [(Role, String, Double?)] {
        let worst = (disk.disks ?? []).max { $0.busy < $1.busy }
        return [
            (.cpu, "busy", cpu.busy),
            (.memory, "commit", memoryUsed.map { $0 * 100 }),
            (.memory, "page_ins", memory.pageIns),
            (.disk, "busy", worst?.busy),
            (.disk, "response_ms", worst?.responseMs),
            (.net, "down", net.down),
            (.net, "up", net.up),
        ]
    }
}
