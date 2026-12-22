import BlinkengraphsCore
import SwiftUI

/// What a hovered graph reads under the pointer, as Windows' tooltip shows it: when, then each
/// line's value there, which is what was drawn rather than the pointer's height
/// (win crates/panel `hover_values`).
struct GraphReadout: Equatable {
    struct Row: Equatable {
        var name: String
        var color: Color
        var text: String
    }

    var when: String
    var rows: [Row]

    /// The bucket that holds `t`, in seconds since 1970.
    static func bucket(_ points: [GraphPoint], at t: Double) -> GraphPoint? {
        points.first { Double($0.at) <= t && t < Double($0.at + $0.width) }
    }

    /// A bucket as the tooltip names it: a Paused one wasn't measuring, a valueless one was lost.
    static func text(_ point: GraphPoint?, format: (Double) -> String) -> String {
        guard let point else { return "—" }
        if point.state == .paused { return "not measuring" }
        return point.value.map(format) ?? "lost"
    }

    /// "45 s ago", "12 min ago", "3 h ago", "2 d ago", as Windows writes it.
    static func ago(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0))
        switch s {
        case ..<120: return "\(s) s ago"
        case ..<7200: return "\(s / 60) min ago"
        case ..<172_800: return "\(s / 3600) h ago"
        default: return "\(s / 86_400) d ago"
        }
    }
}

extension EnvironmentValues {
    /// Screenshots only: hover every graph at this share of its width, since CI has no pointer.
    @Entry var graphHoverPreview: Double?
}

/// The tooltip itself.
struct GraphReadoutView: View {
    let readout: GraphReadout
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(readout.when).font(.caption2).foregroundStyle(palette.textWeak)
            ForEach(readout.rows.indices, id: \.self) { i in
                let row = readout.rows[i]
                Text("\(row.name)  \(row.text)").font(.caption).monospacedDigit().foregroundStyle(row.color)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(palette.card, in: .rect(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.cardEdge))
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
        .fixedSize()
        .allowsHitTesting(false)
    }
}

/// A hovered graph's readout and where the pointer is, carried up to the view that draws it, so
/// the tooltip can spill past a short graph over whatever is beside it.
struct GraphTip {
    var readout: GraphReadout
    var pointer: Anchor<CGPoint>
}

struct GraphTipKey: PreferenceKey {
    static var defaultValue: GraphTip? { nil }
    static func reduce(value: inout GraphTip?, nextValue: () -> GraphTip?) { value = value ?? nextValue() }
}

extension View {
    /// Draws the readout a graph inside reports, beside the pointer and kept inside this view.
    func graphTips() -> some View {
        overlayPreferenceValue(GraphTipKey.self) { tip in
            GeometryReader { proxy in
                if let tip {
                    let p = proxy[tip.pointer]
                    let right = p.x < proxy.size.width / 2
                    GraphReadoutView(readout: tip.readout)
                        .alignmentGuide(HorizontalAlignment.leading) { d in right ? -(p.x + 14) : d.width - (p.x - 10) }
                        .alignmentGuide(VerticalAlignment.top) { d in
                            // A Hop Trace lists every hop, so the tooltip's own height decides.
                            p.y + 14 + d.height < proxy.size.height ? -(p.y + 14) : d.height - (p.y - 8)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Hover for a graph drawn on a time axis whose right edge is `edge`: the guide, the dots and the
/// readout, laid over a chart that draws each bucket's vertex at its start.
struct GraphHoverLayer: View {
    struct Line {
        var name: String
        var color: Color
        var points: [GraphPoint]
    }

    let lines: [Line]
    /// Where the chart plots, inside the space it's given.
    var plot: (CGSize) -> CGRect = { CGRect(origin: .zero, size: $0) }
    /// The time at the plot's right edge, in seconds since 1970.
    let edge: () -> Double
    let span: Double
    let yMax: Double
    var format: (Double) -> String = { Format.ms($0) }
    @State private var hover: CGPoint?
    @Environment(\.graphHoverPreview) private var preview
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { geo in
            let rect = plot(geo.size)
            let pointer = hover ?? preview.map { CGPoint(x: rect.minX + rect.width * $0, y: rect.midY) }
            let edge = edge()
            let x = { (t: Double) in rect.maxX - CGFloat((edge - t) / max(span, 1)) * rect.width }
            let y = { (v: Double) in rect.maxY - CGFloat(min(v, yMax) / max(yMax, 1e-9)) * rect.height }
            let t = pointer.map { edge - Double((rect.maxX - $0.x) / max(rect.width, 1)) * span }
            let buckets = lines.map { line in t.flatMap { GraphReadout.bucket(line.points, at: $0) } }
            ZStack {
                Color.clear
                if let at = buckets.compactMap({ $0 }).first {
                    Path { p in
                        p.move(to: CGPoint(x: x(Double(at.at)), y: rect.minY))
                        p.addLine(to: CGPoint(x: x(Double(at.at)), y: rect.maxY))
                    }
                    .stroke(palette.textWeak, lineWidth: 1)
                    ForEach(Array(zip(lines, buckets).enumerated()), id: \.offset) { _, pair in
                        if let b = pair.1, b.state != .paused, let v = b.value {
                            Circle().fill(pair.0.color).frame(width: 7, height: 7).position(x: x(Double(b.at)), y: y(v))
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = rect.contains(p) ? p : nil
                case .ended: hover = nil
                }
            }
            .anchorPreference(key: GraphTipKey.self, value: .point(pointer ?? .zero)) { anchor in
                guard let t, buckets.contains(where: { $0 != nil }) else { return nil }
                let rows = zip(lines, buckets).map {
                    GraphReadout.Row(name: $0.name, color: $0.color, text: GraphReadout.text($1, format: format))
                }
                return GraphTip(readout: GraphReadout(when: GraphReadout.ago(edge - t), rows: rows), pointer: anchor)
            }
        }
    }
}
