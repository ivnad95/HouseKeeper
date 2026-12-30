import AppKit
import HousekeepingCore
import SwiftUI

/// Plain checkbox used by M5 lists; locked when the row can't be selected.
struct SelectBox: View {
    let checked: Bool
    let enabled: Bool
    let label: String
    let action: () -> Void
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: enabled ? (checked ? "checkmark.square.fill" : "square") : "lock")
                .font(TypeScale.lead)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .symbolEffect(.bounce, value: reduceMotion ? false : checked)
                .foregroundStyle(enabled ? (checked ? Palette.amber : Palette.secondary) : Palette.tertiary)
                .frame(width: Metrics.minimumTarget, height: Metrics.minimumTarget) // hit target (M22 HT-1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityValue(enabled ? (checked ? "selected" : "not selected") : "locked")
    }
}

/// ⓘ that shows a short local explanation in a popover. Quiet until the pointer is on it.
struct InfoPopoverButton: View {
    let text: String
    @State private var shown = false

    var body: some View {
        QuietIconButton(symbol: "info.circle", label: "More information", help: text) { shown.toggle() }
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                Text(text).font(TypeScale.body).padding(Metrics.gap).frame(width: 300).fixedSize(horizontal: false, vertical: true)
            }
    }
}

/// A symbol-only button inside a card, row or banner (Dismiss, Remove, More information): the 24 pt target, a round
/// wash under the pointer and the system focus ring for the keyboard.
struct QuietIconButton: View {
    let symbol: String
    let label: String
    var help: String?
    var font: Font = TypeScale.body
    var tint: Color = Palette.secondary
    let action: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(hovering || focused ? Palette.cream : tint)
                .frame(width: Metrics.minimumTarget, height: Metrics.minimumTarget)
                .background(Circle().fill(Palette.cream.opacity(hovering ? 0.10 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .onHover { hovering = $0 }
        .help(help ?? label)
        .accessibilityLabel(label)
    }
}

extension View {
    /// A row's own button that shows under the pointer. It also shows while it has keyboard focus, so Tab never lands
    /// on something invisible, and it keeps its room at rest so nothing beside it moves.
    func revealed(whenHovering hovering: Bool) -> some View { modifier(HoverRevealed(hovering: hovering)) }
}

private struct HoverRevealed: ViewModifier {
    let hovering: Bool
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .opacity(hovering || focused ? 1 : 0)
            .allowsHitTesting(hovering || focused)
    }
}

enum LiveApps {
    /// Bundle IDs of running apps (read on demand; used for Mail and browser checks).
    @MainActor static var bundleIDs: Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }
}

extension Format {
    static func lastRun(_ date: Date?) -> String {
        guard let date else { return "Never run" }
        if abs(date.timeIntervalSinceNow) < 60 { return "Last run just now" }
        return "Last run " + date.formatted(.relative(presentation: .named))
    }
}

// Display-only classification for what these modules can remove. It never changes a selection: both models start with
// nothing selected, and the removal checks stay in the core.

extension PrivacyTrace {
    /// Traces are personal data, so they always need a look. Saved passwords and shared files are list-only.
    /// Nil when nothing is stored.
    var tier: CleaningTier? {
        guard removable, !kinds.contains(.passwords) else { return .protected }
        return isEmpty ? nil : .reviewRequired
    }
}

extension WiFiNetwork {
    /// Forgetting a network needs an administrator, which the shared classifier treats as advanced.
    var tier: CleaningTier { .advanced }
}

extension RecentList {
    var tier: CleaningTier? { canSelect ? .reviewRequired : nil }
}

extension LaunchItem {
    /// An app may rely on its launch item; items HouseKeeper can't move are protected.
    var tier: CleaningTier { LaunchItemActions.isAvailable(.remove, for: self) ? .advanced : .protected }
}
