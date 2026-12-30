import CoreGraphics
import Foundation

/// A closed outline measured by arc length, for light that travels around it (the window's edge beam, a card's scan
/// beam). It keeps the outline's own curves, so the light follows a continuous corner exactly.
///
/// Coordinates are AppKit's (y up) and the track always runs clockwise, so the inside is on the right of the travel.
public struct BeamTrack: Sendable {
    public struct Step: Equatable, Sendable {
        public var point: CGPoint
        /// Direction of travel in radians. Consecutive steps never jump by more than half a turn.
        public var angle: CGFloat
    }

    public let length: CGFloat
    private let points: [CGPoint]
    /// Distance from the start to each point; one more entry than a lap needs, because the last point is the first.
    private let distances: [CGFloat]

    /// Nil for an outline with no length.
    public init?(path: CGPath) {
        var points = Self.flatten(path)
        guard points.count > 2 else { return nil }
        if points[0] != points[points.count - 1] { points.append(points[0]) }
        let area = zip(points, points.dropFirst()).reduce(CGFloat.zero) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }
        if area > 0 { points.reverse() }
        var distances: [CGFloat] = [0]
        distances.reserveCapacity(points.count)
        for (a, b) in zip(points, points.dropFirst()) {
            distances.append(distances[distances.count - 1] + hypot(b.x - a.x, b.y - a.y))
        }
        guard let length = distances.last, length > 0 else { return nil }
        self.length = length
        self.points = points
        self.distances = distances
    }

    /// The point a fraction of a lap from the start; any value wraps.
    public func point(at fraction: CGFloat) -> CGPoint {
        let target = (fraction - floor(fraction)) * length
        var low = 0, high = distances.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if distances[middle] <= target { low = middle } else { high = middle }
        }
        let span = distances[high] - distances[low]
        let part = span > 0 ? (target - distances[low]) / span : 0
        let a = points[low], b = points[high]
        return CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
    }

    /// Where the light is after `time` of a lap (both 0…1). Speed swells and eases twice a lap by `surge` (0 is
    /// constant, below 1 never stops or reverses). Position, speed and acceleration all match where one lap meets
    /// the next, so the loop has no seam.
    public static func progress(_ time: CGFloat, surge: CGFloat) -> CGFloat {
        time - surge / (4 * .pi) * sin(4 * .pi * time)
    }

    /// One lap in `count` equal time steps, with the first position repeated at the end.
    public func lap(count: Int, surge: CGFloat) -> [Step] {
        let count = max(count, 8)
        let reach = min(CGFloat(0.5) / CGFloat(count), 2 / length) // tangent sampled over about 4 pt at most
        var steps: [Step] = []
        steps.reserveCapacity(count + 1)
        for index in 0...count {
            let place = Self.progress(CGFloat(index) / CGFloat(count), surge: surge)
            let before = point(at: place - reach), after = point(at: place + reach)
            var angle = atan2(after.y - before.y, after.x - before.x)
            if let last = steps.last?.angle { angle += ((last - angle) / (2 * .pi)).rounded() * 2 * .pi }
            steps.append(Step(point: point(at: place), angle: angle))
        }
        return steps
    }

    private static func flatten(_ path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        func add(_ point: CGPoint) {
            if let last = points.last, hypot(point.x - last.x, point.y - last.y) < 0.001 { return }
            points.append(point)
        }
        func curve(_ position: (CGFloat) -> CGPoint) {
            for step in 1...24 { add(position(CGFloat(step) / 24)) }
        }
        path.applyWithBlock { pointer in
            let element = pointer.pointee, p = element.points
            switch element.type {
            case .moveToPoint, .addLineToPoint:
                add(p[0])
            case .addQuadCurveToPoint:
                guard let from = points.last else { return }
                let c = p[0], to = p[1]
                curve { t in
                    let u = 1 - t
                    return CGPoint(x: u * u * from.x + 2 * u * t * c.x + t * t * to.x,
                                   y: u * u * from.y + 2 * u * t * c.y + t * t * to.y)
                }
            case .addCurveToPoint:
                guard let from = points.last else { return }
                let c1 = p[0], c2 = p[1], to = p[2]
                curve { t in
                    let u = 1 - t
                    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    return CGPoint(x: a * from.x + b * c1.x + c * c2.x + d * to.x,
                                   y: a * from.y + b * c1.y + c * c2.y + d * to.y)
                }
            default: break // closing the outline is done by repeating the first point
            }
        }
        return points
    }
}
