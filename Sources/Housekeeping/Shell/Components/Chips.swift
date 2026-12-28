import HousekeepingCore
import SwiftUI

/// Quiet capsule for labels inside cards and lists. Chips never add another layer of glass.
struct ChipSurface: ViewModifier {
    var tint: Color = Palette.secondary
    var active = false
    var compact = false
    @GlassRendering private var rendering

    func body(content: Content) -> some View {
        let high = rendering == .highContrast
        content
            .lineLimit(1)
            .padding(.horizontal, compact ? Metrics.inset : Metrics.control)
            .padding(.vertical, compact ? Metrics.pair : Metrics.tight)
            .background {
                if rendering.isSolid { Capsule().fill(Palette.backgroundInk) }
                Capsule().fill(tint.opacity(active ? 0.22 : 0.12))
            }
            .overlay {
                Capsule()
                    .strokeBorder(high ? tint : tint.opacity(active ? 0.65 : 0.24),
                                  lineWidth: high ? 1.5 : 0.75)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func chipSurface(tint: Color = Palette.secondary, active: Bool = false, compact: Bool = false) -> some View {
        modifier(ChipSurface(tint: tint, active: active, compact: compact))
    }
}

struct Chip: View {
    let text: String
    let symbol: String
    var tint: Color = Palette.secondary
    /// A working label ("Measuring…"): the light sweep runs while the chip is shown (M25).
    var working = false

    var body: some View {
        Group {
            if working { Label(text, systemImage: symbol).workingText() } else { Label(text, systemImage: symbol) }
        }
        .font(TypeScale.caption.weight(.medium))
        .foregroundStyle(tint)
        .chipSurface(tint: tint)
        .accessibilityElement(children: .combine)
    }
}

struct StatusChip: View {
    let need: PermissionNeed

    var body: some View {
        switch need {
        case .fullDiskAccess: Chip(text: "Needs Full Disk Access", symbol: "lock", tint: Palette.warning)
        case .administrator: Chip(text: "Needs administrator", symbol: "person.badge.key", tint: Palette.secondary)
        }
    }
}

/// Interactive quiet capsule for filters and menu chips inside a glass container.
struct QuietChipStyle: ButtonStyle {
    let active: Bool
    var showsDisclosure = false

    func makeBody(configuration: Configuration) -> some View {
        QuietChip(active: active, pressed: configuration.isPressed) {
            HStack(spacing: Metrics.inset) {
                configuration.label
                if showsDisclosure {
                    Image(systemName: "chevron.down").font(TypeScale.badge).foregroundStyle(Palette.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

private struct QuietChip<Content: View>: View {
    let active: Bool
    let pressed: Bool
    @ViewBuilder let content: () -> Content
    @State private var hovering = false
    @Environment(\.reduceMotionEffective) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @GlassRendering private var rendering

    var body: some View {
        let high = rendering == .highContrast
        content()
            .font(TypeScale.body)
            .foregroundStyle(active ? Palette.cream : Palette.cream.opacity(0.85))
            .padding(.horizontal, Metrics.inner)
            .padding(.vertical, Metrics.inset)
            .background {
                if rendering.isSolid { Capsule().fill(Palette.backgroundInk) }
                Capsule().fill(active ? Palette.accentCyan.opacity(0.14)
                               : Palette.cream.opacity(hovering && isEnabled ? 0.10 : 0.07))
            }
            .overlay {
                Capsule().strokeBorder(active ? Palette.accentCyan.opacity(high ? 1 : 0.45)
                                       : Palette.cream.opacity(high ? 0.65 : 0.10),
                                       lineWidth: high ? 1.5 : 0.5)
                    .allowsHitTesting(false)
            }
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.55)
            .contentShape(Capsule())
            .onHover { inside in Motion.perform(reduceMotion, Motion.quick) { hovering = inside } }
            .motionAnimation(Motion.quick, value: pressed)
    }
}

/// A filter toggle drawn as a capsule chip (a quiet fill: it sits inside a glass container).
/// It stays a Toggle for accessibility; the check mark bounces when it changes.
struct FilterChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { FilterChip(configuration: configuration) }
}

private struct FilterChip: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        let on = configuration.isOn
        Button {
            Motion.perform(reduceMotion, Motion.snappy) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: Metrics.inset) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: on)
                    .symbolEffectsRemoved(reduceMotion)
                    .foregroundStyle(on ? Palette.accentCyan : Palette.tertiary)
                    .accessibilityHidden(true)
                configuration.label
            }
        }
        .buttonStyle(FilterChipButtonStyle(on: on))
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "on" : "off")
    }
}

private struct FilterChipButtonStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        QuietChip(active: on, pressed: configuration.isPressed) { configuration.label }
    }
}
