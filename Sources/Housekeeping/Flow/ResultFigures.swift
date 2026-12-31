import HousekeepingCore
import SwiftUI

extension EnvironmentValues {
    /// Set by a module's root, so the figure a scan has been counting up glides into the results.
    @Entry var scanContinuity: Namespace.ID?
}

extension View {
    /// The same element on the scanning card and in the results. Only its position is matched; the text stays sharp.
    func continuesScanFigure() -> some View { modifier(ScanFigureContinuity()) }
}

private struct ScanFigureContinuity: ViewModifier {
    @Environment(\.scanContinuity) private var namespace
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        if let namespace, !reduceMotion {
            content.matchedGeometryEffect(id: "found", in: namespace, properties: .position, anchor: .leading)
        } else {
            content
        }
    }
}

/// One figure of a results card: what it is, the amount, and how many items.
struct ResultFigure: View {
    let title: String
    let bytes: Int64
    var detail: String?
    var tint: Color = Palette.textPrimary
    /// The answer isn't in yet: say so instead of showing a figure that may be wrong.
    var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.pair) {
            Text(title).font(TypeScale.captionStrong).foregroundStyle(Palette.secondary)
            if checking {
                Text("Checking…")
                    .font(TypeScale.statValue)
                    .foregroundStyle(Palette.tertiary)
                    .workingText()
                    .transition(.opacity)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.compact) {
                    Text(Format.bytes(bytes))
                        .font(TypeScale.statValue)
                        .monospacedDigit()
                        .foregroundStyle(tint)
                        .rollingNumber(Double(bytes))
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    if let detail {
                        Text(detail)
                            .font(TypeScale.caption)
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondary)
                            .contentTransition(.numericText())
                    }
                }
                .lineLimit(1)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .motionAnimation(Motion.quick, value: checking)
        .accessibilityElement(children: .combine)
    }
}

/// Found, movable as selected and (when there is any) held: the figures of a scan's results, all from the same
/// eligibility rule as the confirmation. Only what is selected is counted in the second and third figures. After a move, "Found" rolls from what it was to what is really left.
struct ResultFigures<Extra: View>: View {
    let flow: ModuleFlow
    let result: ModuleResult
    @ViewBuilder let extra: () -> Extra
    @State private var settlesFrom: Int64?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Metrics.section) { figures }
            VStack(alignment: .leading, spacing: Metrics.inner) { figures }
        }
        .onAppear {
            guard let before = flow.takeFoundBeforeMove(), before != result.totalSize else { return }
            settlesFrom = before
            Task { settlesFrom = nil }
        }
    }

    @ViewBuilder private var figures: some View {
        let ready = flow.readiness
        ResultFigure(title: "Found", bytes: settlesFrom ?? result.totalSize, detail: Format.items(result.allItems.count))
            .continuesScanFigure()
        ResultFigure(title: "Movable as selected", bytes: ready.movableSize,
                     detail: Format.items(ready.movableCount), tint: Palette.freeAction,
                     checking: !ready.isKnown)
        if ready.isKnown, ready.heldCount > 0 {
            ResultFigure(title: "Won't move as is", bytes: ready.heldSize,
                         detail: Format.items(ready.heldCount), tint: Palette.warning)
        }
        extra()
    }
}

/// "Found" counts everything the scan measured; the movable figure counts only what is selected. Says so where the
/// two numbers differ a lot, so the gap reads as choice rather than loss.
struct ResultSelectionNote: View {
    let flow: ModuleFlow
    let result: ModuleResult

    var body: some View {
        let found = result.allItems.count
        let selected = flow.selectedCount
        if found > selected, selected > 0 {
            Text("Found counts everything the scan measured. Movable counts only the \(Format.items(selected)) selected; only recommended items start selected.")
                .font(TypeScale.caption)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        }
    }
}

/// After a move that left items behind: they are still listed, each with its reason.
struct StayedBehindNote: View {
    let flow: ModuleFlow

    var body: some View {
        let count = flow.stayedBehindCount
        if count > 0 {
            Label("\(Format.items(count)) stayed behind at the last move. The review shows why.", systemImage: "exclamationmark.triangle")
                .font(TypeScale.caption)
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The page's one action: opens the confirmation for the selection. The figure is what can move as it is; items
/// the pre-check holds are listed in the sheet.
struct ReviewSelectedButton: View {
    let flow: ModuleFlow

    var body: some View {
        Button {
            flow.requestTrash(flow.selectedItems)
        } label: {
            Label {
                Text(title).monospacedDigit().rollingNumber(Double(flow.selectedMovableSize))
            } icon: {
                Image(systemName: "trash")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(flow.selectedCount == 0 || flow.stoppingScan)
        .accessibilityHint("Opens confirmation before moving files to the \(TrashWording.name)")
    }

    private var title: String {
        flow.readiness.isKnown && flow.selectedMovableCount > 0
            ? "Review Selected (\(Format.bytes(flow.selectedMovableSize)) est.)" : "Review Selected"
    }
}

/// A whole row or tile that opens something: a wash under the pointer, a slight press. The wash reaches `inset`
/// points past the content, so rows inside a card keep their alignment.
struct ResultRowStyle: ButtonStyle {
    var inset: CGFloat = Metrics.inset
    var cornerRadius: CGFloat = Metrics.panelRowRadius
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Palette.cream.opacity(isEnabled && hovering ? 0.07 : 0))
                    .padding(-inset)
            }
            .modifier(RowPress(pressed: configuration.isPressed))
            .onHover { hovering = $0 }
            .motionAnimation(Motion.quick, value: hovering)
    }
}

private struct RowPress: ViewModifier {
    let pressed: Bool
    @Environment(\.reduceMotionEffective) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? 0.99 : 1)
            .opacity(pressed ? 0.85 : 1)
            .motionAnimation(Motion.snappy, value: pressed)
    }
}

extension View {
    /// What every screen of a scan-and-review module shares: phase timing, the figure that carries over from the scan
    /// to its results, the confirmation, and a fresh look at open apps when they change.
    func hostsFlow(_ flow: ModuleFlow) -> some View { modifier(FlowHost(flow: flow)) }
}

private struct FlowHost: ViewModifier {
    @Bindable var flow: ModuleFlow
    @Namespace private var figure
    /// A parked module is disabled: it asks for nothing until it is shown again.
    @Environment(\.isEnabled) private var isShown

    func body(content: Content) -> some View {
        content
            .environment(\.scanContinuity, figure)
            .motionAnimation(Motion.screen, value: flow.phase)
            .sheet(item: Binding(get: { flow.pendingTrash.map(PendingTrash.init) },
                                 set: { if $0 == nil { flow.pendingTrash = nil } })) { pending in
                ConfirmTrashSheet(flow: flow, items: pending.items)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh(recheckingFiles: true) }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refresh() }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refresh() }
            .onChange(of: isShown) { _, shown in if shown { refresh() } }
    }

    /// What can move depends on which apps are open and what is being worked on.
    private func refresh(recheckingFiles: Bool = false) {
        guard isShown, NSApp.isActive, flow.phase == .results || flow.phase == .review else { return }
        flow.refreshMoveSignals(recheckingFiles: recheckingFiles)
    }
}

extension View {
    /// Closes the gap when rows leave a list, together with the `.removed` transition on each row. The rows come from
    /// the model, which drops an item only after its move has succeeded. A long list changes at once: laying out
    /// hundreds of moving rows costs more than the motion explains.
    func rowsCloseUp(count: Int) -> some View {
        motionAnimation(Motion.removal, value: count <= 200 ? count : -1)
    }
}
