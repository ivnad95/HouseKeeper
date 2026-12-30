import HousekeepingCore
import SwiftUI

/// Smart Care: landing → scanning (one row per part) → results (part and insight cards) →
/// the shared review → confirm → acting → summary with Undo.
struct SmartCareView: View {
    let model: SmartCareModel
    let flow: ModuleFlow
    @Environment(\.reduceMotionEffective) private var reduceMotion

    init(model: SmartCareModel) {
        self.model = model
        flow = model.flow
    }

    var body: some View {
        ZStack {
            switch flow.phase {
            case .landing: SmartCareLanding(model: model, flow: flow).transition(.blurFade)
            case .scanning: SmartCareScanningView(model: model, flow: flow).transition(.blurFade)
            case .results: SmartCareResultsView(model: model, flow: flow).transition(.blurFade)
            case .review: ReviewView(flow: flow).transition(.blurFade)
            case .acting: ActingView(flow: flow).transition(.blurFade)
            case .summary: SummaryView(flow: flow).transition(.blurFade)
            }
        }
        .hostsFlow(flow)
    }
}

/// System Overview: live intelligence dashboard.
struct SmartCareLanding: View {
    let model: SmartCareModel
    let flow: ModuleFlow

    var body: some View {
        SystemOverviewDashboard(model: model, flow: flow)
    }
}

struct SystemOverviewDashboard: View {
    @Environment(AppModel.self) private var app
    let model: SmartCareModel
    let flow: ModuleFlow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                header
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Metrics.gap) {
                        brandHero.frame(minWidth: 300, idealWidth: 300, maxWidth: .infinity)
                        storageCapacityBand.frame(minWidth: 300, idealWidth: 300, maxWidth: .infinity)
                    }
                    VStack(spacing: Metrics.gap) {
                        brandHero
                        storageCapacityBand
                    }
                }
                includedChecks
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.section)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { app.diskSpace.setVisible(true, consumer: "home-overview") }
        .onDisappear { app.diskSpace.setVisible(false, consumer: "home-overview") }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Metrics.tight) {
            Text("System Overview")
                .font(TypeScale.page)
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Text("Check storage, privacy and background items together. \(lastRun).")
                .font(TypeScale.body)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var brandHero: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            HStack(alignment: .center, spacing: Metrics.inner) {
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(model.enabledParts.isEmpty ? "No checks selected" : "Ready to scan")
                        .font(TypeScale.title)
                        .foregroundStyle(Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(model.enabledParts.count == 1 ? "1 check enabled" : "\(model.enabledParts.count) checks enabled")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                HomeMacScene3D()
                    .frame(width: 112, height: 72)
                    .accessibilityHidden(true)
            }
            Text(model.enabledParts.isEmpty
                 ? "Choose the checks to include in Settings › Scanning."
                 : "Find files to review and see which areas need your attention. Only recommended items start selected.")
                .font(TypeScale.body)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.inner) {
                Button {
                    flow.startScan()
                } label: {
                    Label("Start Scan", systemImage: "waveform.path.ecg")
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(model.enabledParts.isEmpty)
                .accessibilityHint("Scanning only reads. Nothing changes until you confirm.")
                Label("Read-only scan", systemImage: "checkmark.shield")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(Metrics.card)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .glassSurface(cornerRadius: Metrics.cardRadius, tint: Palette.pool.opacity(0.12), elevation: .raised)
    }

    private var storageCapacityBand: some View {
        let disk = app.diskSpace.disk
        let used = disk?.used ?? 0
        let ratio = DiskSpaceFormat.usedRingFraction(disk)

        return VStack(alignment: .leading, spacing: Metrics.inner) {
            Label("Mac storage", systemImage: "internaldrive")
                .font(TypeScale.headline)
                .accessibilityAddTraits(.isHeader)
            if let disk {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.inset) {
                    Text(DiskSpaceFormat.bytes(disk.available))
                        .font(TypeScale.statValue)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                    Text("available of \(DiskSpaceFormat.bytes(disk.total))")
                        .font(TypeScale.body)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.cream.opacity(0.14))
                        Capsule()
                            .fill(Palette.freeAction)
                            .frame(width: geo.size.width * ratio)
                    }
                }
                .frame(height: 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Mac storage used")
                .accessibilityValue(DiskSpaceFormat.usedPercent(disk).map {
                    "\($0) percent, \(DiskSpaceFormat.bytes(used)) of \(DiskSpaceFormat.bytes(disk.total))"
                } ?? "not measured")
                HStack {
                    Text("\(DiskSpaceFormat.bytes(used)) used")
                    Spacer()
                    Text("\(DiskSpaceFormat.usedPercentText(disk)) used")
                }
                .font(TypeScale.caption)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
            } else {
                HStack(spacing: Metrics.compact) {
                    WorkingSpinner(size: 14).accessibilityHidden(true)
                    Text("Measuring storage…")
                        .font(TypeScale.body)
                        .foregroundStyle(Palette.secondary)
                }
            }
            Button("Explore Storage Atlas") { jump(to: .spaceLens) }
                .buttonStyle(LinkButtonStyle())
        }
        .padding(Metrics.card)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .glassSurface(cornerRadius: Metrics.cardRadius)
    }

    private var includedChecks: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack {
                Text("Included checks")
                    .font(TypeScale.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Change Checks…") { app.showSettings("scanning") }
                    .buttonStyle(LinkButtonStyle())
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: Metrics.compact)],
                      alignment: .leading, spacing: Metrics.compact) {
                ForEach(SmartCarePart.allCases, id: \.self) { part in
                    let enabled = model.enabledParts.contains(part)
                    VStack(alignment: .leading, spacing: Metrics.inset) {
                        HStack(spacing: Metrics.inset) {
                            Image(systemName: part.symbol)
                                .foregroundStyle(enabled ? part.accent : Palette.secondary)
                                .accessibilityHidden(true)
                            Text(part.title).font(TypeScale.bodyStrong)
                        }
                        Text(part.shortDetail)
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Label(enabled ? "Included" : "Turned off",
                              systemImage: enabled ? "checkmark.circle" : "minus.circle")
                            .font(TypeScale.caption)
                            .foregroundStyle(enabled ? Palette.mint : Palette.secondary)
                    }
                    .padding(Metrics.inner)
                    .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                    .insetSurface(cornerRadius: Metrics.panelRadius)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func jump(to module: ModuleID) {
        app.seenModules.insert(module)
        app.navigate(to: .module(module))
    }

    private var lastRun: String {
        guard let date = app.settings.lastSmartCare else { return "No previous scan" }
        return "Last run " + date.formatted(.relative(presentation: .named))
    }
}

/// One enabled part as a pill.
struct PartChip: View {
    let part: SmartCarePart

    var body: some View {
        HStack(spacing: Metrics.inset) {
            Image(systemName: part.symbol).foregroundStyle(part.accent)
            Text(part.title).foregroundStyle(Palette.cream.opacity(0.86))
        }
        .font(TypeScale.label)
        .chipSurface(tint: Palette.cream)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Checks \(part.title)")
    }
}
