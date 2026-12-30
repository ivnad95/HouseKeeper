import AppKit
import HousekeepingCore
import SwiftUI

/// Landing page of Performance and Protection. It mirrors the shared `LandingView` (title and claim, then one glass
/// card with the module's sculpture, its features and Start Scan). These modules have their own models instead of a
/// `ModuleFlow`, which `LandingView` needs before it offers a scan.
struct M5Landing: View {
    let module: ModuleID
    let onScan: () -> Void

    var body: some View {
        let style = ModuleStyle.of(module)
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                VStack(alignment: .leading, spacing: Metrics.inset) {
                    Text(style.title).font(TypeScale.page).tracking(-0.4).accessibilityAddTraits(.isHeader)
                    Text(style.claim)
                        .font(TypeScale.lead)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .staggeredAppear(0)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: Metrics.block) {
                        OpticalRing(tint: style.accent, side: 204) {
                            IconTile(symbol: style.symbol, accent: style.accent, size: 92, prominent: true)
                        }
                        .accessibilityHidden(true)
                        actions(style)
                            .frame(minWidth: 240, idealWidth: 320, maxWidth: .infinity, alignment: .leading)
                    }
                    actions(style)
                }
                .padding(Metrics.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: Metrics.cardRadius, tint: style.accent.opacity(0.08))
                .staggeredAppear(1)
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.inner)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func actions(_ style: ModuleStyle) -> some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            ChipFlowLayout(spacing: Metrics.compact) {
                ForEach(ModuleStyle.pills(of: module), id: \.text) { pill in
                    Label {
                        Text(pill.text).foregroundStyle(Palette.cream)
                    } icon: {
                        Image(systemName: pill.symbol).foregroundStyle(style.accent)
                    }
                    .font(TypeScale.label)
                    .chipSurface(tint: style.accent)
                }
            }
            .accessibilityElement(children: .combine)
            Label("Nothing changes until you confirm.", systemImage: "checkmark.shield")
                .font(TypeScale.caption)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Haptic.beat()
                onScan()
            } label: {
                Label("Start Scan", systemImage: "scope")
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
            .accessibilityHint("Scanning only reads. Nothing changes until you confirm.")
        }
    }
}

/// Short checks (well under the budget) get the shared scanning look without Stop.
struct M5Scanning: View {
    let module: ModuleID
    let path: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let style = ModuleStyle.of(module)
        VStack(spacing: 0) {
            Spacer()
            OpticalWaveScanner(symbol: style.symbol, tint: style.accent, side: 120)
            Text("Scanning…") // one word for it in every module (M22 P2-12)
                .font(TypeScale.title)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Metrics.gap)
            Text(Format.path(path, roots: model.roots))
                .font(TypeScale.mono)
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: Metrics.sheetWidthWide)
                .padding(.top, Metrics.control)
                .accessibilityLabel("Current folder")
                .accessibilityValue(path)
            Badge(text: "Read-only · nothing changes until you confirm", tint: Palette.mint)
                .padding(.top, Metrics.inner)
            Spacer()
        }
        .padding(Metrics.stateInset)
        .frame(maxWidth: .infinity)
    }
}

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
