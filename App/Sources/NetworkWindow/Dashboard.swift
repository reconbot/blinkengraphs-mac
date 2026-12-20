// Ported from the iOS app's screen (reconbot/blinkengraphs-ios), so both lay out the spec's
// Network View the same way (docs/adr/0012). Nested in `NetworkWindow`: the Panel has its own
// Card, LatencyCard and Sparkline.
import BlinkengraphsCore
import Foundation

/// Everything the screen shows, as one value: from the live Monitor or a demo scenario.
extension NetworkWindow {
    struct Dashboard: Sendable {
        var findings: [Finding] = Verdict.evaluate(VerdictInput(diagnostics: []))
        /// Diagnostics is switched off: there is no Verdict (spec rules/probe-group.md, "Off").
        var diagnosticsOff = false
        var stats: [Probe: ProbeStats] = [:]
        /// Probes that sent nothing, and why: never a failure (spec rules/probe.md, "Results").
        var notSent: [Probe: Measurements.NotSent] = [:]
        var path = PathState()
        var hops: [Probe: [HopRow]] = [:]
        var hopNames: [String: String] = [:]
        /// Each Probe's results in its stats window, for the shown latency.
        var window: [Probe: [ProbeResult]] = [:]
        /// The graphs' right edge, in the results' clock (seconds since 1970).
        var now: Double = Date().timeIntervalSince1970
        /// Raw, Archives and Pauses, for the graphs.
        var history: History?
        /// The Probes running, with their intervals.
        var schedule: [ScheduledProbe] = []
        /// The Probes as shown: labels, order, graphed ones, colour slots.
        var layout = ProbeLayout([])
        /// Measured now, stamped with the clock; demo data is fixed and doesn't scroll.
        var live = false
        var captivePortal = false
        var publicAddress: [IPFamily: PublicAddressReading] = [:]
        /// Every measured Link, the default-route one first, each judged on its own Probes.
        var links: [Measurements.LinkState] = []

        /// A Probe's stats window: `max(recent_window_s, 3 × interval)` (spec rules/probe-stats.md).
        func windowSeconds(_ probe: Probe) -> Double {
            let recent = Double(SpecResources.defaults.history.recentWindowS)
            return schedule.first { $0.probe == probe }?.windowSeconds(recent: recent) ?? recent
        }

        /// The first graphed Probe past the Gateway: what "internet" means in the Networks strip
        /// and in Compare.
        var primary: ProbeLayout.Entry? { layout.graphed.first { !$0.probe.isGateway } }

        /// The Public Address members that are on.
        var publicFamilies: [IPFamily] {
            schedule.filter { $0.probe.scheme == .public }.map { $0.probe.family == .ip6 ? .ipv6 : .ipv4 }
        }
    }
}

extension ProbeLayout.Entry {
    /// The name a card or a legend shows: the label, with the two reserved hosts spelled out.
    var name: String {
        switch label {
        case Probe.gateway: "Gateway"
        case Probe.system: "System DNS"
        default: label
        }
    }

    /// What the Probe sends, beside its name: `ICMP`, `TCP 443`, `DNS`, `HTTPS`.
    var kind: String {
        switch probe.scheme {
        case .tcp: "TCP \(probe.port.map(String.init) ?? "")"
        case .dns: probe.recordType == "A" ? "DNS" : "DNS \(probe.recordType)"
        default: probe.scheme.rawValue.uppercased()
        }
    }
}

extension BlinkengraphsCore.Link {
    /// What a person calls this Link, from its interface: on a Mac en0 is Wi-Fi on a laptop and
    /// Ethernet on a desktop, so the Network View says the interface's kind as NWPath named it
    /// where it can (`PathState.kind`).
    var kindName: String {
        if interface.hasPrefix("utun") || interface.hasPrefix("ipsec") { return "VPN" }
        if interface.hasPrefix("en") { return interface == "en0" ? "Wi-Fi" : "Ethernet" }
        // The path's placeholder when no interface is up.
        if interface == "none" { return "No network" }
        return interface
    }

    var displayName: String { kindName }
    var markerName: String { kindName }

    /// The Section color the Link's line takes in Compare.
    var colorToken: String {
        switch kindName {
        case "Wi-Fi": "color.section.network"
        case "VPN": "color.section.memory"
        default: "color.section.cpu"
        }
    }
}

extension Aggregate {
    /// The readout's name for the statistic, as the iOS settings name it.
    var label: String {
        switch self {
        case .p50: "p50"
        case .p95: "p95"
        case .p99: "p99"
        case .avg: "avg"
        case .max: "max"
        }
    }
}
