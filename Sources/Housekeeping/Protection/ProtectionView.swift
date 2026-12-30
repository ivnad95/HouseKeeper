import HousekeepingCore
import SwiftUI

/// Root view of the Protection module.
struct ProtectionView: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ProtectionModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack {
            switch model.phase {
            case .landing:
                ModuleLanding(style: .of(.protection), pills: ModuleStyle.pills(of: .protection)) {
                    LandingPromise(text: "Nothing changes until you confirm.")
                    LandingScanButton { model.scan() }
                }
                .transition(.blurFade)
            case .scanning:
                ProgressScanPage(style: .of(.protection), title: "Checking privacy traces and permissions", progress: model.scanProgress,
                                 startedAt: model.scanStarted, roots: model.roots)
                    .transition(.blurFade)
            case .results:
                ProtectionResultsView(model: model).transition(.blurFade)
            }
        }
        .motionAnimation(Motion.screen, value: model.phase)
        .onAppear {
            // The sidebar badge follows every new report, also when one arrives while another module is open.
            let app = app
            model.onBadgeChange = { [weak app] badge in app?.moduleBadges[.protection] = badge }
        }
    }
}

/// One page: Full Disk Access and result banners, then a card per section. Move to Trash (traces and recent items)
/// is the page's one primary action, in the header; Wi-Fi removal and the Privacy Settings link sit in their cards.
private struct ProtectionResultsView: View {
    @Bindable var model: ProtectionModel
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        let report = model.report
        let count = model.selectionCount
        // One banner for the page; a section with nothing listed carries the link in its own empty state instead.
        let needsFDA = report?.browsers.contains(where: \.needsFullDiskAccess) == true
            || (report?.recentItems.needsFullDiskAccess == true && report?.recentItems.lists.isEmpty == false)
            || (report?.permissions.needsFullDiskAccess == true && report?.permissions.apps.isEmpty == false)
        M5ResultsPage(module: .protection, subtitle: subtitle(count), section: model.section,
                      scannedSeconds: report.map { $0.finishedAt.timeIntervalSince($0.startedAt) },
                      onScanAgain: { model.scan() }) {
            Button { model.requestTrash() } label: {
                if model.working.contains(.trash) { WorkingLabel("Moving…", tint: Palette.cream) } else { Text("Move to \(TrashWording.name)…") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(count == 0 || model.isWorking)
            .help("Goes to the \(TrashWording.name), with Undo")
            .accessibilityHint(count == 0 ? "Select items first" : "Asks for confirmation before moving anything")
        } content: {
            if needsFDA { PermissionBanner() }
            ProtectionMessageBanner(model: model)
            reviewSummary(count: count)
            BrowserPrivacyCard(model: model).staggeredAppear(0)
            RecentItemsCard(model: model).staggeredAppear(1)
            WiFiCard(model: model).staggeredAppear(2)
            PermissionsCard(model: model).staggeredAppear(3)
        }
        .motionAnimation(Motion.spring, value: model.message)
        .motionAnimation(Motion.snappy, value: model.working)
        .sheet(item: Binding(get: { model.pendingTrash.map(PlanBox.init) }, set: { if $0 == nil { model.pendingTrash = nil } })) { _ in
            PrivacyConfirmSheet(model: model)
        }
    }

    private func reviewSummary(count: Int) -> some View {
        HStack(alignment: .center, spacing: Metrics.inner) {
            IconTile(symbol: "lock.shield", accent: Palette.mint, size: 48, prominent: true)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Metrics.pair) {
                Text("Privacy review").font(TypeScale.headline).accessibilityAddTraits(.isHeader)
                Text(count == 0 ? "Choose items to review before taking action." : "Review your selection before moving anything.")
                    .font(TypeScale.caption).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Removal is reversible where the \(TrashWording.name) supports it.")
                    .font(TypeScale.caption).foregroundStyle(Palette.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Metrics.inset)
            VStack(alignment: .trailing, spacing: Metrics.pair) {
                Text(Format.bytes(model.selectionBytes)).font(TypeScale.headline).monospacedDigit()
                Text(Format.items(count) + " selected").font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(Metrics.inner)
        .frame(maxWidth: .infinity, alignment: .leading)
        .insetSurface(cornerRadius: Metrics.cardRadius, tint: Palette.mint.opacity(0.10))
    }

    private func subtitle(_ count: Int) -> String {
        count == 0 ? "Nothing selected · goes to the \(TrashWording.name), with Undo"
                   : "\(Format.items(count)) selected · \(Format.bytes(model.selectionBytes)) · goes to the \(TrashWording.name), with Undo"
    }
}

private struct PlanBox: Identifiable {
    let plan: PrivacyCleaner.Plan
    var id: Int { 0 }
}
