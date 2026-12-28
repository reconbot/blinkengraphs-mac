import BlinkengraphsCore
import BlinkengraphsNet
import MacMetrics
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Overview

/// The Verdict's evidence: one tile per Section, the Path, the busiest processes while something is
/// loaded, Recent events and the connection (win ADR 0046). Each block opens the tab behind it.
struct OverviewTab: View {
    let dashboard: Dashboard
    let open: (PanelTab) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Dashboard.Section.allCases) { s in
                    Button {
                        open(s == .network || s == .latency ? .network : .system)
                    } label: {
                        tile(s)
                    }
                    .buttonStyle(.plain)
                }
            }
            let shot = dashboard.network
            if let line = PathLine(layout: dashboard.layout, stats: shot.stats, hops: shot.hops) {
                Button {
                    open(.network)
                } label: {
                    Card {
                        CardHeader(title: "Path", color: palette.section("latency"))
                        PathStrip(line: line, link: dashboard.followedKind)
                    }
                }.buttonStyle(.plain)
            }
            if loaded, !dashboard.processes.isEmpty {
                Button {
                    open(.system)
                } label: {
                    BusiestProcesses(rows: dashboard.processes)
                }.buttonStyle(.plain)
            }
            if !dashboard.episodes.list.isEmpty {
                Card { RecentEvents(episodes: dashboard.episodes.newest(5)) }
            }
            Button {
                open(.network)
            } label: {
                ConnectionCard(dashboard: dashboard)
            }.buttonStyle(.plain)
        }
    }

    /// CPU, memory or disk past the Meter's warning level.
    private var loaded: Bool {
        [.cpu, .memory, .disk].contains { dashboard.share($0) >= palette.meterWarn }
    }

    private func tile(_ s: Dashboard.Section) -> some View {
        Card {
            Text(s.rawValue).font(.caption.weight(.semibold)).foregroundStyle(palette.section(s.name))
            // A value scaled down to fit has a shorter line; the hidden one keeps every tile's height.
            Text(verbatim: "0").hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leadingFirstTextBaseline) {
                    Text(headline(s))
                        .monospacedDigit()
                        .foregroundStyle(tileColor(s))
                        .lineLimit(1).minimumScaleFactor(0.7).glowingToFit(tileColor(s))
                }
                .font(.callout.weight(.semibold))
            // Each core now, muted, behind the history line in the text color with a halo, so the
            // line reads over any bar and neither relies on hue alone.
            let cores = s == .cpu ? dashboard.reading?.detail.cores ?? [] : []
            ZStack {
                if !cores.isEmpty { CoreBars(busy: cores, muted: true) }
                Sparkline(values: dashboard.meters[s], section: s.name, capacity: 30, overlay: !cores.isEmpty)
            }
            .frame(height: 22)
        }
    }

    private func tileColor(_ s: Dashboard.Section) -> Color {
        switch s {
        case .network: palette.text
        case .memory: palette.color(palette.memoryToken(dashboard.reading?.memory.pressure, share: dashboard.share(s)))
        default: palette.level(s.name, dashboard.share(s))
        }
    }

    private func headline(_ s: Dashboard.Section) -> String {
        switch s {
        case .cpu: Format.percent(dashboard.reading?.cpu.busy)
        case .memory: Format.percent(dashboard.reading?.memoryUsed.map { $0 * 100 })
        case .disk: Format.percent((dashboard.reading?.disk.disks ?? []).map(\.busy).max())
        case .network: Format.rate((dashboard.reading?.net.down ?? 0) + (dashboard.reading?.net.up ?? 0))
        case .latency: dashboard.latencyReadout
        }
    }
}

private struct BusiestProcesses: View {
    let rows: [ProcessRow]

    var body: some View {
        let impact = ProcessRow.impact(in: rows)
        Card {
            CardHeader(title: "Busiest processes")
            ForEach(rows.sorted { impact($0) > impact($1) }.prefix(3)) { r in
                HStack {
                    ImpactBar(score: impact(r))
                    Text(r.name).lineLimit(1).glowingToFit()
                    Spacer()
                    Text("\(Format.percent(r.cpu))  \(Format.bytes(Double(r.memoryBytes)))")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
    }
}

/// The spec's Episodes, newest first (spec rules/episodes.md).
struct RecentEvents: View {
    let episodes: [Episode]
    @Environment(\.palette) private var palette

    var body: some View {
        CardHeader(title: "Recent events")
        ForEach(Array(episodes.enumerated()), id: \.offset) { _, e in
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(palette.severity(e.severity)).frame(width: 7, height: 7)
                    .glowing(palette.severity(e.severity), palette.style.glow)
                Text(e.headline).lineLimit(1).glowingToFit()
                Spacer()
                Text(e.open ? "since \(time(e.start))" : "\(time(e.start))–\(time(e.end))")
                    .monospacedDigit().foregroundStyle(palette.textWeak)
            }
            .font(.caption)
        }
    }

    private func time(_ unix: Int) -> String {
        Date(timeIntervalSince1970: Double(unix)).formatted(date: .omitted, time: .shortened)
    }
}

private struct ConnectionCard: View {
    let dashboard: Dashboard
    @Environment(\.palette) private var palette

    var body: some View {
        Card {
            CardHeader(
                title: ["Connection", dashboard.followedKind, dashboard.followedAdapter].compactMap { $0 }.joined(
                    separator: " · "),
                color: palette.section("network"))
            if dashboard.addresses.isEmpty {
                Text("No address").font(.caption).foregroundStyle(palette.textWeak)
            }
            ForEach(dashboard.addresses, id: \.self) { a in
                HStack {
                    Text("Local").foregroundStyle(palette.textWeak)
                    Text(a).textSelection(.enabled).glowingToFit()
                }
                .font(.caption)
            }
        }
    }
}

// MARK: - System

/// CPU, memory and disk in full, then every process this user can see (win ADR 0003, 0042).
struct SystemTab: View {
    let dashboard: Dashboard
    @AppStorage(AppSettings.Key.processSort) private var sort = ProcessSort.impact
    @Binding var range: GraphRange
    @Environment(\.palette) private var palette

    var body: some View {
        let d = dashboard.reading?.detail
        VStack(alignment: .leading, spacing: 8) {
            RangePicker(range: $range)
            HStack(alignment: .top, spacing: 8) {
                Card {
                    header(.cpu)
                    // Each core now, muted, behind the busy line, as the Overview's tile draws them.
                    ZStack {
                        CoreBars(busy: d?.cores ?? [], muted: true)
                        graph(.cpu, "busy", "cpu", name: "CPU", overlay: !(d?.cores ?? []).isEmpty)
                    }
                    .frame(height: 44)
                }
                Card {
                    header(.memory)
                    graph(.memory, "commit", "memory", name: "Memory")
                    detail("Compressed", Format.bytes(d?.compressedBytes.map { Double($0) }))
                    detail("Swap used", Format.bytes(d?.swapUsedBytes.map { Double($0) }))
                    detail("Paging in", Format.rate(dashboard.reading?.memory.pageIns))
                }
            }
            Card {
                header(.disk)
                graph(.disk, "busy", "disk", name: "Disk")
                HStack {
                    detail("Read", Format.rate(d?.diskRead))
                    detail("Write", Format.rate(d?.diskWrite))
                }
            }
            Card { ProcessTable(rows: dashboard.processes, sort: $sort) }
        }
    }

    /// A percentage series from History over the chosen range.
    private func graph(_ role: Role, _ series: String, _ section: String, name: String, overlay: Bool = false)
        -> some View
    {
        let points = dashboard.schedule.probe(role).map { dashboard.graph($0, series: series, range: range) } ?? []
        return HistoryGraph(lines: [.init(name: name, points: points, section: section)], top: 100, overlay: overlay)
            .frame(height: 44)
    }

    private func header(_ s: Dashboard.Section) -> some View {
        CardHeader(title: s.rawValue, color: palette.section(s.name), value: dashboard.readout(s))
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(palette.textWeak)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.caption)
    }
}

/// One bar per logical CPU filling from the bottom by its busy %, over a faint track, as the
/// CPU Meter draws them.
struct CoreBars: View {
    let busy: [Double]
    /// Faded to sit behind a line: no track, each bar at a third of its color under a full-color cap.
    var muted = false
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { geo in
            let slot = geo.size.width / Double(max(busy.count, 1))
            HStack(alignment: .bottom, spacing: slot >= 4 ? (muted ? 1 : min(max(slot * 0.2, 1), 3)) : 0) {
                ForEach(Array(busy.enumerated()), id: \.offset) { i, v in
                    let share = min(max(v / 100, 0), 1)
                    let color = palette.level("cpu", share)
                    let h = max(1, geo.size.height * share)
                    ZStack(alignment: .bottom) {
                        if muted {
                            Rectangle().fill(color.opacity(0.35)).frame(height: h)
                                .overlay(alignment: .top) { Rectangle().fill(color).frame(height: 1) }
                        } else {
                            Rectangle().fill(color.opacity(0.15))
                            Rectangle().fill(color).frame(height: h)
                        }
                    }
                    .help("Core \(i): \(Format.percent(v))")
                }
            }
            // Muted bars are only as tall as their load; pin them to the floor.
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
    }
}

enum ProcessSort: String, CaseIterable {
    case impact = "Impact"
    case name = "Name"
    case cpu = "CPU"
    case memory = "Memory"
    case disk = "Disk"
}

private struct ProcessTable: View {
    let rows: [ProcessRow]
    @Binding var sort: ProcessSort
    @Environment(\.palette) private var palette

    var body: some View {
        let impact = ProcessRow.impact(in: rows)
        HStack {
            CardHeader(title: "Processes")
            Picker("Sort by", selection: $sort) {
                ForEach(ProcessSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
        if rows.isEmpty {
            Text("Reading processes…").font(.caption).foregroundStyle(palette.textWeak)
        }
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 3) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text("Name").gridColumnAlignment(.leading)
                Text("CPU")
                Text("Memory")
                Text("Disk")
            }
            .font(.caption2).foregroundStyle(palette.textWeak)
            ForEach(sorted(impact).prefix(12)) { r in
                GridRow {
                    ImpactBar(score: impact(r))
                    Text(r.name).lineLimit(1).glowingToFit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Format.percent(r.cpu))
                    Text(Format.bytes(Double(r.memoryBytes)))
                    Text(r.diskBps > 0 ? Format.rate(r.diskBps) : "–")
                }
                .font(.caption).monospacedDigit()
            }
        }
    }

    private func sorted(_ impact: (ProcessRow) -> Double) -> [ProcessRow] {
        switch sort {
        case .impact: rows.sorted { impact($0) > impact($1) }
        case .name: rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .cpu: rows.sorted { $0.cpu > $1.cpu }
        case .memory: rows.sorted { $0.memoryBytes > $1.memoryBytes }
        case .disk: rows.sorted { $0.diskBps > $1.diskBps }
        }
    }
}

private struct ImpactBar: View {
    let score: Double
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(palette.cardEdge)
            Capsule().fill(palette.level("cpu", score)).frame(width: 24 * min(max(score, 0), 1))
        }
        .frame(width: 24, height: 5)
    }
}

// MARK: - Network

/// Throughput per adapter and the connection. Probes, the Hop Trace and the Public Address join
/// it with the kit's shared network code.
struct NetworkTab: View {
    let dashboard: Dashboard
    @Binding var range: GraphRange
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RangePicker(range: $range)
            LatencyCard(dashboard: dashboard, range: range)
            Card {
                CardHeader(title: "Network", color: palette.section("network"), value: dashboard.readout(.network))
                throughput.frame(height: 60)
                HStack(spacing: 10) {
                    Label("Down", systemImage: "arrow.down").foregroundStyle(palette.section("network"))
                    Label("Up", systemImage: "arrow.up").foregroundStyle(palette.section("upload"))
                }
                .font(.caption2)
                let rates = (dashboard.reading?.detail.interfaces ?? [:]).sorted { $0.key < $1.key }
                ForEach(rates, id: \.key) { name, rate in
                    HStack {
                        Text(name).foregroundStyle(name == dashboard.followedAdapter ? palette.text : palette.textWeak)
                        Spacer()
                        Text("↓\(Format.rate(rate.down)) ↑\(Format.rate(rate.up))").monospacedDigit()
                    }
                    .font(.caption)
                }
            }
            ConnectionCard(dashboard: dashboard)
            let shot = dashboard.network
            ForEach(dashboard.layout.traced) { entry in
                if let hops = shot.hops[entry.probe], !hops.isEmpty {
                    Card { HopTable(title: "Hop Trace · \(entry.label)", hops: hops, names: dashboard.hopNames) }
                }
            }
            if !shot.publicAddress.isEmpty { Card { PublicAddressCard(readings: shot.publicAddress) } }
        }
    }
}

extension NetworkTab {
    /// Down and up on one scale, rounded up to a readable ceiling.
    private var throughput: some View {
        let probe = dashboard.schedule.probe(.net)
        let down = probe.map { dashboard.graph($0, series: "down", range: range) } ?? []
        let up = probe.map { dashboard.graph($0, series: "up", range: range) } ?? []
        let top = GraphScale.niceCeiling((down + up).compactMap(\.value).max() ?? 1)
        return HistoryGraph(
            lines: [.init(name: "Down", points: down, section: "network"), .init(name: "Up", points: up, section: "upload")],
            top: top, format: { Format.rate($0) })
    }
}

/// Each round-trip Probe's latency on the followed Link, graphed, with its shown latency and loss
/// (spec rules/probe-stats.md). A Probe the OS refused to send says so: `denied` is never loss.
struct LatencyCard: View {
    let dashboard: Dashboard
    let range: GraphRange
    @Environment(\.palette) private var palette

    var body: some View {
        let layout = dashboard.layout
        let shot = dashboard.network
        Card {
            CardHeader(title: "Latency", color: palette.section("latency"))
            let lines = layout.graphed.map {
                HistoryGraph.Line(
                    name: Self.name($0), points: dashboard.latency($0.probe, range: range),
                    section: Palette.seriesSection($0.slot))
            }
            let top = GraphScale.niceCeiling(lines.flatMap(\.points).compactMap(\.value).max() ?? 1)
            HistoryGraph(lines: lines, top: top, format: Format.ms).frame(height: 70)
            ForEach(layout.cards) { entry in
                HStack(spacing: 6) {
                    Circle().fill(palette.section(Palette.seriesSection(entry.slot))).frame(width: 6, height: 6)
                        .opacity(entry.graphed ? 1 : 0)
                    Text(Self.name(entry)).lineLimit(1).glowingToFit()
                    Spacer()
                    Text(Self.reading(entry.probe, shot)).monospacedDigit()
                }
                .font(.caption)
            }
        }
    }

    /// The label with its scheme, since Diagnostics gives ICMP and HTTPS the same label.
    private static func name(_ entry: ProbeLayout.Entry) -> String {
        let label = entry.label.prefix(1).uppercased() + entry.label.dropFirst()
        return "\(label) · \(entry.probe.scheme.rawValue.uppercased())"
    }

    private static func reading(_ probe: Probe, _ shot: Measurements.Snapshot) -> String {
        if let reason = shot.notSent[probe] { return reason.rawValue }
        guard let stats = shot.stats[probe] else { return "–" }
        let rtt = stats.rttMs.map(Format.ms) ?? "–"
        return stats.loss > 0 ? "\(rtt) · \(Format.percent(stats.loss * 100)) loss" : rtt
    }
}

/// One Hop Trace's hops, as an mtr-style table (spec rules/hop-trace.md).
struct HopTable: View {
    let title: String
    let hops: [HopRow]
    let names: [String: String]
    @State private var reading: HopReading?
    @Environment(\.hopHoverPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        let top = HopTrace.latencyTop(hops)
        let window = SpecResources.defaults.hopTrace.hopWindow
        let shown = reading ?? HopReading.preview(preview, rows: hops, window: window)
        CardHeader(title: title, color: palette.section("latency"))
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
            GridRow {
                Text("#")
                Text("Host")
                Text("Loss").gridColumnAlignment(.trailing)
                Text("Avg").gridColumnAlignment(.trailing)
                Text("Worst").gridColumnAlignment(.trailing)
            }
            .foregroundStyle(palette.textWeak)
            ForEach(hops, id: \.ttl) { hop in
                GridRow {
                    Text("\(hop.ttl)").foregroundStyle(palette.textWeak)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hop.addr.map { names[$0] ?? $0 } ?? "*").lineLimit(1).truncationMode(.middle).glowingToFit()
                        if hop.addr != nil {
                            HopLatencyGraph(
                                rtts: hop.rtts, top: top, window: window,
                                color: color(hop),
                                age: shown?.age
                            )
                            .frame(height: 14)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .readsHops(
                        hop, window: window, reading: $reading, shown: shown,
                        readout: shown?.readout(hops, names: names, color: color))
                    Text(Format.percent(hop.loss * 100))
                    Text(hop.avgMs.map(Format.ms) ?? "–")
                    Text(hop.worstMs.map(Format.ms) ?? "–")
                }
            }
        }
        .font(.caption).monospacedDigit()
        Text("Each graph: last \(window) rounds, 0–\(Format.ms(top))")
            .font(.caption2).foregroundStyle(palette.textWeak)
    }

    private func color(_ hop: HopRow) -> Color {
        hop.loss > 0 ? palette.severity(.crit) : palette.section("latency")
    }
}

/// The Public Address per family (spec rules/public-address.md).
struct PublicAddressCard: View {
    let readings: [IPFamily: PublicAddressReading]
    @Environment(\.palette) private var palette

    var body: some View {
        CardHeader(title: "Public Address", color: palette.section("network"))
        ForEach([IPFamily.ipv4, .ipv6], id: \.self) { family in
            if let r = readings[family] {
                HStack {
                    Text(family == .ipv4 ? "IPv4" : "IPv6").foregroundStyle(palette.textWeak)
                    Spacer()
                    Text(Self.text(r)).textSelection(.enabled).glowingToFit()
                }
                .font(.caption)
            }
        }
    }

    private static func text(_ r: PublicAddressReading) -> String {
        switch r.state {
        case .none: "none"
        case .nat64: "NAT64"
        case .differ: [r.dns, r.https].compactMap { $0 }.joined(separator: " / ")
        case .agree, .single: r.address ?? "–"
        }
    }
}

// MARK: - Settings

struct SettingsTab: View {
    @Bindable var updates: Updates
    @AppStorage(AppSettings.Key.appearance) private var appearance = SpecResources.defaults.appearance
    @AppStorage(AppSettings.Key.themeLight) private var light = SpecResources.defaults.theme.light
    @AppStorage(AppSettings.Key.themeDark) private var dark = SpecResources.defaults.theme.dark
    @AppStorage(AppSettings.Key.via) private var via = SpecResources.defaults.diagnostics.via
    @State private var startAtLogin = SMAppService.mainApp.status == .enabled
    @State private var refusal: String?
    @State private var exporting = false
    @State private var exported: String?
    @Environment(\.palette) private var palette

    var body: some View {
        let store = ThemeStore.shared
        VStack(alignment: .leading, spacing: 8) {
            Card {
                CardHeader(title: "Look")
                row("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 200)
                }
                theme("Light Theme", $light, .light)
                theme("Dark Theme", $dark, .dark)
                ForEach(store.added, id: \.self) { id in
                    row(store.catalog.theme(id).name) {
                        Button("Remove") { store.remove(id) }.buttonStyle(.link)
                    }
                }
                Button("Add Theme…", action: addTheme)
                if let refusal { Text(refusal).font(.caption).foregroundStyle(palette.severity(.warn)) }
            }
            Card {
                CardHeader(title: "Diagnostics")
                row("Adapter") {
                    Picker("Adapter", selection: $via) {
                        Text("Follow default route").tag("auto")
                        ForEach(LinkWatcher.kinds, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .labelsHidden().fixedSize()
                }
                Text("The connection every Probe and Hop Trace runs on.")
                    .font(.caption).foregroundStyle(palette.textWeak)
            }
            Card {
                CardHeader(title: "Startup")
                Toggle("Start at login", isOn: Binding(get: { startAtLogin }, set: { setStartAtLogin($0) }))
            }
            Card {
                CardHeader(title: "History")
                Button("Export All…", action: export).disabled(exporting)
                Text(exported ?? "Every stored 5-minute, hourly and daily row, as CSV or JSON Lines.")
                    .font(.caption).foregroundStyle(palette.textWeak)
            }
            Card {
                CardHeader(title: "Command line")
                Button("Install Command Line Tool…") { installCommandLine() }
                Text("Puts `blinken` in /usr/local/bin.")
                    .font(.caption).foregroundStyle(palette.textWeak)
            }
            Card {
                CardHeader(title: "Updates")
                if updates.managed {
                    Text("Turned off by your organization's policy").foregroundStyle(palette.textWeak)
                } else {
                    HStack {
                        UpdateStatus(updates: updates)
                        Spacer()
                        Button("Check Now") { updates.check() }.disabled(updates.status == .checking)
                    }
                    if let offer = updates.offer { UpdateOffer(updates: updates, offer: offer) }
                    Toggle("Check for updates automatically", isOn: $updates.automaticallyChecks)
                    Toggle("Include prereleases", isOn: $updates.includePrereleases)
                }
            }
            .font(.callout)
            Text("blinkengraphs \(AppVersion.display) · spec \(SpecResources.specVersion)")
                .font(.caption).foregroundStyle(palette.textWeak)
        }
        .font(.callout)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            Text(title)
            Spacer()
            content()
        }
    }

    /// A Theme choice with its colors beside it, as the Windows pane shows them.
    private func theme(_ title: String, _ choice: Binding<String>, _ set: Theme.ColorSet) -> some View {
        let catalog = ThemeStore.shared.catalog
        let chosen = catalog.theme(choice.wrappedValue)
        return row(title) {
            Swatches(palette: Palette(tokens: chosen.colors(set), style: chosen.style))
            Picker(title, selection: choice) {
                ForEach(catalog.offered(set)) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().fixedSize()
        }
    }

    private func addTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ThemeStore.shared.add(Data(contentsOf: url))
            refusal = nil
        } catch Theme.Refusal.shippedID(let id) {
            refusal = "A built-in Theme is already called \(id)."
        } catch Theme.Refusal.noColors {
            refusal = "The file has neither a dark nor a light color set."
        } catch {
            refusal = "Not a blinkengraphs Theme file, or a format this version doesn't know."
        }
    }

    private func export() {
        exporting = true
        Task {
            if let result = await HistoryExport.run() { exported = result }
            exporting = false
        }
    }

    /// Links the command line inside this app into /usr/local/bin, asking for an administrator's
    /// password through macOS's own prompt, since that folder belongs to root.
    private func installCommandLine() {
        let tool = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/blinken").path
        let quoted = "'" + tool.replacingOccurrences(of: "'", with: "'\\''") + "'"
        // `blinkengraphs` was the command's name before 3.0. Only a link goes: a file isn't ours.
        let shell =
            "mkdir -p /usr/local/bin && ln -sf \(quoted) /usr/local/bin/blinken && if [ -L /usr/local/bin/blinkengraphs ]; then rm /usr/local/bin/blinkengraphs; fi"
        let script =
            "do shell script \"\(shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var error: NSDictionary?
        NSApp.activate()
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error, (error[NSAppleScript.errorNumber] as? Int) != -128 {
            refusal = "Couldn't install the command line: \(error[NSAppleScript.errorMessage] as? String ?? "unknown error")"
        }
    }

    // SMAppService registers the app itself as a login item; macOS lists it in System Settings ›
    // General › Login Items, where the user can also turn it off.
    private func setStartAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            refusal = "Couldn't change Start at login: \(error.localizedDescription)"
        }
        startAtLogin = SMAppService.mainApp.status == .enabled
    }
}
