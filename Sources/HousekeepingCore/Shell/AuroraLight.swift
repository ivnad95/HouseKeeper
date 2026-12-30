import CoreGraphics

/// One soft light behind the window: where it hangs, how far it drifts and how slowly. Positions are fractions of the
/// window (y down). The lights keep to the edges, so the middle, where most text is, stays even.
public struct AuroraLight: Sendable {
    /// Which of a section's three colours it carries.
    public enum Hue: Sendable { case primary, secondary, edge }

    public let hue: Hue
    public let anchor: CGPoint
    /// The furthest it drifts from its anchor, each way.
    public let sway: CGSize
    /// Seconds for one sweep across and one sweep down. They share no short common multiple, so the path doesn't
    /// visibly repeat.
    public let sweep: (x: Double, y: Double)
    /// Where on its path it starts, as a share of a sweep.
    public let start: Double
    /// Of the window's longer side.
    public let radius: CGFloat
    /// Of `AtmosphereTokens.peak`.
    public let strength: Double

    public static let all = [
        AuroraLight(hue: .primary, anchor: CGPoint(x: 0.92, y: 0.40), sway: CGSize(width: 0.07, height: 0.14),
                    sweep: (23, 31), start: 0.35, radius: 0.62, strength: 1),
        AuroraLight(hue: .secondary, anchor: CGPoint(x: 0.70, y: -0.10), sway: CGSize(width: 0.16, height: 0.07),
                    sweep: (37, 26), start: 0.60, radius: 0.60, strength: 0.9),
        AuroraLight(hue: .edge, anchor: CGPoint(x: 0.08, y: 0.98), sway: CGSize(width: 0.10, height: 0.08),
                    sweep: (29, 41), start: 0.20, radius: 0.58, strength: 0.9),
        AuroraLight(hue: .secondary, anchor: CGPoint(x: 0.34, y: 0.34), sway: CGSize(width: 0.16, height: 0.12),
                    sweep: (43, 34), start: 0.75, radius: 0.40, strength: 0.45),
    ]

    /// Opacity from the centre (0) to the rim (1), as linear gradient stops.
    public static let falloff: [(location: CGFloat, opacity: CGFloat)] = [(0, 1), (0.42, 0.48), (1, 0)]

    /// The most this light can ever add at a point (a fraction of the window), wherever it has drifted to.
    func brightest(at point: CGPoint, in size: CGSize) -> CGFloat {
        let dx = max(0, abs(point.x - anchor.x) - sway.width) * size.width
        let dy = max(0, abs(point.y - anchor.y) - sway.height) * size.height
        let distance = hypot(dx, dy) / (radius * max(size.width, size.height))
        for (inner, outer) in zip(Self.falloff, Self.falloff.dropFirst()) where distance <= outer.location {
            let part = (distance - inner.location) / (outer.location - inner.location)
            return (inner.opacity + (outer.opacity - inner.opacity) * part) * strength
        }
        return 0
    }
}
