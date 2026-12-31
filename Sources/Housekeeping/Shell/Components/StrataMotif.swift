import SwiftUI

/// The house signature for a module's landing: nested strata, like contour lines cut into smoked glass, rising to an
/// engraved line glyph at the crown. It replaces the lit ring and tile, so no screen borrows another cleaner's
/// look. The drawing is one cached canvas at the largest size it is shown and is hidden from accessibility.
struct StrataMotif: View {
    let tint: Color
    let symbol: String
    var side: CGFloat = 204

    var body: some View {
        ZStack {
            Canvas { context, size in
                let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                let unit = min(size.width, size.height)
                for ring in 0..<7 {
                    let radius = unit * (0.13 + CGFloat(ring) * 0.064)
                    let path = contour(centre: centre, radius: radius, ring: ring)
                    let fill = GraphicsContext.Shading.radialGradient(
                        Gradient(colors: [tint.opacity(0.30 - Double(ring) * 0.03), tint.opacity(0.05)]),
                        center: centre, startRadius: radius * 0.55, endRadius: radius * 1.25)
                    context.fill(path, with: fill)
                    let edge = GraphicsContext.Shading.linearGradient(
                        Gradient(colors: [.white.opacity(0.42 - Double(ring) * 0.04), tint.opacity(0.65 - Double(ring) * 0.06),
                                          .white.opacity(0.08)]),
                        startPoint: CGPoint(x: centre.x - radius, y: centre.y - radius),
                        endPoint: CGPoint(x: centre.x + radius, y: centre.y + radius))
                    context.stroke(path, with: edge, lineWidth: ring == 0 ? 1.3 : 0.9)
                }
            }
            .frame(width: side, height: side)

            Image(systemName: symbol)
                .font(.system(size: side * 0.19, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: [Palette.gloss, tint], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.45), radius: 1.2, y: 1)
                .shadow(color: tint.opacity(0.5), radius: side * 0.05)
        }
        .frame(width: side, height: side)
        .drawingGroup()
        .accessibilityHidden(true)
    }

    /// One closed contour: a circle pushed and pulled by three slow harmonics whose phase steps per ring, so the
    /// lines flow round the gesture instead of running parallel to it.
    private func contour(centre: CGPoint, radius: CGFloat, ring: Int) -> Path {
        let steps = 84
        let phase = Double(ring) * 0.62
        var path = Path()
        for step in 0...steps {
            let angle = Double(step) / Double(steps) * 2 * Double.pi
            let drift = 1 + 0.085 * sin(3 * angle + phase) + 0.050 * sin(5 * angle - phase * 0.7 + 0.9)
                + 0.028 * sin(2 * angle + phase * 0.3) - Double(ring) * 0.006
            let point = CGPoint(x: centre.x + radius * CGFloat(drift) * CGFloat(cos(angle)),
                                y: centre.y + radius * CGFloat(drift) * CGFloat(sin(angle)))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
