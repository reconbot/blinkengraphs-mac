import BlinkengraphsCore
import SwiftUI

/// A Hop's latency over the last sweeps (spec rules/hop-trace.md, "Latency graph"): the same
/// sweep sits at the same x, and the same RTT at the same height, in every row of the table.
struct HopLatencyGraph: View {
    let rtts: [Double?]
    /// The top of the table's one scale, in ms.
    let top: Double
    /// Sweeps across the full width.
    let window: Int
    let color: Color
    @Environment(\.palette) private var palette

    var body: some View {
        let style = palette.style
        Canvas { ctx, size in
            let width = min(style.lineWidth, 1.5)
            // Half a line in from each edge, so a peak and the newest dot aren't cut.
            let step = (size.width - width) / Double(max(window - 1, 1))
            let point = { (p: (sweep: Int, ms: Double)) in
                CGPoint(
                    x: size.width - width / 2 - Double(rtts.count - 1 - p.sweep) * step,
                    y: size.height - width / 2 - (size.height - width) * min(p.ms / top, 1))
            }
            for run in HopTrace.latencyRuns(rtts) {
                let points = run.map(point)
                guard points.count > 1 else {
                    let dot = CGRect(x: points[0].x - width, y: points[0].y - width, width: width * 2, height: width * 2)
                    ctx.fill(Path(ellipseIn: dot), with: .color(color))
                    continue
                }
                var line = Path()
                line.addLines(points)
                var area = line
                area.addLine(to: CGPoint(x: points[points.count - 1].x, y: size.height))
                area.addLine(to: CGPoint(x: points[0].x, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .color(color.opacity(style.fillOpacity)))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
        }
        // The row's average, best and worst say it in numbers.
        .accessibilityHidden(true)
    }
}
