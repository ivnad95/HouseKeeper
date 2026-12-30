import CoreGraphics
import Foundation

/// Dock-style proximity magnification: a Gaussian around the pointer.
public enum DockMath {
    /// The largest icon scale, directly under the pointer.
    public static let peakScale: CGFloat = 1.55
    /// The Gaussian's width as a multiple of the item pitch: the nearest neighbours clearly grow, the third barely.
    public static let spread: CGFloat = 1.15

    /// The Gaussian weight in `0...1` at `distance` from the pointer.
    public static func weight(distance: CGFloat, sigma: CGFloat) -> CGFloat {
        guard sigma > 0 else { return 0 }
        let normalized = distance / sigma
        return exp(-0.5 * normalized * normalized)
    }

    /// The scale in `1...maxScale` for an item at `distance` from the pointer.
    public static func magnification(distance: CGFloat, sigma: CGFloat, maxScale: CGFloat = peakScale) -> CGFloat {
        guard maxScale > 1 else { return 1 }
        return 1 + (maxScale - 1) * weight(distance: distance, sigma: sigma)
    }
}

/// A column of equal items that magnifies around the pointer without changing length. The growing items push their
/// neighbours away, every gap gives up the same amount, and the outer edges of the first and last items stay where
/// they are at rest. Pointer targets always come from the resting positions, so an item cannot slide away from the
/// pointer that is magnifying it.
public struct DockColumn: Equatable, Sendable {
    public let count: Int
    /// An item's side at rest.
    public let itemSize: CGFloat
    /// The distance between two resting centres; also the height of a pointer target.
    public let pitch: CGFloat
    public let maxScale: CGFloat

    /// Gaps never close further than this, whatever the scale asks for.
    public static let minimumGap: CGFloat = 3

    public struct Arrangement: Equatable, Sendable {
        public let centres: [CGFloat]
        public let scales: [CGFloat]
        /// The same between every two neighbours.
        public let gap: CGFloat
    }

    public init(count: Int, itemSize: CGFloat, pitch: CGFloat, maxScale: CGFloat = DockMath.peakScale) {
        self.count = max(0, count)
        self.pitch = max(1, pitch)
        self.itemSize = min(max(1, itemSize), self.pitch)
        self.maxScale = max(1, maxScale)
    }

    public var length: CGFloat { CGFloat(count) * pitch }

    public func restingCentre(_ index: Int) -> CGFloat { (CGFloat(index) + 0.5) * pitch }

    /// The item whose resting slot holds `position`; nil outside the column.
    public func index(at position: CGFloat) -> Int? {
        guard position >= 0, position < length else { return nil }
        return min(Int(position / pitch), count - 1)
    }

    /// Where every item sits with the pointer at `pointer`. `strength` fades the whole effect in and out (0 is rest);
    /// a spring may take it slightly past either end.
    public func arrangement(pointer: CGFloat, strength: CGFloat) -> Arrangement {
        let restingGap = pitch - itemSize
        let strength = min(max(strength, 0), 1)
        guard count > 1, strength > 0 else {
            return Arrangement(centres: (0..<count).map(restingCentre), scales: Array(repeating: 1, count: count),
                               gap: restingGap)
        }
        let sigma = pitch * DockMath.spread
        var growth = (0..<count).map { index in
            (DockMath.magnification(distance: pointer - restingCentre(index), sigma: sigma, maxScale: maxScale) - 1) * strength
        }
        let gaps = CGFloat(count - 1)
        let available = max(0, restingGap - Self.minimumGap) * gaps
        let wanted = growth.reduce(0, +) * itemSize
        if wanted > available { growth = growth.map { $0 * available / wanted } }
        let gap = restingGap - min(wanted, available) / gaps

        var edge = restingGap / 2
        var centres: [CGFloat] = []
        centres.reserveCapacity(count)
        for value in growth {
            let extent = itemSize * (1 + value)
            centres.append(edge + extent / 2)
            edge += extent + gap
        }
        return Arrangement(centres: centres, scales: growth.map { 1 + $0 }, gap: gap)
    }
}

extension DockColumn.Arrangement {
    /// The centre and scale at a fractional index, for an indicator that glides between two items.
    public func item(at index: CGFloat) -> (centre: CGFloat, scale: CGFloat) {
        guard let last = centres.indices.last else { return (0, 1) }
        let position = min(max(index, 0), CGFloat(last))
        let lower = Int(position)
        let upper = min(lower + 1, last)
        let fraction = position - CGFloat(lower)
        return (centres[lower] + (centres[upper] - centres[lower]) * fraction,
                scales[lower] + (scales[upper] - scales[lower]) * fraction)
    }
}
