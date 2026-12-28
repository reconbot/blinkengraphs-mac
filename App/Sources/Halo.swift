import SwiftUI

/// The Style's glow (spec tokens/README.md, "Style"): a halo in the mark's own color, from a tight
/// blur and a wide one. One blur wide enough to see leaves a thin line's halo too faint.
enum Halo {
    static let blurs = [0.5, 0.2]
}

extension GraphicsContext {
    /// Draws `marks` over their halo; `radius` 0 draws them alone.
    func glowing(_ radius: Double, _ marks: (inout GraphicsContext) -> Void) {
        if radius > 0 {
            for share in Halo.blurs {
                var halo = self
                halo.addFilter(.blur(radius: radius * share))
                halo.drawLayer(content: marks)
            }
        }
        var plain = self
        marks(&plain)
    }
}

extension View {
    /// A shape of one `color` over its halo.
    func glowing(_ color: Color, _ radius: Double) -> some View {
        // A shadow of radius 0 is a second copy, which thickens soft edges; a clear one draws nothing.
        let color = radius > 0 ? color : .clear
        return shadow(color: color, radius: radius * Halo.blurs[0]).shadow(color: color, radius: radius * Halo.blurs[1])
    }
}

/// Draws every Text under it with the Style's `text-glow`, each run in its own color. Set at the root
/// for every Theme, not only a glowing one: adding or dropping it there would rebuild every view, and
/// close Settings on the Theme being picked.
struct GlowingText: TextRenderer {
    let radius: Double

    /// Room for the halo, or it is cut at the text's bounds.
    var displayPadding: EdgeInsets { EdgeInsets(top: radius, leading: radius, bottom: radius, trailing: radius) }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        ctx.glowing(radius) { ctx in
            for line in layout { ctx.draw(line) }
        }
    }
}
