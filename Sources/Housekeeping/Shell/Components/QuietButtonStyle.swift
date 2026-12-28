import SwiftUI

/// Shared name for the quiet button used inside glass bars and panels.
typealias QuietButtonStyle = LensQuietButtonStyle

/// A small text button inside a glass bar or panel: a quiet capsule fill in its tint, brighter on hover (never glass
/// on glass). Space Lens's Clear and History's Put Back and Open Trash.
struct LensQuietButtonStyle: ButtonStyle {
    var tint: Color = Palette.cream

    func makeBody(configuration: Configuration) -> some View {
        QuietLabel(configuration: configuration, tint: tint)
    }

    private struct QuietLabel: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let neutral = tint == Palette.cream
            configuration.label
                .font(TypeScale.label)
                .foregroundStyle(neutral ? Palette.cream.opacity(hovering ? 1 : 0.85) : tint)
                .padding(.horizontal, Metrics.control)
                .padding(.vertical, Metrics.tight)
                .background(Capsule().fill(tint.opacity(configuration.isPressed ? 0.24 : hovering ? 0.18 : neutral ? 0.08 : 0.12)))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.55)
                .onHover { hovering = $0 }
        }
    }
}

