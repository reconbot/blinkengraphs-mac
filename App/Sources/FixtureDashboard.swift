import BlinkengraphsCore
import Foundation
import MacMetrics

/// A spec fixture scenario (spec fixtures/scenarios): normalized 0–1 series, one per second.
struct Fixture: Decodable {
    var name: String
    var caption: String
    var intervalS: Double
    var cpu: [Double], memory: [Double], disk: [Double], down: [Double], up: [Double]
    /// Null is a lost round.
    var rtt: [Double?]

    enum CodingKeys: String, CodingKey {
        case name, caption, cpu, memory, disk, down, up, rtt
        case intervalS = "interval_s"
    }
}

extension Dashboard {
    /// A spec fixture scenario instead of this Mac (spec fixtures/), for CI screenshots: each 0–1
    /// series becomes the Meters, History ending now, and a Reading from its last value. The `rtt`
    /// series drives the Diagnostics' network Probes and a Hop Trace, as Windows' fixtures do.
    init(_ f: Fixture, processes: [ProcessRow], name: String, kind: String, addresses: [String]) {
        let defaults = SpecResources.defaults
        var measurements = Measurements(defaults: defaults, settle: 0)
        measurements.setConfig(defaults.probeConfig, supports: SpecResources.supports)
        let schedule = measurements.schedule
        var meters = Meters()
        var reading: Reading?
        let end = Date().timeIntervalSince1970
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
            for (role, series, value) in r.series {
                if let probe = schedule.probe(role), let value {
                    measurements.recordLocal(probe, series: series, value: value, at: t)
                }
            }
            meters.push(.cpu, f.cpu[i])
            meters.push(.memory, f.memory[i])
            meters.push(.disk, f.disk[i])
            meters.push(.network, Meter.cubeRoot(f.down[i] + f.up[i], max: 1))
            meters.push(.latency, f.rtt[i] ?? Meters.lost)
            Self.rounds(&measurements, rtt: f.rtt[i].map { $0 * 120 }, at: t, link: link, random: &random)
            reading = r
        }
        for role in [Role.cpu, .memory, .disk, .net] {
            if let probe = schedule.probe(role), let details = reading?.details(role) { measurements.setLast(details, of: probe) }
        }
        measurements.setUploadPeak(fullNet)
        measurements.setPublicAddress(.init(state: .single, address: "203.0.113.24"), family: .ipv4, lookedUpOn: link)
        // Documentation addresses (RFC 3849), as the IPv6 Probes that reply imply an IPv6 path.
        measurements.setPublicAddress(.init(state: .single, address: "2001:db8::24"), family: .ipv6, lookedUpOn: link)
        measurements.advance(now: end)
        measurements.judgeSettled(now: end)
        self.init(
            network: measurements.snapshot(now: end), schedule: schedule, history: measurements.history,
            episodes: measurements.episodes, link: link, now: end, meters: meters, reading: reading,
            processes: processes, followedAdapter: name, followedKind: kind, addresses: addresses)
    }

    /// One second of the default Diagnostics' network Probes, from the fixture's latency in ms
    /// (nil when lost), with Windows' offsets per Probe and a six-hop path to 1.1.1.1.
    private static func rounds(
        _ m: inout Measurements, rtt: Double?, at t: Double, link: Link, random: inout Seeded
    ) {
        // The Diagnostics' own Probes and the second Reference Hosts, so their stats key matches the schedule's.
        let scheduled = m.schedule
        func member(_ url: String) -> Probe? {
            scheduled.first { $0.probe.url == url }?.probe
        }
        let results: [(String, Double?)] = [
            ("icmp://gateway", 1.5 + random.next() * 3),
            ("icmp://1.1.1.1", rtt),
            ("icmp://[2606:4700:4700::1111]", rtt.map { $0 + 2.5 }),
            ("https://1.1.1.1/", rtt.map { $0 * 3 + 4 }),
            ("https://[2606:4700:4700::1111]/", rtt.map { $0 * 3 + 6 }),
            ("icmp://8.8.8.8", rtt.map { $0 + 1.5 }),
            ("icmp://[2001:4860:4860::8888]", rtt.map { $0 + 3 }),
            ("https://8.8.8.8/", rtt.map { $0 * 3 + 8 }),
            ("https://[2001:4860:4860::8888]/", rtt.map { $0 * 3 + 10 }),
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
}

/// A fixed sequence in 0–1, so every screenshot run draws the same jitter.
struct Seeded {
    private var state: UInt64 = 0x2545_F491_4F6C_DD1D

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }
}
