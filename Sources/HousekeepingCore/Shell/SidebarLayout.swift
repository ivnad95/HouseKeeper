import CoreGraphics

/// What the sidebar does in the current window.
public enum SidebarBehaviour: Equatable, Sendable {
    /// A rail that opens over the content.
    case automatic
    /// A rail that never opens.
    case compact
    /// Open, with the content laid out beside it.
    case docked

    /// Always open needs room for the content too. In a narrower window it falls back to opening on demand, so the
    /// names stay one dwell away and no screen is squeezed.
    public init(mode: NavigationMode, windowWidth: CGFloat) {
        switch mode {
        case .automatic: self = .automatic
        case .compact: self = .compact
        case .expanded: self = windowWidth >= SidebarLayout.dockedMinimumWindowWidth ? .docked : .automatic
        }
    }
}

/// The sidebar's fixed measurements and the rules that depend only on them.
public enum SidebarLayout {
    public static let railWidth: CGFloat = 68
    public static let openWidth: CGFloat = 240
    /// Between the plate and the window's leading and bottom edges.
    public static let margin: CGFloat = 10
    /// The plate's top edge, below the window buttons.
    public static let top: CGFloat = 34
    /// Inside the plate, above the first row and below the last.
    public static let padding: CGFloat = 8
    /// The disk, its Bin button and the pin, with the divider above them.
    public static let footerHeight: CGFloat = 117
    /// Search, Home, the seven modules, Utilities, Recovery Centre and Settings.
    public static let columnCount = 12
    /// Between the plate and the content beside it.
    public static let contentGap: CGFloat = 6
    public static let dockedMinimumWindowWidth: CGFloat = 1_110

    /// A row's height: comfortable when there is room, never below a 36 pt target.
    public static let pitchRange: ClosedRange<CGFloat> = 36...48

    /// The leading room the content leaves for the plate. It never depends on whether an overlay is open.
    public static func contentInset(_ behaviour: SidebarBehaviour) -> CGFloat {
        margin + (behaviour == .docked ? openWidth : railWidth) + contentGap
    }

    /// The pitch that fits `count` rows into `height`.
    public static func pitch(height: CGFloat, count: Int) -> CGFloat {
        guard count > 0 else { return pitchRange.upperBound }
        return min(max((height / CGFloat(count)).rounded(.down), pitchRange.lowerBound), pitchRange.upperBound)
    }

    /// The plate's height in a window of this height.
    public static func plateHeight(window: CGFloat) -> CGFloat { max(0, window - top - margin) }

    /// The column every row is laid out in, for a plate of this height.
    public static func column(plateHeight: CGFloat) -> DockColumn {
        let pitch = pitch(height: plateHeight - 2 * padding - footerHeight, count: columnCount)
        return DockColumn(count: columnCount, itemSize: iconSize(pitch: pitch), pitch: pitch)
    }

    public static func iconSize(pitch: CGFloat) -> CGFloat { min(32, pitch - 11) }

    /// Whether `point` counts as near the plate. The whole leading margin counts. An open sidebar reaches further, so
    /// the pointer resting on its edge cannot flip it. Nothing above the plate counts: the window buttons are there.
    public static func isNear(_ point: CGPoint, plate: CGRect, isOpen: Bool) -> Bool {
        let reach: CGFloat = isOpen ? 14 : contentGap - 2
        return point.x >= 0 && point.x <= plate.maxX + reach
            && point.y >= plate.minY && point.y <= plate.maxY + margin
    }
}
