import SwiftUI

/// A card or row that is a button and draws its own hover: only the press is added, the same small give as every
/// other control.
struct CardPressStyle: ButtonStyle {
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .motionAnimation(Motion.press, value: configuration.isPressed)
    }
}

/// A bare symbol inside a row (a chevron, a cross, an info mark): a round wash under the pointer and the shared press.
struct RowIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.5)
            .pressable(pressed: configuration.isPressed, in: Circle(), lift: false)
    }
}
