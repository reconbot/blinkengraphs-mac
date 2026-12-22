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
    /// The sweep being read, counted back from the newest.
    var age: Int?
    @Environment(\.palette) private var palette

    var body: some View {
        let style = palette.style
        let weak = palette.textWeak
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
            if let age, age < rtts.count {
                let sweep = rtts.count - 1 - age
                let x = point((sweep, 0)).x
                var guide = Path()
                guide.move(to: CGPoint(x: x, y: 0))
                guide.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(guide, with: .color(weak), lineWidth: 1)
                if let ms = rtts[sweep] {
                    let at = point((sweep, ms))
                    let r = 3.0
                    ctx.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
            }
        }
        // The row's average, best and worst say it in numbers.
        .accessibilityHidden(true)
    }
}

/// The sweep being read across a Hop Trace, counted back from the newest, and the row the
/// pointer is on. Counted back, so it stays under a still pointer as new sweeps arrive.
struct HopReading: Equatable {
    var ttl: Int
    var age: Int

    /// "Latest round", "1 round ago", "12 rounds ago".
    var when: String {
        switch age {
        case 0: "Latest round"
        case 1: "1 round ago"
        default: "\(age) rounds ago"
        }
    }

    /// The sweep under `x` in a graph `width` wide, or nil left of the oldest one.
    static func age(at x: Double, width: Double, sweeps: Int, window: Int) -> Int? {
        guard width > 0, window > 1 else { return nil }
        let age = max(0, Int(((width - x) / width * Double(window - 1)).rounded()))
        return age < sweeps ? age : nil
    }
}

extension HopReading {
    /// The screenshots' stand-in for a pointer, on the table's first Hop with a graph.
    static func preview(_ share: Double?, rows: [HopRow], window: Int) -> HopReading? {
        guard let share, let row = rows.first(where: { $0.addr != nil }) else { return nil }
        return HopReading(ttl: row.ttl, age: Int((1 - share) * Double(window - 1)))
    }

    /// Every Hop's RTT in this sweep, as the other graphs' tooltip lists their lines.
    func readout(_ rows: [HopRow], names: [String: String], color: (HopRow) -> Color) -> GraphReadout {
        GraphReadout(
            when: when,
            rows: rows.compactMap { row in
                guard let addr = row.addr else { return nil }
                // A timed-out sweep and one that skipped this TTL are both absent, so not "lost".
                let rtt = age < row.rtts.count ? row.rtts[row.rtts.count - 1 - age] : nil
                let host = names[addr] ?? addr
                let short = host.count > 30 ? "\(host.prefix(14))…\(host.suffix(15))" : host
                return .init(name: "\(row.ttl)  \(short)", color: color(row), text: rtt.map { Format.ms($0) } ?? "—")
            })
    }
}

extension View {
    /// Makes a Hop's cell read its table: the pointer over any row picks the sweep every row marks
    /// (spec rules/hop-trace.md, "Latency graph"), with `readout` beside the pointer.
    func readsHops(
        _ row: HopRow, window: Int, reading: Binding<HopReading?>, shown: HopReading?, readout: GraphReadout?
    ) -> some View {
        modifier(HopReader(row: row, window: window, reading: reading, shown: shown, readout: readout))
    }
}

private struct HopReader: ViewModifier {
    let row: HopRow
    let window: Int
    @Binding var reading: HopReading?
    let shown: HopReading?
    let readout: GraphReadout?
    @State private var size = CGSize.zero
    @State private var pointer: CGPoint?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) {
                $0.size
            } action: {
                size = $0
            }
            // Half the gap to the next row, so crossing it doesn't drop the reading.
            .contentShape(Rectangle().inset(by: -4))
            .onContinuousHover { phase in
                switch phase {
                case .active(let p) where row.addr != nil:
                    pointer = p
                    reading = HopReading.age(at: p.x, width: size.width, sweeps: row.rtts.count, window: window)
                        .map { HopReading(ttl: row.ttl, age: $0) }
                default:
                    pointer = nil
                    // Only this row's own reading: the next row may have begun its own already.
                    if reading?.ttl == row.ttl { reading = nil }
                }
            }
            .anchorPreference(key: GraphTipKey.self, value: .point(tipPoint)) { anchor in
                guard let readout, shown?.ttl == row.ttl else { return nil }
                return GraphTip(readout: readout, pointer: anchor)
            }
    }

    /// The pointer, or in a screenshot the marked sweep.
    private var tipPoint: CGPoint {
        if let pointer { return pointer }
        let age = Double(shown?.age ?? 0)
        return CGPoint(x: size.width * (1 - age / Double(max(window - 1, 1))), y: size.height / 2)
    }
}

extension EnvironmentValues {
    /// Screenshots only: hover the Hop Traces alone at this share of their width. Under
    /// `graphHoverPreview` every graph is hovered and only the topmost one's tooltip shows.
    @Entry var hopHoverPreview: Double?
}
