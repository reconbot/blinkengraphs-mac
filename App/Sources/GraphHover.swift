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
