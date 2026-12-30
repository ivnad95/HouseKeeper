import HousekeepingCore
import SwiftUI

/// Routes a module's flow phase to its screen.
struct ModuleFlowView: View {
    @Bindable var flow: ModuleFlow
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack {
            switch flow.phase {
            case .landing: LandingView(module: flow.module, flow: flow).transition(.blurFade)
            case .scanning: ScanningView(flow: flow).transition(.blurFade)
            case .results: ResultsView(flow: flow).transition(.blurFade)
            case .review: ReviewView(flow: flow).transition(.blurFade)
            case .acting: ActingView(flow: flow).transition(.blurFade)
            case .summary: SummaryView(flow: flow).transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: flow.phase)
        .sheet(item: Binding(get: { flow.pendingTrash.map(PendingTrash.init) },
                             set: { if $0 == nil { flow.pendingTrash = nil } })) { pending in
            ConfirmTrashSheet(flow: flow, items: pending.items)
        }
    }
}

struct PendingTrash: Identifiable {
    let items: [ScanItem]
    var id: Int { items.count }
}

/// Reclaim's own landing, or the shared one for a flow that borrows a module (App Manager's Leftovers).
struct LandingView: View {
    let module: ModuleID
    let flow: ModuleFlow?

    var body: some View {
        if module == .cleanup && flow?.style == nil {
            ReclaimLandingView(flow: flow)
        } else {
            let style = flow?.style ?? ModuleStyle.of(module)
            ModuleLanding(style: style, pills: style.features) {
                if let flow, style.isAvailable {
                    LandingPromise()
                    LandingScanButton { flow.startScan() }
                }
            }
        }
    }
}

/// Shared Scan action. Space Lens uses the compact capsule in its persistent footer.
struct ScanButton: View {
    var target: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptic.beat()
            action()
        } label: {
            if target != nil {
                Label("Scan", systemImage: "scope")
            } else {
                HStack(spacing: Metrics.compact) {
                    Image(systemName: "sparkles")
                    Text("Scan")
                }
            }
        }
        .buttonStyle(PrimaryButtonStyle(size: target != nil ? .large : .hero))
        .contentShape(.focusEffect, Capsule())
        .keyboardShortcut(.defaultAction)
        .accessibilityLabel(target.map { "Scan \($0)" } ?? "Start scan")
        .accessibilityHint("Scanning only reads. Nothing changes until you confirm.")
    }
}

/// Scanning for a flow: Reclaim's page, or the shared one with the module's own checks.
struct ScanningView: View {
    let flow: ModuleFlow
    @Environment(AppModel.self) private var model
    @State private var confirmStop = false
    @State private var startedAt = Date()

    /// The live count and path are read by `Sampled` views, never here: this body doesn't run per `itemsVisited`
    /// write (M26 P23).
    var body: some View {
        if flow.usesScanExperience && flow.module == .cleanup {
            ReclaimScanningView(flow: flow)
        } else {
            let statuses = flow.categoryStatuses
            ScanPage(stage: ScanStage(style: flow.style ?? ModuleStyle.of(flow.module), title: title, roots: model.roots,
                                      startedAt: startedAt, headline: .items("items checked") { flow.itemsVisited },
                                      completed: statuses.completed, step: statuses.currentStep,
                                      discoveries: statuses.discoveryCount, path: { flow.currentPath }),
                     stop: { confirmStop = true }) {
                ScanChecks(title: "Checks", statuses: statuses,
                           message: "Some folders may need permission. The result says so if they are skipped.")
            }
            .onAppear { startedAt = Date() }
            .confirmationDialog("Stop scanning?", isPresented: $confirmStop) {
                Button("Stop Scan", role: .destructive) { flow.stopScan() }
                Button("Keep Scanning", role: .cancel) {}
            } message: {
                Text("Nothing has been changed. You can scan again any time.")
            }
        }
    }

    private var title: String {
        flow.module == .myClutter ? "Looking for copies and large files" : "Looking for leftover files"
    }
}
