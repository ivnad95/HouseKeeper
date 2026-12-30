import HousekeepingCore
import SwiftUI

/// Where the magnification is. `strength` 0 is rest.
struct SidebarLens: Equatable {
    var pointer: CGFloat = 0
    var strength: CGFloat = 0
}

/// Interpolates the lens and hands each frame's arrangement to `content`. The springs act on two numbers, so they can
/// be redirected at any moment and every row stays in step with its neighbours.
struct SidebarMagnifier<Content: View>: View, Animatable {
    var lens: SidebarLens
    let column: DockColumn
    @ViewBuilder let content: (DockColumn.Arrangement, SidebarLens) -> Content

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(lens.pointer, lens.strength) }
        set { lens = SidebarLens(pointer: newValue.first, strength: newValue.second) }
    }

    var body: some View {
        content(column.arrangement(pointer: lens.pointer, strength: lens.strength), lens)
    }
}

/// The light behind the selected row. It glides along the column by index, on its own spring, and takes its place and
/// height from the rows it passes, so it stays on its row while the column magnifies.
struct SidebarSelection: View, Animatable {
    var index: CGFloat
    let arrangement: DockColumn.Arrangement
    let itemSize: CGFloat
    let accent: Color
    let width: CGFloat
    @GlassRendering private var rendering

    nonisolated var animatableData: CGFloat {
        get { index }
        set { index = newValue }
    }

    var body: some View {
        let place = arrangement.item(at: index)
        let height = itemSize * place.scale + 2 * DockColumn.minimumGap
        let shape = RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [accent.opacity(0.34), accent.opacity(0.16)],
                                 startPoint: .leading, endPoint: .trailing))
            .overlay {
                shape.strokeBorder(rendering == .highContrast ? Palette.cream.opacity(0.9) : accent.opacity(0.45),
                                   lineWidth: rendering == .highContrast ? 1.5 : 0.75)
            }
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(rendering == .highContrast ? Palette.cream : accent)
                    .frame(width: 3, height: height * 0.46)
                    .offset(x: -Metrics.tight)
            }
            .frame(width: width - 2 * Metrics.inset, height: height)
            .offset(x: Metrics.inset, y: place.centre - height / 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The highlighted item's own light under the pointer.
struct SidebarHoverLight: View {
    let lens: SidebarLens
    let accent: Color

    private static let size: CGFloat = 132
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // What glows on a dark sidebar greys a white one, so the light appearance takes half of it.
        Circle()
            .fill(RadialGradient(colors: [accent.opacity(scheme == .light ? 0.21 : 0.42), accent.opacity(0)], center: .center,
                                 startRadius: 0, endRadius: Self.size / 2))
            .frame(width: Self.size, height: Self.size)
            .offset(x: (SidebarLayout.railWidth - Self.size) / 2, y: lens.pointer - Self.size / 2)
            .opacity(lens.strength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The label beside a compact rail's highlighted row.
struct SidebarFloatingLabel: View {
    let title: String
    var detail: String?
    var badge: String?
    var shortcut: String?
    var accent: Color

    var body: some View {
        HStack(spacing: Metrics.compact) {
            Text(title).font(TypeScale.bodyStrong).foregroundStyle(Palette.cream)
            if let detail { Text(detail).font(TypeScale.caption).foregroundStyle(Palette.secondary) }
            if let badge { Badge(text: badge, tint: accent) }
            if let shortcut { Text(shortcut).font(TypeScale.caption).foregroundStyle(Palette.tertiary) }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, Metrics.inner)
        .frame(height: 32)
        .sculptedCapsule(elevation: .floating)
        .allowsHitTesting(false)
        .accessibilityHidden(true) // the row says all of it
    }
}
