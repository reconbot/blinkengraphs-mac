import BlinkengraphsCore
import MacMetrics
import SwiftUI

/// The Panel's tabs, as on Windows: Overview is the Verdict's evidence, System and Network the
/// detail behind it, Settings the choices (win ADR 0045, 0046).
enum PanelTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case system = "System"
    case network = "Network"
    case settings = "Settings"
    var id: Self { self }
}

/// The Panel's chosen tab, held outside the view so the menu bar item's menu can open Settings.
@MainActor @Observable
final class PanelSelection {
    var tab: PanelTab
    /// The Verdict's rule walk is unfolded under it.
    var walkOpen: Bool
    init(_ tab: PanelTab = .overview, walkOpen: Bool = false) {
        self.tab = tab
        self.walkOpen = walkOpen
    }
}

/// The Panel: the Verdict above every tab, then the chosen tab.
struct PanelView: View {
    let monitor: Monitor
    let updates: Updates
    @Bindable var selection: PanelSelection
    @Environment(\.palette) private var palette

    static let width = 440.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Tab", selection: $selection.tab) {
                ForEach(PanelTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            VerdictBanner(
                findings: monitor.findings, signIn: monitor.signInURL,
                walkOpen: selection.tab == .settings ? nil : $selection.walkOpen)
            // Under the Verdict and over the tab, so the range picker below reads as the graphs'.
            if selection.walkOpen, selection.tab != .settings, let walk = monitor.network?.walk, !walk.isEmpty {
                RuleWalk(monitor: monitor, steps: walk)
            }
            if let version = updates.available {
                UpdateOffer(version: version) { updates.check() }
            }
            switch selection.tab {
            case .overview: OverviewTab(monitor: monitor, open: { selection.tab = $0 })
            case .system: SystemTab(monitor: monitor)
            case .network: NetworkTab(monitor: monitor)
            case .settings: SettingsTab(updates: updates)
            }
            Footer(monitor: monitor)
        }
        .padding(12)
        .frame(width: Self.width)
        .graphTips()
        .background(palette.background)
        .foregroundStyle(palette.text)
    }
}

// MARK: - Shared pieces

/// A card in the Theme's surface colors, corner radius and border.
struct Card<Content: View>: View {
    var accent: Color?
    @ViewBuilder var content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: .rect(cornerRadius: palette.style.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: palette.style.cornerRadius)
                    .strokeBorder(palette.cardEdge, lineWidth: palette.style.borderWidth))
    }
}

struct CardHeader: View {
    let title: String
    var color: Color?
    var value: String?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color ?? palette.text)
            Spacer()
            if let value { Text(value).font(.subheadline.weight(.semibold)).monospacedDigit() }
        }
    }
}

/// A 0–1 series, newest at the right, drawn in the Theme's line width, fill and stroke.
struct Sparkline: View {
    let values: [Double]
    let section: String
    var capacity = Monitor.historyLength
    /// Drawn over other marks: no fill, the text color with a card-colored halo.
    var overlay = false
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { geo in
            let step = geo.size.width / Double(max(capacity - 1, 1))
            let points = values.suffix(capacity).enumerated().map { i, v in
                CGPoint(
                    x: geo.size.width - Double(min(values.count, capacity) - 1 - i) * step,
                    y: geo.size.height * (1 - min(max(v, 0), 1)))
            }
            let color = overlay ? palette.text : palette.section(section)
            let line = Path { p in
                guard let first = points.first else { return }
                p.move(to: first)
                for point in points.dropFirst() { p.addLine(to: point) }
            }
            ZStack {
                if overlay {
                    line.stroke(palette.card, style: StrokeStyle(lineWidth: 4, lineJoin: .round))
                } else {
                    Path { p in
                        guard let first = points.first, let last = points.last else { return }
                        p.move(to: CGPoint(x: first.x, y: geo.size.height))
                        for point in points { p.addLine(to: point) }
                        p.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                    }
                    .fill(color.opacity(palette.style.fillOpacity))
                }
                line.stroke(
                    color,
                    style: StrokeStyle(lineWidth: palette.style.lineWidth, lineJoin: .round, dash: palette.dash(section))
                )
                .shadow(color: color, radius: palette.style.glow)
            }
        }
    }
}

struct VerdictBanner: View {
    let findings: [Finding]
    /// Opened by Sign in, shown with a Captive Portal Finding (spec rules/verdict.md).
    let signIn: URL?
    /// Whether the rule walk is unfolded; nil where it isn't offered, as on Settings.
    var walkOpen: Binding<Bool>?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if findings.isEmpty {
                Label("Diagnostics are off", systemImage: "pause.circle").foregroundStyle(palette.textWeak)
            }
            ForEach(Array(findings.enumerated()), id: \.offset) { i, f in
                HStack(alignment: .firstTextBaseline) {
                    Label(f.headline, systemImage: f.severity == .ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.severity(f.severity))
                        .font(i == 0 ? .headline : .subheadline)
                    if i == 0, let walkOpen {
                        Spacer()
                        Button {
                            walkOpen.wrappedValue.toggle()
                        } label: {
                            Image(systemName: walkOpen.wrappedValue ? "chevron.up" : "chevron.down")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(palette.textWeak)
                        .help(walkOpen.wrappedValue ? "Hide the rules" : "Show the rules the Verdict checked")
                    }
                }
            }
            SignInButton(findings: findings, url: signIn, tint: findings.first.map { palette.severity($0.severity) })
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (findings.first.map { palette.severity($0.severity) } ?? palette.textWeak).opacity(0.12),
            in: .rect(cornerRadius: palette.style.cornerRadius))
    }
}

/// Sign in, with a Captive Portal Finding: opens the portal's sign-in page in the default
/// browser, which the portal shows for the plain-HTTP URL (spec rules/verdict.md).
struct SignInButton: View {
    let findings: [Finding]
    let url: URL?
    var tint: Color?

    var body: some View {
        if let url, findings.contains(where: { $0.domain == .captivePortal }) {
            Link(destination: url) {
                Label("Sign in", systemImage: "arrow.up.forward.app").fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .tint(tint)
            .help("Open the network's sign-in page in your browser")
        }
    }
}

/// Offered, never installed unasked (docs/adr/0005).
private struct UpdateOffer: View {
    let version: String
    let install: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            Label("blinkengraphs \(version) is available", systemImage: "arrow.down.circle.fill")
            Spacer()
            Button("Update and Relaunch…", action: install).buttonStyle(.borderedProminent).tint(palette.accent)
        }
        .font(.callout)
        .padding(10)
        .background(palette.accent.opacity(0.15), in: .rect(cornerRadius: palette.style.cornerRadius))
    }
}

private struct Footer: View {
    let monitor: Monitor
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            Text(monitor.followedAdapter.map { "Following \($0)" } ?? "No network")
            Spacer()
            Text("blinkengraphs \(AppVersion.display)")
            // A real button on every tab, not a caption-sized link, which was hard to find.
            QuitButton()
        }
        .font(.caption)
        .foregroundStyle(palette.textWeak)
    }
}

/// Quits the app; ⌘Q works while the Panel is open, as in any Mac app.
struct QuitButton: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Button("Quit", systemImage: "power") { NSApplication.shared.terminate(nil) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .foregroundStyle(palette.text)
            .keyboardShortcut("q")
            .help("Quit blinkengraphs: the menu bar Meters and the Panel close until you open it again")
    }
}

// MARK: - Formatting

enum Format {
    static func percent(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))%" } ?? "–" }
    /// 1000-based, to three figures, as `412 MB` and `1.6 GB`, so a column of sizes reads alike
    /// and matches Windows.
    static func bytes(_ v: Double?) -> String {
        guard let v else { return "–" }
        let units: [(Double, String)] = [(1e9, "GB"), (1e6, "MB"), (1e3, "KB")]
        guard let u = units.first(where: { v >= $0.0 }) else { return "\(Int(v)) B" }
        let x = v / u.0
        return x >= 99.95 ? "\(Int(x.rounded())) \(u.1)" : "\((x * 10).rounded() / 10) \(u.1)"
    }
    static func rate(_ bps: Double?) -> String {
        guard let b = bps else { return "–" }
        return bytes(b) + "/s"
    }
    static func ms(_ v: Double) -> String { "\(Int(v.rounded())) ms" }
}

extension Monitor {
    /// A Section's reading as its tile and card headline show it.
    func readout(_ section: Section) -> String {
        guard let r = reading else { return "–" }
        switch section {
        case .cpu: return Format.percent(r.cpu.busy)
        case .memory:
            let used = Format.percent(r.memoryUsed.map { $0 * 100 })
            return r.memory.pressure.map { "\(used) · \($0.rawValue)" } ?? used
        case .disk:
            guard let worst = (r.disk.disks ?? []).max(by: { $0.busy < $1.busy }) else { return "–" }
            return "\(Format.percent(worst.busy)) · \(Format.ms(worst.responseMs))"
        case .network: return "↓\(Format.rate(r.net.down)) ↑\(Format.rate(r.net.up))"
        case .latency: return latencyReadout
        }
    }

    /// The metered Probe's shown latency, and its loss when it has any.
    var latencyReadout: String {
        guard let probe = meteredProbe, let stats = network?.stats[probe] else { return "–" }
        let rtt = stats.rttMs.map(Format.ms) ?? "–"
        return stats.loss > 0 ? "\(rtt) · \(Format.percent(stats.loss * 100))" : rtt
    }

    /// A Section's newest 0–1 value, for its warning color.
    func share(_ section: Section) -> Double { history[section]?.last ?? 0 }
}

// MARK: - History graphs

/// One or more of History's series over a range (spec rules/history.md, "Drawing"): a gap
/// where nothing was measured, each value over `top`.
struct HistoryGraph: View {
    struct Line {
        var name: String
        var points: [GraphPoint]
        var section: String
    }

    let lines: [Line]
    let top: Double
    /// A value as the tooltip writes it.
    var format: (Double) -> String = { Format.percent($0) }
    /// Drawn over other marks: lines in the text color with a card-colored halo.
    var overlay = false
    @State private var hover: CGPoint?
    @Environment(\.graphHoverPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { geo in
            let pointer = hover ?? preview.map { CGPoint(x: geo.size.width * $0, y: geo.size.height / 2) }
            let all = lines.flatMap(\.points)
            let start = Double(all.map(\.at).min() ?? 0)
            let end = Double(all.map { $0.at + $0.width }.max() ?? 1)
            let span = max(end - start, 1)
            // A bucket's vertex is drawn at its middle.
            let x = { (p: GraphPoint) in (Double(p.at) + Double(p.width) / 2 - start) / span * geo.size.width }
            let y = { (v: Double) in geo.size.height * (1 - min(max(v / max(self.top, 1e-9), 0), 1)) }
            ZStack {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let color = overlay ? palette.text : palette.section(line.section)
                    let path = Path { p in
                        var drawing = false
                        for point in line.points {
                            guard let v = point.value else {
                                drawing = false
                                continue
                            }
                            let xy = CGPoint(x: x(point), y: y(v))
                            if drawing { p.addLine(to: xy) } else { p.move(to: xy) }
                            drawing = true
                        }
                    }
                    if overlay { path.stroke(palette.card, style: StrokeStyle(lineWidth: 4, lineJoin: .round)) }
                    path.stroke(
                        color,
                        style: StrokeStyle(lineWidth: palette.style.lineWidth, lineJoin: .round, dash: palette.dash(line.section))
                    )
                }
                // Where the tooltip reads: a guide at the hovered bucket and a dot on each line's value.
                if let pointer, !all.isEmpty {
                    let t = start + Double(pointer.x / geo.size.width) * span
                    let buckets = lines.map { GraphReadout.bucket($0.points, at: t) }
                    if let at = buckets.compactMap({ $0 }).first {
                        Path { p in
                            p.move(to: CGPoint(x: x(at), y: 0))
                            p.addLine(to: CGPoint(x: x(at), y: geo.size.height))
                        }
                        .stroke(palette.textWeak, lineWidth: 1)
                        ForEach(Array(zip(lines, buckets).enumerated()), id: \.offset) { _, pair in
                            if let b = pair.1, b.state != .paused, let v = b.value {
                                Circle().fill(palette.section(pair.0.section)).frame(width: 7, height: 7)
                                    .position(x: x(b), y: y(v))
                            }
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = p
                case .ended: hover = nil
                }
            }
            .anchorPreference(key: GraphTipKey.self, value: .point(pointer ?? .zero)) { anchor in
                guard let pointer, !all.isEmpty else { return nil }
                let t = start + Double(pointer.x / geo.size.width) * span
                guard lines.contains(where: { GraphReadout.bucket($0.points, at: t) != nil }) else { return nil }
                let rows = lines.map {
                    GraphReadout.Row(
                        name: $0.name, color: palette.section($0.section),
                        text: GraphReadout.text(GraphReadout.bucket($0.points, at: t), format: format))
                }
                let when = GraphReadout.ago(Date().timeIntervalSince1970 - t)
                return GraphTip(readout: GraphReadout(when: when, rows: rows), pointer: anchor)
            }
        }
        .background(palette.cardEdge.opacity(0.25), in: .rect(cornerRadius: 3))
    }
}

/// The range every ranged graph shows, as on Windows: 1m to All.
struct RangePicker: View {
    @Binding var range: GraphRange

    var body: some View {
        Picker("Range", selection: $range) {
            ForEach(GraphRange.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
