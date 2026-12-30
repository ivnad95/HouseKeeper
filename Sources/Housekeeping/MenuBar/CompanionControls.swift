import SwiftUI

/// Buttons and badges of the menu-bar window. Solid fills drawn by us (no glass), so they read the same on any desktop
/// and in either system appearance. Press: a quick scale spring; hover: a brighter fill. Static under Reduce Motion.

/// A small round button with an SF Symbol (header: Refresh, Settings). Always labelled for VoiceOver.
struct CompanionIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(TypeScale.label.weight(.semibold))
                .foregroundStyle(hovering ? CompanionInk.primary : CompanionInk.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Palette.cream.opacity(hovering ? 0.13 : 0.075)))
                .overlay(Circle().strokeBorder(LinearGradient(colors: [Palette.gloss.opacity(0.22), Palette.gloss.opacity(0.03)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { inside in Motion.perform(reduceMotion, Motion.snappy) { hovering = inside } }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A small tinted capsule with an optional dot (pressure level, Low, counts).
struct CompanionBadge: View {
    let text: String
    let tint: Color
    var dot = true

    var body: some View {
        HStack(spacing: Metrics.tight) {
            if dot {
                Circle().fill(tint).frame(width: 6, height: 6).shadow(color: tint.opacity(0.8), radius: 2.5)
            }
            Text(text).font(TypeScale.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
                .contentTransition(.interpolate)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, Metrics.compact)
        .padding(.vertical, Metrics.tight)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.24), lineWidth: 0.5))
    }
}

/// A small round × button (always labelled).
struct CloseButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(TypeScale.badge)
                .foregroundStyle(CompanionInk.secondary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Palette.cream.opacity(0.09)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}
