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
        .motionAnimation(Motion.screen, value: flow.phase)
        .sheet(item: Binding(get: { flow.pendingTrash.map(PendingTrash.init) },
                             set: { if $0 == nil { flow.pendingTrash = nil } })) { pending in
            ConfirmTrashSheet(flow: flow, items: pending.items)
        }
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
    @State private var showStatus = false
    @Environment(AppModel.self) private var app
    let model: SmartCareModel
    let flow: ModuleFlow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        header
                        Spacer()
                        statusButton
                    }
                    VStack(alignment: .leading, spacing: Metrics.compact) {
                        header
                        statusButton
                    }
                }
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
                quickActions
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

    private var statusButton: some View {
        Button { showStatus.toggle() } label: {
            Label("System status", systemImage: "gauge.with.dots.needle.50percent")
        }
        .buttonStyle(SecondaryButtonStyle(compact: true))
        .popover(isPresented: $showStatus) {
            VStack(spacing: Metrics.control) {
                scanStatus
                diskStatus
            }
            .frame(width: 320)
            .padding(Metrics.section)
        }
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

    private var scanStatus: some View {
        statusPill(symbol: "clock.arrow.circlepath", label: "Last scan", value: lastRun)
            .padding(Metrics.inner).insetSurface(cornerRadius: Metrics.panelRadius)
    }

    private var diskStatus: some View {
        statusPill(symbol: "internaldrive", label: "Available storage", value: app.diskSpace.freeText ?? "Reading…")
            .padding(Metrics.inner).insetSurface(cornerRadius: Metrics.panelRadius)
    }

    private func statusPill(symbol: String, label: String, value: String) -> some View {
        HStack(spacing: Metrics.inset) {
            Image(systemName: symbol).foregroundStyle(Palette.freeAction).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(TypeScale.caption).foregroundStyle(Palette.secondary)
                Text(value).font(TypeScale.label).foregroundStyle(Palette.cream)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            Text("Open a module")
                .font(TypeScale.headline)
                .foregroundStyle(Palette.cream)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: Metrics.compact)],
                      spacing: Metrics.compact) {
                diagnosticCard(title: "Reclaim", detail: "Review caches, logs and temporary files.",
                               symbol: "leaf", accent: Palette.freeAction) { jump(to: .cleanup) }
                diagnosticCard(title: "Resource Monitor", detail: "Inspect resources and maintenance tasks.",
                               symbol: "waveform.path.ecg", accent: Palette.mint) { jump(to: .performance) }
                diagnosticCard(title: "Privacy & Integrity", detail: "Review privacy traces and permissions.",
                               symbol: "shield.lefthalf.filled", accent: Palette.auroraWarm) { jump(to: .protection) }
                diagnosticCard(title: "App Manager", detail: "Inspect installed apps and leftovers.",
                               symbol: "square.grid.2x2", accent: Palette.auroraWarm) { jump(to: .applications) }
            }
        }
    }

    private func diagnosticCard(
        title: String,
        detail: String,
        symbol: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Metrics.control) {
                IconTile(symbol: symbol, accent: accent, size: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(title).font(TypeScale.bodyStrong).foregroundStyle(Palette.cream)
                    Text(detail)
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(Metrics.inner)
            .glassSurface(cornerRadius: Metrics.panelRadius, elevation: .rest)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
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
