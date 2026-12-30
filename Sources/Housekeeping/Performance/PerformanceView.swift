import HousekeepingCore
import SwiftUI

/// Root view of the Performance module.
struct PerformanceView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: PerformanceModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.phase {
            case .landing:
                ModuleLanding(style: .of(.performance), pills: ModuleStyle.pills(of: .performance)) {
                    LandingPromise(text: "Nothing changes until you confirm.")
                    LandingScanButton { model.scan() }
                }
                .transition(.blurFade)
            case .scanning:
                ProgressScanPage(style: .of(.performance), title: "Checking what runs on your Mac", progress: model.scanProgress,
                                 startedAt: model.scanStarted, roots: model.roots)
                    .transition(.blurFade)
            case .results:
                PerformanceResultsView(model: model).transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: model.phase)
        .onAppear {
            // The sidebar badge follows every new report, also when one arrives while another module is open.
            let app = app
            model.onBadgeChange = { [weak app] badge in app?.moduleBadges[.performance] = badge }
        }
    }
}

private struct PerformanceResultsView: View {
    @Bindable var model: PerformanceModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        let count = model.selectedTasks.count
        let flagged = model.launchItems.filter(\.isFlagged).count
        let style = ModuleStyle.of(.performance)
        VStack(spacing: Metrics.inner) {
            PageHeader(title: style.title, subtitle: subtitle(flagged), accent: style.accent) {
                if model.section == .maintenance {
                    Button(count > 1 ? "Review \(count) Tasks…" : "Review Task…") { model.confirmingTasks = true }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(count == 0 || model.runningTask != nil)
                        .help("Review the exact commands before running")
                }
            }
            HStack(spacing: Metrics.section) {
                Picker("Monitor section", selection: $model.section) {
                    Text("Maintenance").tag(PerformanceModel.Section.maintenance)
                    Text("Login Items").tag(PerformanceModel.Section.loginItems)
                    Text("Background Items (\(model.launchItems.count))").tag(PerformanceModel.Section.backgroundItems)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: Metrics.sheetWidthWide)
                Spacer()
                Button { model.scan() } label: { Label("Scan Again", systemImage: "arrow.clockwise") }
                    .buttonStyle(LinkButtonStyle())
                    .disabled(model.runningTask != nil)
            }
            .padding(.horizontal, Metrics.page)
            ScrollView {
                VStack(spacing: Metrics.gap) {
                    switch model.section {
                    case .maintenance:
                        MaintenanceSection(model: model)
                    case .loginItems:
                        LoginItemsCard(model: model)
                    case .backgroundItems:
                        if !(model.report?.launchItems.deniedFolders.isEmpty ?? true) && !model.launchItems.isEmpty {
                            PermissionBanner()
                        }
                        BackgroundItemsCard(model: model)
                    }
                }
                .padding(.horizontal, Metrics.page)
                .padding(.vertical, Metrics.inset)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(model.section)
            .transition(.opacity)
        }
        .motionAnimation(Motion.section, value: model.section)
    }

    private func subtitle(_ flagged: Int) -> String {
        switch model.section {
        case .maintenance: "Select tasks to review their commands before running."
        case .loginItems: "See which apps open when you sign in."
        case .backgroundItems: flagged == 0 ? "Review services that run in the background." : "\(flagged) flagged for review"
        }
    }
}
