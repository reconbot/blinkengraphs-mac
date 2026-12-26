import BlinkengraphsCore
import SwiftUI

/// Each rule in the order the Verdict checks it, with the numbers it compared and a sparkline of
/// what it read over the stats window, unfolded under the Verdict as on Windows.
struct RuleWalk: View {
    let monitor: Monitor
    let steps: [RuleStep]
    @Environment(\.palette) private var palette

    var body: some View {
        let window = monitor.windowS
        VStack(alignment: .leading, spacing: 6) {
            // Wraps: with both windows it is wider than the Panel.
            Text(
                "The rules in the order the Verdict checks them, over the last \(window) s (latency: \(monitor.latencyWindowS) s):"
            )
            .font(.caption2)
            .foregroundStyle(palette.textWeak)
            .fixedSize(horizontal: false, vertical: true)
            ForEach(shown) { step in
                Divider()
                row(step, window: window)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: .rect(cornerRadius: palette.style.cornerRadius))
    }

    /// The steps the walk came to. The two before the rules show only when the walk ended there.
    private var shown: [RuleStep] {
        steps.filter { $0.outcome == .fired || $0.outcome != .unreached && ![.measuring, .evidence].contains($0.id) }
    }

    /// The Verdict's color, so the walk reads as part of it.
    private var color: Color { palette.finding(monitor.findings.first) }

    private func row(_ step: RuleStep, window: Int) -> some View {
        let (mark, tint): (String, Color) =
            switch step.outcome {
            case .passed: ("✓", palette.severity(.ok))
            case .skipped, .unreached: ("–", palette.textWeak)
            case .fired where step.finding?.judges == false: ("…", palette.textWeak)
            case .fired: ("!", palette.severity(.warn))
            }
        return HStack(alignment: .top, spacing: 8) {
            Text(mark).fontWeight(.bold).foregroundStyle(tint).frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.check)
                    .font(.callout.weight(step.outcome == .fired ? .semibold : .regular))
                    .foregroundStyle(
                        step.outcome == .fired ? tint : step.outcome == .skipped ? palette.textWeak : palette.text)
                if !step.reads.isEmpty {
                    WalkSpark(
                        lines: step.reads.map { monitor.walkPoints($0, windowS: window) },
                        line: step.outcome == .fired ? tint : palette.textWeak,
                        windowS: window
                    )
                    .frame(height: 10)
                }
                Text(step.detail).font(.caption2).foregroundStyle(palette.textWeak)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Several series on one time axis, the stats window back from now: a line through values, a
/// red tick where every result was lost, a gap where nothing was measured.
private struct WalkSpark: View {
    let lines: [Monitor.WalkLine]
    let line: Color
    let windowS: Int
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { ctx, size in
            let now = lines.first?.now ?? 0
            let start = Double(now - windowS)
            let x = { (p: GraphPoint) in (Double(p.at) + Double(p.width) / 2 - start) / Double(windowS) * size.width }
            // Latency shares one scale, so the network rows compare; a Metric takes its own.
            let latencyTop = lines.filter { $0.latency }.flatMap(\.points).compactMap(\.value).max() ?? 1
            for l in lines {
                let top = l.latency ? latencyTop : l.top ?? (l.points.compactMap(\.value).max() ?? 1)
                var path = Path()
                var open = false
                for p in l.points {
                    switch p.state {
                    case .value:
                        guard let v = p.value else { continue }
                        let pt = CGPoint(x: x(p), y: size.height * (1 - min(max(v / max(top, 1e-9), 0), 1)))
                        if open { path.addLine(to: pt) } else { path.move(to: pt) }
                        open = true
                    case .lost:
                        ctx.fill(
                            Path(CGRect(x: x(p), y: 0, width: 1, height: size.height)), with: .color(palette.severity(.crit)))
                        open = false
                    case .paused:
                        open = false
                    }
                }
                ctx.stroke(path, with: .color(line), lineWidth: 1)
            }
        }
    }
}

extension Monitor {
    /// One series under a rule: its points over the stats window, newest last.
    struct WalkLine {
        var points: [GraphPoint]
        var now: Int
        /// Latency in ms, drawn on the network rows' shared scale.
        var latency: Bool
        /// Full scale for a Metric with a fixed one, as a percentage has.
        var top: Double?
    }

    /// The stats window the Verdict reads (spec defaults.json, `history.recent_window_s`).
    var windowS: Int { SpecResources.defaults.history.recentWindowS }
    /// The shorter one its latencies read.
    var latencyWindowS: Int { SpecResources.defaults.history.latencyWindowS }

    /// The series a rule reads: a network member's latency, or the local Metric the rule judges,
    /// both bucketed by History over one minute, so every row shares one time axis.
    func walkPoints(_ read: RuleStep.Read, windowS: Int) -> WalkLine {
        // The Verdict's own time, so the walk shows what it judged, as a fixture's does.
        let now = Int(network?.now ?? Date().timeIntervalSince1970)
        let local: (String, Double?)? =
            switch read.role {
            case .cpu: ("busy", 100)
            case .memory: ("page_ins", nil)
            case .disk: ("busy", 100)
            case .net: ("up", nil)
            default: nil
            }
        let points =
            local.map { graph(read.probe, series: $0.0, range: .oneMinute, now: now) }
            ?? latency(read.probe, range: .oneMinute, now: now)
        // A Round still waiting for replies would read as loss (spec rules/history.md).
        let shown = points.filter { $0.at >= now - windowS && (local != nil || !$0.provisional) }
        return WalkLine(points: shown, now: now, latency: local == nil, top: local?.1)
    }
}
