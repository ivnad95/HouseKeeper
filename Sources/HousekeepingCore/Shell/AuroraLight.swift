import CoreGraphics

/// One soft light behind the window: where it hangs, how far it drifts and how slowly. Positions are fractions of the
/// window (y down).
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

    /// They travel far enough, and quickly enough, to be seen moving: the gradient flows rather than hangs.
    public static let all = [
        AuroraLight(hue: .primary, anchor: CGPoint(x: 0.90, y: 0.24), sway: CGSize(width: 0.20, height: 0.24),
                    sweep: (13, 17), start: 0.35, radius: 0.56, strength: 1),
        AuroraLight(hue: .secondary, anchor: CGPoint(x: 0.62, y: -0.06), sway: CGSize(width: 0.30, height: 0.14),
                    sweep: (19, 14), start: 0.60, radius: 0.52, strength: 0.8),
        AuroraLight(hue: .edge, anchor: CGPoint(x: 0.06, y: 0.96), sway: CGSize(width: 0.24, height: 0.20),
                    sweep: (16, 23), start: 0.20, radius: 0.60, strength: 1),
        AuroraLight(hue: .primary, anchor: CGPoint(x: 0.36, y: 0.62), sway: CGSize(width: 0.26, height: 0.22),
                    sweep: (21, 15), start: 0.75, radius: 0.36, strength: 0.5),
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
