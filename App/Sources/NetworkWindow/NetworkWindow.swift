import AppKit
import BlinkengraphsCore
import BlinkengraphsNet
import SwiftUI

/// The Network View (spec rules/network-view.md) in a window of its own, laid out as the iOS app
/// is: the network alone, beside the Panel's quick glance (docs/adr/0012).
enum NetworkWindow {
    @MainActor private static var window: NSWindow?

    /// Opens the window, or brings it forward.
    @MainActor static func open(monitor: Monitor) {
        if window == nil {
            let hosting = NSHostingController(rootView: Themed { Screen(monitor: monitor) })
            let w = NSWindow(contentViewController: hosting)
            w.title = "blinkengraphs · Network"
            w.setContentSize(NSSize(width: 560, height: 820))
            w.contentMinSize = NSSize(width: 420, height: 400)
            w.styleMask.insert([.resizable, .closable, .miniaturizable])
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("NetworkWindow")
            window = w
        }
        // A menu-bar app isn't active until asked; the window would open behind others.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// The engine's refresh as the screen reads it.
    @MainActor static func dashboard(_ monitor: Monitor) -> Dashboard {
        let engine = monitor.engine
        // A fixture's refresh in CI screenshots, else the engine's.
        let s = monitor.network ?? engine.snapshot
        return Dashboard(
            findings: s.findings, diagnosticsOff: s.diagnosticsOff, stats: s.stats, notSent: s.notSent,
            path: monitor.path, hops: s.hops, hopNames: engine.hopNames, window: s.window, now: s.now,
            history: monitor.networkHistory, schedule: engine.schedule, layout: monitor.layout, live: true,
            captivePortal: s.captivePortal, publicAddress: s.publicAddress, links: s.links)
    }

    /// A Public Address lookup can't reach its server offline or behind a sign-in page.
    static func blockedReason(_ d: Dashboard) -> String? {
        let domains = Set(d.findings.map(\.domain))
        if !d.path.satisfied || domains.contains(.offline) { return "Not while offline" }
        if d.captivePortal || domains.contains(.captivePortal) { return "After you sign in" }
        return nil
    }

    /// The sections in the spec's order, with the report in the toolbar.
    struct Screen: View {
        let monitor: Monitor
        @AppStorage(AppSettings.Key.networkRange) private var range: GraphRange = .fifteenMinutes
        @State private var chartLink: BlinkengraphsCore.Link?
        @State private var compare = false
        @State private var copied: Bool?
        @Environment(\.palette) private var palette

        var body: some View {
            let dashboard = NetworkWindow.dashboard(monitor)
            let aggregate = SpecResources.defaults.graphAggregate
            let series = Series.all(dashboard, range: range, palette: palette, aggregate: aggregate)
            let shownLink = chartLink.flatMap { l in dashboard.links.contains { $0.link == l } ? l : nil }
            let chart =
                compare || shownLink != nil
                ? Series.all(dashboard, range: range, palette: palette, aggregate: aggregate, link: shownLink, compare: compare)
                : series
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VerdictBanner(
                        findings: networkFindings(dashboard), off: dashboard.diagnosticsOff,
                        link: dashboard.path.satisfied ? monitor.path.kind ?? dashboard.path.link.kindName : nil,
                        signIn: monitor.signInURL)
                    ConnectionChips(path: dashboard.path)
                    if let line = PathLine(layout: dashboard.layout, stats: dashboard.stats, hops: dashboard.hops) {
                        Card(title: "Path", accent: palette.color("color.section.network")) {
                            PathStrip(
                                line: line,
                                link: dashboard.path.satisfied ? monitor.path.kind ?? dashboard.path.link.kindName : nil)
                        }
                    }
                    if dashboard.links.count > 1 {
                        NetworksCard(dashboard: dashboard, selected: shownLink ?? dashboard.path.link, compare: compare) { link in
                            withAnimation(.smooth) {
                                chartLink = link == dashboard.path.link ? nil : link
                                compare = false
                            }
                        }
                    }
                    LatencyCard(
                        dashboard: dashboard, series: chart, range: $range, animate: true,
                        link: shownLink ?? dashboard.path.link, compare: $compare)
                    ProbeGrid(dashboard: dashboard, series: series)
                    if !dashboard.publicFamilies.isEmpty {
                        PublicAddressCard(
                            readings: dashboard.publicAddress, families: dashboard.publicFamilies,
                            blocked: NetworkWindow.blockedReason(dashboard))
                    }
                    ForEach(dashboard.layout.traced.filter { dashboard.hops[$0.probe] != nil }) { entry in
                        HopTraceCard(title: entry.name, rows: dashboard.hops[entry.probe] ?? [], names: dashboard.hopNames)
                    }
                    Footer()
                }
                .padding(16)
                .graphTips()
            }
            .background(palette.background)
            .tint(palette.color("color.section.network"))
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(copied == false ? "Copied" : "Copy report", systemImage: "doc.on.doc") {
                        copy(dashboard, redact: false)
                    }
                    Button(copied == true ? "Copied" : "Copy redacted report", systemImage: "eye.slash") {
                        copy(dashboard, redact: true)
                    }
                }
            }
        }

        /// The network's Verdict: Local Load belongs to the Panel (spec rules/network-view.md).
        private func networkFindings(_ d: Dashboard) -> [Finding] {
            let network = d.findings.filter { $0.domain != .localLoad }
            return network.isEmpty ? d.findings.filter { $0.domain == .clear } : network
        }

        private func copy(_ dashboard: Dashboard, redact: Bool) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report(dashboard, redact: redact), forType: .string)
            copied = redact
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = nil
            }
        }

        /// A plain-text snapshot for a bug report; redacted masks public addresses and hop names
        /// (the kit's Redactor, as on iOS).
        private func report(_ d: Dashboard, redact: Bool) -> String {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            let os = ProcessInfo.processInfo.operatingSystemVersion
            return Report.text(
                ReportInput(
                    generatedAt: .now,
                    header: [
                        "app \(version)", "spec \(SpecResources.specVersion)",
                        "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                    ],
                    verdict: networkFindings(d), connection: d.path.facts,
                    probes: d.schedule.map(\.probe).filter { !$0.scheme.isLocal },
                    stats: d.stats, notSent: d.notSent, hops: d.hops, names: d.hopNames,
                    targets: d.layout.addresses
                ), redact: redact)
        }
    }
}

extension AppSettings.Key {
    static let networkRange = "network.range"
}

/// What the iOS screen reads of the path, from the Mac's `PathState`. macOS reports no
/// Low Data or link-quality rating for a desktop path, so those chips don't show.
extension PathState {
    var satisfied: Bool { route.satisfied }
    var link: BlinkengraphsCore.Link { route.link }
    var gateway: String? { route.gateway }
    var ipv4: Bool { route.ipv4 }
    var ipv6: Bool { route.ipv6 }
    var vpn: Bool { route.vpn }
    var expensive: Bool { false }
    var constrained: Bool { false }
    var linkQuality: String? { nil }
    var shownInterfaces: [String] { [kind, vpn ? "VPN" : nil].compactMap { $0 } }

    /// The connection as labelled facts, for the report.
    var facts: [(label: String, value: String)] {
        [
            ("Path", satisfied ? "Up" : "Down"),
            ("Via", satisfied ? shownInterfaces.joined(separator: " · ") : "—"),
            ("Interface", route.interfaceName ?? "—"),
            ("Supports", [ipv4 ? "IPv4" : nil, ipv6 ? "IPv6" : nil].compactMap { $0 }.joined(separator: ", ")),
            ("Gateway", gateway ?? "—"),
        ]
    }
}

/// The iOS screen's measures, from the same Theme style (iOS docs/adr/0014 sizes them for its
/// cards, which this window shares).
extension Palette {
    var loss: Color { color("color.loss") }

    /// One color per scheduled Probe, in schedule order; borrowed from the Section colors. The
    /// default Diagnostics schedule ten Probes, so past the six Sections come halfway blends of
    /// two, picked so the DNS and Captive-portal cards (slots 7 to 9) don't repeat a line's color.
    func series(_ index: Int) -> Color {
        let order = ["network", "latency", "upload", "memory", "disk", "cpu"]
        let blends = [
            ("upload", "disk"), ("cpu", "cpu"), ("latency", "upload"), ("memory", "cpu"), ("network", "memory"),
            ("latency", "memory"),
        ]
        let i = index % (order.count + blends.count)
        if i < order.count { return color("color.section.\(order[i])") }
        let (a, b) = blends[i - order.count]
        guard let x = tokens.color("color.section.\(a)"), let y = tokens.color("color.section.\(b)") else {
            return color("color.section.\(a)")
        }
        return Color(red: (x.r + y.r) / 2, green: (x.g + y.g) / 2, blue: (x.b + y.b) / 2)
    }

    var cardRadius: CGFloat { min(style.cornerRadius * 3, 28) }
    var borderWidth: CGFloat { style.borderWidth }
    var lineWidth: CGFloat { style.lineWidth * 4 / 3 }
    var design: Font.Design { style.monospace ? .monospaced : .rounded }
}
