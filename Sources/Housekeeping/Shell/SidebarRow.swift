import HousekeepingCore
import SwiftUI

/// One line of the sidebar: the icon in a rail-wide column and, right of it, a label that is already laid out at its
/// open width. Opening the sidebar only uncovers the label, so the icon stays where it was.
struct SidebarLine<Icon: View, Label: View>: View {
    let height: CGFloat
    /// The plate's current width: the row's target.
    let width: CGFloat
    /// How far the icon and label sit from the row's resting place while the column magnifies.
    var shift: CGFloat = 0
    let isOpen: Bool
    @ViewBuilder let icon: Icon
    @ViewBuilder let label: Label

    /// Clear of the icon at its largest.
    static var labelInset: CGFloat { SidebarLayout.railWidth - Metrics.tight }

    var body: some View {
        ZStack(alignment: .leading) {
            icon.frame(width: SidebarLayout.railWidth)
            label
                .frame(width: SidebarLayout.openWidth - Self.labelInset - Metrics.control, alignment: .leading)
                .opacity(isOpen ? 1 : 0)
                .padding(.leading, Self.labelInset)
        }
        .offset(y: shift)
        .frame(width: width, height: height, alignment: .leading)
        // The resting place, whatever the magnified icon covers.
        .contentShape(Rectangle())
    }
}

/// A destination's icon and label.
struct SidebarRow: View {
    let target: SidebarTarget
    let title: String
    let badge: String?
    let selected: Bool
    /// The row under the pointer or the keyboard.
    let highlighted: Bool
    /// The module behind it is scanning or removing files.
    let working: Bool
    let column: DockColumn
    let scale: CGFloat
    let shift: CGFloat
    let width: CGFloat
    let isOpen: Bool
    @Environment(\.reduceMotionEffective) private var reduceMotion
    @Environment(\.ambientMotionAllowed) private var ambientMotionAllowed
    @GlassRendering private var rendering
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SidebarLine(height: column.pitch, width: width, shift: shift, isOpen: isOpen) {
            SidebarArtwork(target: target, size: column.itemSize * column.maxScale, selected: selected)
                .equatable(by: [AnyHashable(target), selected, column.itemSize, rendering.isSolid, rendering == .highContrast,
                                scheme])
                .overlay {
                    if working {
                        CometRing(color: Palette.cream, lineWidth: 2.5, period: 1.6, turns: ambientMotionAllowed)
                            .padding(-3)
                            .transition(.opacity)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if badge != nil, !isOpen {
                        Circle()
                            .fill(target.accent)
                            .overlay(Circle().strokeBorder(Palette.backgroundInk, lineWidth: 2))
                            .frame(width: 13, height: 13)
                            .offset(x: 4, y: -4)
                            .transition(.opacity)
                    }
                }
                .scaleEffect(scale / column.maxScale)
                .frame(width: column.itemSize, height: column.itemSize)
        } label: {
            HStack(spacing: Metrics.inset) {
                Text(title)
                    .font(selected ? TypeScale.bodyStrong : TypeScale.bodyEmphasis)
                    .foregroundStyle(selected || highlighted ? Palette.cream : Palette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Badge(text: badge, tint: target.accent)
                } else if highlighted, let shortcut = target.shortcut {
                    Text(shortcut.symbols).font(TypeScale.caption).foregroundStyle(Palette.tertiary)
                }
            }
        }
        .motionAnimation(Motion.hover, value: highlighted)
        .motionAnimation(Motion.snappy, value: working)
    }
}

private struct EquatableByKey<Content: View>: View, @MainActor Equatable {
    let key: [AnyHashable]
    let content: Content
    var body: some View { content }
    static func == (a: Self, b: Self) -> Bool { a.key == b.key }
}

private extension View {
    /// Skips this view's body while `key` stays the same: the pointer changes the row many times a second.
    func equatable(by key: [AnyHashable]) -> some View { EquatableByKey(key: key, content: self).equatable() }
}
