// Ported from the iOS app's screen (reconbot/blinkengraphs-ios), so both lay out the spec's
// Network View the same way (docs/adr/0012). Nested in `NetworkWindow`: the Panel has its own
// Card, LatencyCard and Sparkline.
import BlinkengraphsCore
import Charts
import SwiftUI

extension GraphRange {
    /// Gridlines, counted back from now: the step of the shortest fixed range that covers `span`.
    static func axisStep(span: Double) -> Double {
        switch span {
        case ...60: 20
        case ...900: 300
        case ...3600: 900
        case ...86_400: 21_600
        default: 86_400 * max(1, (span / 86_400 / 7).rounded(.up))
        }
    }
}

extension NetworkWindow {
    /// One graphed Probe's line (ProbeLayout), drawn from one source per range
    /// (spec rules/history.md, "Graph ranges").
    struct Series: Identifiable {
        var probe: Probe
        var color: Color
        /// The legend's name: the Probe's label, or in Compare the label and its Link
        /// ("Cloudflare IPv4 · Wi-Fi").
        var label: String
        var link: BlinkengraphsCore.Link
        /// One per bucket with results or Paused, oldest first; a point's time is its bucket's start.
        var points: [GraphPoint]
        /// The graphs' right edge, which moves every refresh; buckets don't.
        var now: Double
        var span: Double
        var id: String { label }

        /// A point's time against `now`: negative seconds, sliding left as time passes.
        func x(_ p: GraphPoint) -> Double { Double(p.at) - now }

        /// The closed points as runs (rules/history.md, "Drawing"): a run breaks at a bucket with no
        /// point, a Paused one, and one whose results were all lost, so an outage is a gap in every
        /// graph of this series. The provisional edge, which can still change, is apart.
        var runs: (closed: [[(t: Double, v: Double)]], provisional: (t: Double, v: Double)?) {
            var runs: [[(t: Double, v: Double)]] = []
            var run: [(t: Double, v: Double)] = []
            var provisional: (t: Double, v: Double)?
            var end = Int.min
            for p in points {
                if p.at > end || p.state != .value || p.provisional, !run.isEmpty {
                    runs.append(run)
                    run = []
                }
                end = p.at + p.width
                guard p.state == .value, let v = p.value else { continue }
                if p.provisional { provisional = (Double(p.at), v) } else { run.append((Double(p.at), v)) }
            }
            if !run.isEmpty { runs.append(run) }
            return (runs, provisional)
        }

        /// Over the whole range, for the legend, in the chosen aggregate.
        var summary: Double?
        var aggregate: Aggregate
        var loss: Double

        /// The span every series of `range` shares, so All lines up across Probes: from the
        /// oldest A3 Row to now, at least a day.
        static func span(_ d: Dashboard, range: GraphRange) -> Double {
            if let span = range.span { return Double(span) }
            let oldest = d.history?.oldestDay.map(Double.init) ?? d.now
            return max(86_400, d.now - oldest)
        }

        /// One line per graphed Probe on `link` (the default-route Link when nil); with `compare`,
        /// the first internet Probe on every measured Link instead, one color per Link (ADR 0014).
        static func all(
            _ d: Dashboard, range: GraphRange, palette: Palette, aggregate: Aggregate,
            link: BlinkengraphsCore.Link? = nil, compare: Bool = false
        ) -> [Series] {
            guard let history = d.history else { return [] }
            let span = span(d, range: range)
            let now = Int(d.now.rounded(.down))
            func line(_ probe: Probe, on link: BlinkengraphsCore.Link, color: Color, label: String) -> Series? {
                let source = history.source(HistoryKey(link: link, probe: probe))
                let points = Graph.points(range, now: now, source: source, aggregate: aggregate)
                guard points.contains(where: { $0.state != .paused }) else { return nil }
                let summary = Graph.summary(range, now: now, source: source, aggregate: aggregate)
                return Series(
                    probe: probe, color: color, label: label, link: link, points: points,
                    now: d.now, span: span, summary: summary.value, aggregate: aggregate, loss: summary.loss)
            }
            if compare {
                guard let primary = d.primary else { return [] }
                let links = d.links.isEmpty ? [d.path.link] : d.links.map(\.link)
                return links.compactMap { l in
                    line(primary.probe, on: l, color: palette.color(l.colorToken), label: "\(primary.name) · \(l.displayName)")
                }
            }
            let link = link ?? d.path.link
            let graphed = d.layout.graphed
            return graphed.compactMap { entry in
                // Two Probes of one host share its label; what they send tells them apart.
                let shared = graphed.filter { $0.label == entry.label }.count > 1
                return line(
                    entry.probe, on: link, color: palette.series(entry.slot),
                    label: shared ? "\(entry.name) · \(entry.kind)" : entry.name)
            }
        }

        /// When the default-route Link changed within the span, and to what, for markers on ranges
        /// drawn from Raw. The name tells a data-SIM switch from a switch to Wi-Fi.
        static func routeChanges(_ d: Dashboard, range: GraphRange) -> [RouteMarker] {
            guard range.level == 0, let span = range.span, let history = d.history else { return [] }
            return history.routes.dropFirst().map { RouteMarker(at: Double($0.at), to: $0.link?.markerName ?? "Offline") }
                .filter { $0.at > d.now - Double(span) }
        }
    }

    /// A dashed line where the default-route Link changed, labelled with what it changed to.
    struct RouteMarker: Sendable {
        var at: Double
        var to: String
    }

    // MARK: - Latency

    struct LatencyCard: View {
        let dashboard: Dashboard
        let series: [Series]
        @Binding var range: GraphRange
        /// Off while scrolling: the chart holds still under the finger.
        let animate: Bool
        /// The Link charted when not comparing.
        var link: BlinkengraphsCore.Link? = nil
        var compare: Binding<Bool>? = nil
        @State private var hidden: Set<String> = []
        @Environment(\.palette) private var palette

        var body: some View {
            let all = series
            let shown = all.filter { !hidden.contains($0.label) }
            // The Verdict's severity shows as the latency card's left edge (spec tokens/README.md).
            let worst = dashboard.diagnosticsOff ? nil : dashboard.findings.map(\.severity).min()
            Card(title: "Latency", accent: worst.map(palette.severity) ?? palette.color("color.section.latency")) {
                RangePicker(range: $range)
            } content: {
                if let compare, dashboard.links.count > 1 {
                    Picker("Chart", selection: compare) {
                        Text(link?.displayName ?? "This network").tag(false)
                        Text("Compare networks").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(.selection, trigger: compare.wrappedValue)
                }
                LatencyChart(
                    series: shown, now: dashboard.now, span: Series.span(dashboard, range: range),
                    label: range.rawValue, animate: animate && dashboard.live,
                    markers: Series.routeChanges(dashboard, range: range)
                )
                .frame(height: 190)
                .overlay {
                    if all.isEmpty {
                        Text(dashboard.path.satisfied ? "Collecting…" : "Paused: no network path")
                            .font(.footnote).foregroundStyle(palette.textWeak)
                    }
                }
                VStack(spacing: 2) {
                    ForEach(all) { s in
                        LegendRow(
                            series: s, jitter: s.link == dashboard.path.link ? dashboard.stats[s.probe]?.jitterMs : nil,
                            hidden: hidden.contains(s.label)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.smooth) {
                                if hidden.remove(s.label) == nil { hidden.insert(s.label) }
                            }
                        }
                        .sensoryFeedback(.selection, trigger: hidden.contains(s.label))
                    }
                }
            }
        }
    }

    /// The gping-style chart, drawn with Canvas. A TimelineView moves the right edge with the clock,
    /// so every point scrolls at one speed, frame by frame, however often data arrives. Swift Charts
    /// animated mark by mark instead: points changed identity as gaps scrolled off and flew in and
    /// out, and each 1 s animation stalled when a refresh took longer.
    private struct LatencyChart: View {
        let series: [Series]
        /// When the data was taken.
        let now: Double
        let span: Double
        let label: String
        /// Scroll with the clock; off while the user scrolls and for fixed demo data.
        let animate: Bool
        /// Where the default-route Link changed (spec rules/history.md, "Graph ranges").
        var markers: [RouteMarker] = []
        @Environment(\.palette) private var palette

        var body: some View {
            // The area under a line is filled only when it is the one line shown: several fills hide each other.
            let frame = ChartFrame(
                lines: lines, paused: paused, loss: worstLoss, markers: markers, yMax: yMax, span: span,
                firstAt: series.compactMap { $0.points.first?.at }.min().map(Double.init),
                grid: palette.cardEdge, weak: palette.textWeak, lossColor: palette.loss,
                lineWidth: palette.lineWidth, dash: palette.dash("latency"), glow: palette.style.glow,
                fill: series.count == 1 ? palette.style.fillOpacity : 0)
            let now = now
            let animate = animate
            // About a pixel of movement per frame: 30 fps for 1m, rarely for 7d. SwiftUI may run this
            // TimelineView and its Canvas on its async-render thread rather than the main actor, so
            // both closures are @Sendable and read only `frame`; main-actor closures trap there.
            TimelineView(.animation(minimumInterval: max(1.0 / 30, span / 600), paused: !animate)) { @Sendable context in
                // Live data is stamped with the clock, so it never runs ahead of the edge.
                let edge = animate ? max(context.date.timeIntervalSince1970, now) : now
                Canvas { @Sendable ctx, size in frame.draw(&ctx, size: size, edge: edge) }
            }
            .accessibilityElement()
            .accessibilityLabel("Latency over \(label == "All" ? "all history" : "the last \(label)")")
            .overlay {
                GraphHoverLayer(
                    lines: series.map { .init(name: $0.label, color: $0.color, points: $0.points) },
                    plot: {
                        CGRect(
                            x: ChartFrame.leading, y: 4, width: max(1, $0.width - ChartFrame.leading),
                            height: max(1, $0.height - ChartFrame.bottom - 4))
                    },
                    edge: { animate ? max(Date().timeIntervalSince1970, now) : now }, span: span, yMax: yMax)
            }
        }

        private var lines: [ChartLine] {
            series.map { s in
                let runs = s.runs
                return ChartLine(color: s.color, runs: runs.closed, provisional: runs.provisional)
            }
        }

        private var paused: [(start: Double, width: Double)] {
            Set(series.flatMap { $0.points.filter { $0.state == .paused }.map { [$0.at, $0.width] } })
                .map { (Double($0[0]), Double($0[1])) }
        }

        private var worstLoss: [(start: Double, width: Double, loss: Double)] {
            var worst: [Int: (width: Int, loss: Double)] = [:]
            for s in series {
                for p in s.points where (p.loss ?? 0) > 0 {
                    worst[p.at] = (p.width, max(worst[p.at]?.loss ?? 0, p.loss!))
                }
            }
            return worst.map { (Double($0.key), Double($0.value.width), $0.value.loss) }
        }

        /// Room above the busiest line, ignoring its rarest spikes; a round number, so the scale
        /// changes only when the data crosses one.
        private var yMax: Double {
            let values = series.flatMap { $0.points.compactMap(\.value) }.sorted()
            guard !values.isEmpty else { return 50 }
            let p98 = values[Int(Double(values.count - 1) * 0.98)]
            return GraphScale.niceCeiling(max(10, p98 * 1.15))
        }
    }

    /// One Probe's line, as LatencyChart draws it.
    private struct ChartLine: Sendable {
        var color: Color
        var runs: [[(t: Double, v: Double)]]
        var provisional: (t: Double, v: Double)?
    }

    /// Everything LatencyChart draws, computed on the main actor, so drawing needs nothing else and
    /// can run on whichever thread SwiftUI renders the Canvas.
    private struct ChartFrame: Sendable {
        var lines: [ChartLine]
        var paused: [(start: Double, width: Double)]
        var loss: [(start: Double, width: Double, loss: Double)]
        /// Where the default-route Link changed (spec rules/history.md, "Graph ranges").
        var markers: [RouteMarker]
        var yMax: Double
        var span: Double
        /// The first point; before it there is no data (rules/history.md, "Drawing").
        var firstAt: Double?
        var grid: Color
        var weak: Color
        var lossColor: Color
        /// The Theme's Style (spec tokens/README.md, "Style").
        var lineWidth: CGFloat
        var dash: [CGFloat]
        var glow: Double
        var fill: Double

        static let leading: CGFloat = 30, bottom: CGFloat = 18

        func draw(_ ctx: inout GraphicsContext, size: CGSize, edge: Double) {
            let plot = CGRect(
                x: Self.leading, y: 4, width: max(1, size.width - Self.leading),
                height: max(1, size.height - Self.bottom - 4))
            drawGrid(&ctx, plot, yMax: yMax)
            var clipped = ctx
            clipped.clip(to: Path(plot))
            let x = { (t: Double) in plot.maxX - CGFloat((edge - t) / span) * plot.width }
            let y = { (v: Double) in plot.maxY - CGFloat(min(v, yMax) / yMax) * plot.height }
            // Before the first point there is no data (rules/history.md, "Drawing").
            if let first = firstAt, first > edge - span {
                clipped.fill(
                    Path(CGRect(x: plot.minX, y: plot.minY, width: x(first) - plot.minX, height: plot.height)),
                    with: .color(grid.opacity(0.35)))
            }
            // Paused: not measuring, never loss. A Pause is machine-wide, so every line shares it.
            for (start, width) in paused {
                let band = CGRect(
                    x: x(start), y: plot.minY, width: max(1, x(start + width) - x(start)), height: plot.height)
                clipped.fill(
                    Path(band),
                    with: .color(grid.opacity(0.7)))
            }
            var lastLabel = -CGFloat.infinity
            for m in markers {
                let mx = x(m.at)
                var line = Path()
                line.move(to: CGPoint(x: mx, y: plot.minY))
                line.addLine(to: CGPoint(x: mx, y: plot.maxY))
                clipped.stroke(line, with: .color(weak), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                // Close switches would print over each other; the first one's name stands for the run.
                guard mx >= plot.minX, mx <= plot.maxX, mx - lastLabel > 56 else { continue }
                lastLabel = mx
                // Right of the line, or left of it near the right edge, so "now" doesn't clip it.
                let right = mx < plot.maxX - 56
                clipped.draw(
                    clipped.resolve(Text(m.to).font(.caption2).foregroundStyle(weak)),
                    at: CGPoint(x: mx + (right ? 3 : -3), y: plot.minY + 1), anchor: right ? .topLeading : .topTrailing)
            }
            // Loss along the floor, one tick per bucket at its worst Probe's loss.
            for (start, width, l) in loss {
                let r = CGRect(
                    x: x(start), y: plot.maxY - plot.height * 0.06,
                    width: max(1, x(start + width) - x(start)), height: plot.height * 0.06)
                clipped.fill(Path(r), with: .color(lossColor.opacity(0.25 + 0.75 * min(1, l * 2.5))))
            }
            for line in lines {
                // The provisional edge can still change: drawn hollow.
                if let p = line.provisional {
                    let c = CGPoint(x: x(p.t), y: y(p.v))
                    clipped.stroke(
                        Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)),
                        with: .color(line.color), lineWidth: max(1, lineWidth * 0.75))
                }
                for run in line.runs {
                    if run.count == 1, let p = run.first {
                        let c = CGPoint(x: x(p.t), y: y(p.v))
                        let dot = CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)
                        clipped.fill(Path(ellipseIn: dot), with: .color(line.color))
                        continue
                    }
                    var path = Path()
                    for (i, p) in run.enumerated() {
                        let pt = CGPoint(x: x(p.t), y: y(p.v))
                        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                    }
                    let stroke = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dash)
                    if fill > 0, let first = run.first, let last = run.last {
                        var area = path
                        area.addLine(to: CGPoint(x: x(last.t), y: plot.maxY))
                        area.addLine(to: CGPoint(x: x(first.t), y: plot.maxY))
                        area.closeSubpath()
                        clipped.fill(area, with: .color(line.color.opacity(fill)))
                    }
                    if glow > 0 {
                        // A halo in the line's own color.
                        var halo = clipped
                        halo.addFilter(.blur(radius: glow))
                        halo.stroke(path, with: .color(line.color), style: stroke)
                    }
                    clipped.stroke(path, with: .color(line.color), style: stroke)
                }
            }
        }

        /// Fixed gridlines: ages are measured back from the edge, so they hold still as data scrolls.
        private func drawGrid(_ ctx: inout GraphicsContext, _ plot: CGRect, yMax: Double) {
            let shading = GraphicsContext.Shading.color(grid)
            let step = GraphScale.niceCeiling(yMax / 4)
            var v = 0.0
            while v <= yMax + 0.001 {
                let y = plot.maxY - CGFloat(v / yMax) * plot.height
                ctx.stroke(
                    Path {
                        $0.move(to: CGPoint(x: plot.minX, y: y))
                        $0.addLine(to: CGPoint(x: plot.maxX, y: y))
                    },
                    with: shading, lineWidth: 0.5)
                ctx.draw(
                    // A step of 2.5 makes 2.5 and 7.5, which `Int` would label 2 and 7.
                    Text(v.formatted(.number.precision(.fractionLength(0...1)))).font(.caption2).foregroundStyle(weak),
                    at: CGPoint(x: plot.minX - 4, y: y), anchor: .trailing)
                v += step
            }
            let ageStep = GraphRange.axisStep(span: span)
            var age = 0.0
            while age <= span + 0.001 {
                let x = plot.maxX - CGFloat(age / span) * plot.width
                ctx.stroke(
                    Path {
                        $0.move(to: CGPoint(x: x, y: plot.minY))
                        $0.addLine(to: CGPoint(x: x, y: plot.maxY))
                    },
                    with: shading, style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                ctx.draw(
                    Text(axisLabel(-age)).font(.caption2).foregroundStyle(weak),
                    at: CGPoint(x: x, y: plot.maxY + 3),
                    anchor: age == 0 ? .topTrailing : age >= span - 0.001 ? .topLeading : .top)
                age += ageStep
            }
        }

        /// In the unit of the range's gridline step, so 7d reads -1d, not -24h.
        private func axisLabel(_ s: Double) -> String {
            let a = -s
            if a == 0 { return "now" }
            switch GraphRange.axisStep(span: span) {
            case ..<60: return "-\(Int(a))s"
            case ..<3600: return "-\(Int(a / 60))m"
            case ..<86_400: return "-\(Int(a / 3600))h"
            default: return "-\(Int(a / 86_400))d"
            }
        }
    }

    private struct LegendRow: View {
        let series: Series
        let jitter: Double?
        let hidden: Bool
        @Environment(\.palette) private var palette

        var body: some View {
            HStack(spacing: 8) {
                Circle().fill(hidden ? Color.clear : series.color)
                    .overlay(Circle().strokeBorder(series.color, lineWidth: 1.5))
                    .frame(width: 9, height: 9)
                Text(series.label)
                    .foregroundStyle(hidden ? palette.textWeak : palette.text)
                    // Shrink before cutting: "Cloudflar…v4 · HTTPS" loses the name that tells lines apart.
                    .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
                Spacer(minLength: 6)
                Text("\(series.aggregate.label) \(ms(series.summary)) ms").foregroundStyle(palette.text)
                Text(percent(series.loss))
                    .foregroundStyle(percent(series.loss) != "0%" ? palette.loss : palette.textWeak)
                    .frame(width: 38, alignment: .trailing)
                Text(jitter.map { "±\(ms($0))" } ?? "")
                    .foregroundStyle(palette.textWeak)
                    .frame(width: 44, alignment: .trailing)
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .padding(.vertical, 3)
            .opacity(hidden ? 0.6 : 1)
        }
    }

    struct RangePicker: View {
        @Binding var range: GraphRange
        @Environment(\.palette) private var palette

        var body: some View {
            HStack(spacing: 2) {
                ForEach(GraphRange.allCases) { r in
                    Button(r.rawValue) { withAnimation(.smooth) { range = r } }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(range == r ? palette.accentText : palette.textWeak)
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        // The selected range is filled in the Theme's accent (spec tokens/README.md).
                        .background {
                            if range == r { RoundedRectangle(cornerRadius: palette.cardRadius / 2).fill(palette.accent) }
                        }
                }
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: range)
        }
    }

    // MARK: - Probes

    /// The Probes that time a round trip, one card per label: "Cloudflare IPv4" holds its ICMP and
    /// its HTTPS Probe.
    struct ProbeGrid: View {
        struct Group: Identifiable {
            var entries: [ProbeLayout.Entry]
            var id: String { entries[0].label }
        }

        let dashboard: Dashboard
        let series: [Series]

        /// Probes that have reported or said why they sent nothing, grouped by label in layout order.
        static func groups(_ d: Dashboard) -> [Group] {
            var out: [Group] = []
            for entry in d.layout.cards where d.stats[entry.probe] != nil || d.notSent[entry.probe] != nil {
                if let i = out.firstIndex(where: { $0.id == entry.label }) {
                    out[i].entries.append(entry)
                } else {
                    out.append(Group(entries: [entry]))
                }
            }
            return out
        }

        var body: some View {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
                ForEach(Self.groups(dashboard)) { group in
                    ProbeCard(
                        entries: group.entries, dashboard: dashboard,
                        series: series.first { s in group.entries.contains { $0.probe == s.probe } })
                }
            }
        }
    }

    private struct ProbeCard: View {
        private var aggregate: Aggregate { SpecResources.defaults.readoutAggregate }
        let entries: [ProbeLayout.Entry]
        let dashboard: Dashboard
        let series: Series?
        @Environment(\.palette) private var palette

        init(entries: [ProbeLayout.Entry], dashboard: Dashboard, series: Series?) {
            self.entries = entries
            self.dashboard = dashboard
            self.series = series
        }

        var body: some View {
            // The first Probe with stats leads the card.
            let lead = entries.first { dashboard.stats[$0.probe] != nil }?.probe
            let leadStats = lead.flatMap { dashboard.stats[$0] }
            let leadValue = lead.flatMap { shown($0) }
            let accent = series?.color ?? palette.series(entries[0].slot)
            Card(title: entries[0].name, accent: accent) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(ms(leadValue))
                        .font(.system(size: 30, weight: .semibold, design: palette.design))
                        .foregroundStyle(palette.text)
                        // p95 values reach three digits; shrink rather than wrap beside the loss badge.
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    // The shown latency names its aggregate unless it is the median (rules/probe-stats.md).
                    Text(aggregate == .p50 ? "ms" : "ms \(aggregate.label)").font(.caption).foregroundStyle(palette.textWeak)
                    Spacer()
                    if let loss = leadStats?.loss, loss > 0 {
                        Text(percent(loss))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(palette.loss)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(palette.loss.opacity(0.15)))
                    }
                }
                .monospacedDigit()
                if entries[0].probe.isGateway, let gw = dashboard.path.gateway {
                    Text(gw).font(.caption).foregroundStyle(palette.textWeak).lineLimit(1).padding(.top, -8)
                }
                if let series { Sparkline(series: series).frame(height: 34) }
                VStack(spacing: 4) {
                    ForEach(entries) { entry in
                        HStack {
                            Text(entry.kind).foregroundStyle(palette.textWeak)
                            Spacer()
                            value(entry.probe)
                        }
                    }
                }
                .font(.caption)
                .monospacedDigit()
            }
            .animation(.smooth, value: leadValue)
        }

        @ViewBuilder private func value(_ p: Probe) -> some View {
            if let why = dashboard.notSent[p] {
                // Not a failure: it sent nothing (spec rules/probe.md, "Results").
                switch why {
                case .denied: Text("LAN denied").foregroundStyle(palette.severity(.warn))
                case .unresolved: Text("No address").foregroundStyle(palette.severity(.warn))
                case .unreachable: Text("No route").foregroundStyle(palette.textWeak)
                }
            } else if let s = dashboard.stats[p] {
                HStack(spacing: 6) {
                    if s.loss > 0 { Text(percent(s.loss)).foregroundStyle(palette.loss) }
                    Text("\(ms(shown(p))) ms").foregroundStyle(palette.text)
                }
            }
        }

        /// spec rules/probe-stats.md, "Shown latency": the chosen aggregate of the Probe's window.
        private func shown(_ p: Probe) -> Double? {
            guard let stats = dashboard.stats[p] else { return nil }
            return ShownLatency.value(
                dashboard.window[p] ?? [], stats: stats, aggregate: aggregate, now: dashboard.now,
                windowSeconds: dashboard.windowSeconds(p))
        }
    }

    /// The card's small graph. It breaks where the Latency chart does, so an outage is a gap in
    /// both; one unbroken line across lost Rounds read as a network that stayed up.
    private struct Sparkline: View {
        struct Dot: Identifiable {
            var run: Int
            var t: Double
            var v: Double
            var id: Double { t }
        }

        let series: Series
        @Environment(\.palette) private var palette

        var body: some View {
            // The Theme's fill, fading to nothing at the floor; 0 draws none.
            let fill = min(1, palette.style.fillOpacity * 2)
            let runs = series.runs.closed
            let dots = runs.enumerated().flatMap { i, run in run.map { Dot(run: i, t: $0.t - series.now, v: $0.v) } }
            let top = GraphScale.niceCeiling(max(dots.map(\.v).max() ?? 1, 1) * 1.1)
            Chart(dots) { p in
                if runs[p.run].count == 1 {
                    PointMark(x: .value("t", p.t), y: .value("ms", p.v))
                        .foregroundStyle(series.color).symbolSize(16)
                } else {
                    AreaMark(x: .value("t", p.t), y: .value("ms", p.v), series: .value("run", p.run), stacking: .unstacked)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [series.color.opacity(fill), series.color.opacity(0)],
                                startPoint: .top, endPoint: .bottom)
                        )
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("t", p.t), y: .value("ms", p.v), series: .value("run", p.run))
                        .foregroundStyle(series.color)
                        .lineStyle(StrokeStyle(lineWidth: palette.style.lineWidth, dash: palette.dash("latency")))
                        .interpolationMethod(.monotone)
                }
            }
            .chartXScale(domain: -series.span...0)
            .chartPlotStyle { $0.clipped() }
            // No scroll animation: six sparklines gliding every second cost more than they showed.
            .chartYScale(domain: 0...top)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .accessibilityHidden(true)
            .overlay {
                GraphHoverLayer(
                    lines: [.init(name: series.label, color: series.color, points: series.points)],
                    edge: { series.now }, span: series.span, yMax: top)
            }
        }
    }

    // MARK: - Hop Trace

    struct HopTraceCard: View {
        /// The trace Probe's label.
        let title: String
        let rows: [HopRow]
        let names: [String: String]
        @State private var reading: HopReading?
        @Environment(\.hopHoverPreview) private var preview
        @Environment(\.palette) private var palette

        var body: some View {
            // Runs of silent hops fold into one line (spec rules/hop-trace.md, "Silent hops").
            let lines = HopTrace.foldingSilentHops(rows)
            let top = HopTrace.latencyTop(rows)
            let window = SpecResources.defaults.hopTrace.hopWindow
            let shown = reading ?? HopReading.preview(preview, rows: rows, window: window)
            Card(title: "Hop Trace", accent: palette.color("color.section.network")) {
                Text(title).font(.caption).foregroundStyle(palette.textWeak).lineLimit(1).truncationMode(.middle)
            } content: {
                Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
                    GridRow {
                        Text("#")
                        Text("Host").gridColumnAlignment(.leading)
                        Text("Loss")
                        Text("Avg")
                        Text("Best")
                        Text("Wrst")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(palette.textWeak)
                    ForEach(lines, id: \.ttl) { line in
                        switch line {
                        case .hop(let row):
                            GridRow {
                                Text("\(row.ttl)").foregroundStyle(palette.textWeak)
                                host(row, top: top, window: window, shown: shown)
                                Text(row.addr == nil ? "" : percent(row.loss))
                                    .foregroundStyle(row.loss > 0 ? palette.loss : palette.textWeak)
                                Text(ms(row.avgMs))
                                Text(ms(row.bestMs))
                                Text(ms(row.worstMs))
                            }
                            .foregroundStyle(palette.text)
                        case .silent(let ttls):
                            GridRow {
                                Text("hops \(ttls.lowerBound)–\(ttls.upperBound) · no reply")
                                    .foregroundStyle(palette.textWeak)
                                    .gridCellColumns(6)
                                    .gridCellAnchor(.leading)
                            }
                        }
                    }
                }
                .font(.caption)
                .monospacedDigit()
                Text("Each graph: last \(window) rounds, 0–\(ms(top)) ms")
                    .font(.caption2).foregroundStyle(palette.textWeak)
            }
        }

        private func color(_ row: HopRow) -> Color {
            row.loss > 0 ? palette.loss : palette.color("color.section.network")
        }

        /// Like mtr: the name when reverse DNS has one, the address beneath it, and its latency graph.
        private func host(_ row: HopRow, top: Double, window: Int, shown: HopReading?) -> some View {
            let name = row.addr.flatMap { names[$0] }
            return VStack(alignment: .leading, spacing: 2) {
                Text(name ?? row.addr ?? "no reply")
                    .foregroundStyle(row.addr == nil ? palette.textWeak : palette.text)
                    .lineLimit(1).truncationMode(.middle)
                if name != nil, let addr = row.addr {
                    Text(addr).font(.caption2).foregroundStyle(palette.textWeak).lineLimit(1).truncationMode(.middle)
                }
                if row.addr != nil {
                    HopLatencyGraph(
                        rtts: row.rtts, top: top, window: window,
                        color: color(row),
                        age: shown?.age
                    )
                    .frame(height: 16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .readsHops(
                row, window: window, reading: $reading, shown: shown,
                readout: shown?.readout(rows, names: names, color: color))
        }
    }

    // MARK: - Networks

    /// Every Link the app can see: the one carrying your traffic first, each with its own state.
    /// Clicking one charts it.
    struct NetworksCard: View {
        let dashboard: Dashboard
        let selected: BlinkengraphsCore.Link
        let compare: Bool
        let select: (BlinkengraphsCore.Link) -> Void
        @Environment(\.palette) private var palette

        var body: some View {
            Card(title: "Networks", accent: palette.color("color.section.network")) {
                EmptyView()
            } content: {
                VStack(spacing: 0) {
                    ForEach(Array(dashboard.links.enumerated()), id: \.offset) { i, state in
                        if i > 0 { Divider().overlay(palette.cardEdge) }
                        row(state, isDefault: i == 0)
                    }
                }
            }
        }

        private func row(_ state: Measurements.LinkState, isDefault: Bool) -> some View {
            let lead = state.findings.min { $0.severity < $1.severity }
            let gateway = state.stats.first { $0.key.isGateway }?.value
            let primary = dashboard.primary.flatMap { state.stats[$0.probe] }
            let loss = state.stats.values.map(\.loss).max() ?? 0
            let chosen = !compare && state.link == selected
            return Button {
                select(state.link)
            } label: {
                HStack(spacing: 10) {
                    Circle().fill(state.stats.isEmpty ? palette.textWeak : palette.severity(lead?.severity ?? .ok))
                        .frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            // The name is laid out first; a wide Theme font cut it to "Wi…" beside the capsule.
                            // Not fixedSize: that cut the line under it short ("All cle…").
                            Text(state.link.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                                .lineLimit(1).layoutPriority(1)
                            // With no network up there is no traffic to carry.
                            if isDefault && state.link.interface != "none" {
                                // One line that shrinks: squeezed by the figures, the capsule wrapped onto two.
                                Text("your traffic").font(.caption2.weight(.medium)).foregroundStyle(palette.textWeak)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .overlay(Capsule().strokeBorder(palette.cardEdge))
                            }
                        }
                        Text(state.stats.isEmpty ? "Measuring…" : lead?.domain == .clear ? "All clear" : lead?.headline ?? "")
                            .font(.caption).foregroundStyle(palette.textWeak).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    figure(gateway?.rttMs, "gateway")
                    figure(primary?.rttMs, "internet")
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(percent(loss)).foregroundStyle(loss > 0 ? palette.loss : palette.text)
                        Text("loss").font(.caption2).foregroundStyle(palette.textWeak)
                    }
                    .font(.caption.monospacedDigit())
                    .frame(width: 40, alignment: .trailing)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(chosen ? palette.cardEdge.opacity(0.6) : .clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(state.link.displayName)\(isDefault ? ", your traffic" : ""): \(lead?.headline ?? "measuring")")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }

        private func figure(_ value: Double?, _ caption: String) -> some View {
            VStack(alignment: .trailing, spacing: 1) {
                Text(ms(value)).foregroundStyle(palette.text)
                // A monospaced Theme font broke "internet" across two lines at this width.
                Text(caption).font(.caption2).foregroundStyle(palette.textWeak).lineLimit(1).minimumScaleFactor(0.6)
            }
            .font(.caption.monospacedDigit())
            .frame(width: 48, alignment: .trailing)
        }
    }
}
