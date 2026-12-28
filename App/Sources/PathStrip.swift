import BlinkengraphsCore
import SwiftUI

/// The Path (spec rules/path.md): this Mac, the Gateway, the ISP and the target in one line,
/// drawn in the Panel's Overview. Each segment takes the color of the
/// stop it reaches, so where the loss starts shows where the fault is.
struct PathStrip: View {
    let line: PathLine
    /// The Link the line runs on, under this Mac's name.
    let link: String?
    @Environment(\.palette) private var palette

    var body: some View {
        let stops = line.stops
        let glow = palette.style.glow
        VStack(spacing: 4) {
            Canvas { ctx, size in
                let x = { (i: Int) in size.width * (CGFloat(i) + 0.5) / CGFloat(stops.count) }
                let y = size.height / 2
                for i in stops.indices.dropFirst() {
                    var p = Path()
                    p.move(to: CGPoint(x: x(i - 1), y: y))
                    p.addLine(to: CGPoint(x: x(i), y: y))
                    ctx.stroke(p, with: .color(palette.severity(stops[i].severity).opacity(0.6)), lineWidth: 2)
                }
                ctx.glowing(glow) { ctx in
                    for (i, s) in stops.enumerated() {
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x(i) - 5, y: y - 5, width: 10, height: 10)),
                            with: .color(palette.severity(s.severity)))
                    }
                }
            }
            // Taller by the halo, which a Canvas cuts at its edge, and laid out as if it weren't.
            .frame(height: 12 + 2 * glow).padding(.vertical, -glow)
            HStack(alignment: .top, spacing: 4) {
                ForEach(Array(stops.enumerated()), id: \.offset) { _, s in
                    VStack(spacing: 1) {
                        Text(Self.name(s)).font(.caption.weight(.semibold)).foregroundStyle(palette.text)
                            .glowingToFit()
                        Text(detail(s)).font(.caption2).monospacedDigit().foregroundStyle(palette.textWeak)
                            .glowingToFit(palette.textWeak)
                    }
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stops.map { "\(Self.name($0)) \(detail($0))" }.joined(separator: ", "))
    }

    static func name(_ s: PathLine.Stop) -> String {
        switch s.kind {
        case .device: "This Mac"
        case .gateway: "Gateway"
        case .isp: "ISP"
        case .target: s.label ?? "Internet"
        }
    }

    private func detail(_ s: PathLine.Stop) -> String {
        // The Gateway has none when its silence is no loss.
        guard let loss = s.loss else { return s.kind == .device ? link ?? "" : "ignores ping" }
        return "\(s.rttMs.map { "\(RTT.display($0)) ms" } ?? "—") · \(Format.percent(loss * 100))"
    }
}
