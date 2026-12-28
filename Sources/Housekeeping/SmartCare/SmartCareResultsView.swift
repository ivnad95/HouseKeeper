import HousekeepingCore
import SwiftUI

/// The hero total in the page header, a "grant access" card when a part couldn't read everything, one stat tile per
/// removable part (Cleanup, Duplicates, App Leftovers) and one per insight (privacy, startup). Cards scroll under
/// the header.
struct SmartCareResultsView: View {
    let model: SmartCareModel
    let flow: ModuleFlow
    @Environment(AppModel.self) private var app
    @State private var memory: MemoryFigures?

    var body: some View {
        if let result = flow.result {
            content(result)
        }
    }

    private var removableParts: [SmartCarePart] { model.scannedParts.filter(\.isRemovable) }
    private var insightParts: [SmartCarePart] { model.scannedParts.filter { !$0.isRemovable } }

    @ViewBuilder private func content(_ result: ModuleResult) -> some View {
        let needing = model.partsNeedingAccess
        Group {
            if model.scannedParts.isEmpty {
                ModuleEmptyState(symbol: "checklist", tint: Palette.mint, title: "Nothing to check", count: "0 checks",
                                 message: "Every check is turned off. Turn on the checks for System Overview in Settings › Scanning.",
                                 surface: .backdrop, actionTitle: "Open Settings") { app.showSettings("scanning") }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.gap) {
                        ScanNotices(flow: flow, result: result)
                        if !needing.isEmpty {
                            AccessCard(parts: needing) { model.openFullDiskAccess() }
                        }
                        if let report = model.report {
                            let stopped = report.summaries.filter { $0.note == "Stopped before this check finished." }
                            if !stopped.isEmpty {
                                Text("Not finished: " + ListFormatter.localizedString(byJoining: stopped.map { $0.part.title }) + ".")
                                    .font(TypeScale.caption)
                                    .foregroundStyle(Palette.secondary)
                            }
                        }
                        if !result.allItems.isEmpty {
                            resultHero(result)
                            ScanClassificationSummary(flow: flow)
                            resultGroups
                        } else {
                            StatePanel(symbol: "tray", tint: Palette.secondary,
                                       title: result.wasCancelled ? "No completed items to review" : "No removable items found",
                                       message: needing.isEmpty
                                           ? "The completed checks found no files to remove. Other checks may still have findings below."
                                           : "Some locations couldn't be read. Allow Full Disk Access and scan again to check them.",
                                       layout: .inline)
                                .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .rest)
                            if !removableParts.isEmpty { resultGroups }
                        }
#if !APP_STORE
                        if !result.allItems.isEmpty, app.showsProDiscovery {
                            ProPostScanSuggestion()
                        }
#endif
                        if let report = model.report,
                           let recommendation = SmartCareRecommendation.next(result: result, summaries: report.summaries) {
                            SmartCareNextStep(recommendation: recommendation, model: model, flow: flow)
                        }
                        if !insightParts.isEmpty {
                            HStack(spacing: Metrics.compact) {
                                SectionCaption("Worth a look")
                                Text("Review these findings in their own modules")
                                    .font(TypeScale.caption)
                                    .foregroundStyle(Palette.secondary)
                            }
                            .padding(.top, Metrics.inset)
                            .padding(.leading, Metrics.tight)
                            .accessibilityElement(children: .combine)
                            .staggeredAppear(4)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Metrics.gap)], spacing: Metrics.gap) {
                                ForEach(Array(insightParts.enumerated()), id: \.element) { index, part in
                                    insightCard(part)
                                        .staggeredAppear(5 + index)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Metrics.page)
                    .padding(.top, Metrics.header) // the header's fade ends here
                    .padding(.bottom, Metrics.section)
                }
#if HOUSEKEEPER_DEV
                .defaultScrollAnchor(Autopilot.scrollToEnd ? .bottom : .top)
#else
                .defaultScrollAnchor(.top)
#endif
            }
        }
        .pageHeader { header(result) }
        .pageFooter { footer(result) }
        .task {
            app.refreshProDiscovery()
            memory = await runBlocking { MemoryFigures.read() }
        }
    }

    private func resultHero(_ result: ModuleResult) -> some View {
        let availableNow = app.diskSpace.disk?.available
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Metrics.inner) { heroStats(result, availableNow: availableNow) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Metrics.inner)],
                      alignment: .leading, spacing: Metrics.inner) {
                heroStats(result, availableNow: availableNow)
            }
        }
        .padding(Metrics.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.cardRadius, tint: Palette.pool.opacity(0.10))
    }

    @ViewBuilder private func heroStats(_ result: ModuleResult, availableNow: Int64?) -> some View {
        heroStat("Found", value: Format.bytes(result.totalSize), tint: Palette.textPrimary)
        heroStat("Estimated movable", value: Format.bytes(flow.selectedMovableSize), tint: Palette.freeAction)
        if flow.readiness.heldSize > 0 || flow.readiness.heldCount > 0 {
            heroStat("Won't move as is", value: Format.bytes(flow.readiness.heldSize), tint: Palette.warning)
        }
        heroStat("Available now", value: availableNow.map { DiskSpaceFormat.bytes($0) } ?? "Unavailable",
                 tint: availableNow == nil ? Palette.warning : Palette.mint)
    }

    private func heroStat(_ label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Metrics.tight) {
            Text(label)
                .font(TypeScale.captionStrong)
                .foregroundStyle(Palette.secondary)
            Text(value)
                .font(TypeScale.statValue)
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var resultGroups: some View {
        if !removableParts.isEmpty {
            VStack(alignment: .leading, spacing: Metrics.compact) {
                Text("Review scan results")
                    .font(TypeScale.title)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(removableParts.enumerated()), id: \.element) { index, part in
                        if index > 0 { Divider().opacity(0.35) }
                        categoryRow(part)
                    }
                }
                .glassSurface(cornerRadius: Metrics.panelRadius, tint: Palette.freeAction.opacity(0.05))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func categoryRow(_ part: SmartCarePart) -> some View {
        let group = model.group(part)
        let items = group.map { flow.items(in: $0) } ?? []
        let total = items.reduce(Int64(0)) { $0 + $1.allocatedSize }
        let selectedCount = items.filter { flow.isSelected($0) }.count
        let needsAccess = model.summary(part)?.needsFullDiskAccess ?? false
        let stopped = model.summary(part)?.note == "Stopped before this check finished."
        return HStack(spacing: Metrics.control) {
            TriCheckbox(state: flow.state(of: items), enabled: items.contains(where: \.canTrash),
                        label: "Select all in \(part.title)") {
                flow.toggleAll(items)
            }

            Button {
                if let group, !items.isEmpty { flow.review(group: group) }
            } label: {
                HStack(spacing: Metrics.control) {
                    IconTile(symbol: part.symbol, accent: part.accent, size: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Metrics.tight) {
                        Text(part.title)
                            .font(TypeScale.bodyStrong)
                            .foregroundStyle(Palette.textPrimary)
                        Text(stopped ? "Stopped before this check finished." : part.cardDetail)
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        if needsAccess && !items.isEmpty {
                            Label("Some locations need Full Disk Access", systemImage: "lock")
                                .font(TypeScale.caption)
                                .foregroundStyle(Palette.warning)
                        }
                    }
                    Spacer(minLength: Metrics.compact)
                    VStack(alignment: .trailing, spacing: Metrics.tight) {
                        Text(stopped ? "Stopped" : items.isEmpty && needsAccess ? "Needs access" : Format.bytes(total))
                            .font(TypeScale.bodyStrong)
                            .monospacedDigit()
                            .foregroundStyle(items.isEmpty && needsAccess ? Palette.warning : Palette.textPrimary)
                        if !items.isEmpty {
                            Text("\(selectedCount) of \(items.count) selected")
                                .font(TypeScale.caption)
                                .monospacedDigit()
                                .foregroundStyle(Palette.secondary)
                        }
                    }
                    .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.secondary)
                        .opacity(items.isEmpty ? 0 : 1)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(OverviewResultRowStyle())
            .disabled(items.isEmpty)
            .accessibilityLabel("Review \(part.title)")
            .accessibilityValue(stopped ? "Stopped before this check finished." :
                "\(Format.items(items.count)), \(Format.bytes(total)), \(selectedCount) selected"
                + (needsAccess ? ", needs Full Disk Access" : ""))
        }
        .padding(.horizontal, Metrics.inner)
        .padding(.vertical, Metrics.inner)
    }

    @ViewBuilder private func insightCard(_ part: SmartCarePart) -> some View {
        if let summary = model.summary(part) {
            if part == .privacy {
                PrivacyCard(summary: summary) { model.openProtection() }
            } else {
                StartupCard(summary: summary) { model.openPerformance() }
            }
        }
    }

    private func header(_ result: ModuleResult) -> some View {
        let style = ModuleStyle.of(.smartCare)
        let held = flow.readiness.heldCount
        let subtitle = result.allItems.isEmpty ? "No items were found in the completed checks."
            : "\(Format.bytes(flow.selectedMovableSize)) estimated movable"
            + (held > 0 ? " · \(Format.items(held)) selected won't move as is" : "")
            + " · only recommended items start selected"
        return PageHeader(subtitle: subtitle,
                          accent: style.accent, eyebrow: (style.symbol, style.title)) {
            if result.wasCancelled {
                Text("Partial scan results").font(TypeScale.display)
            } else if result.allItems.isEmpty {
                Text(model.partsNeedingAccess.isEmpty ? "No removable items" : "Scan needs access")
                    .font(TypeScale.display)
            } else {
                Text("Scan results").font(TypeScale.display)
            }
        } actions: {
            Button("Review All") { flow.review() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(result.allItems.isEmpty)
            Text("\(Format.bytes(result.totalSize)) found")
                .font(TypeScale.bodyStrong).monospacedDigit().foregroundStyle(Palette.secondary)
        }
    }

    private func footer(_ result: ModuleResult) -> some View {
        let disk = app.diskSpace.disk
        let diskRatio = disk.map { $0.total > 0 ? Double($0.used) / Double($0.total) : 0 } ?? 0
        let memTotal = Double(ProcessInfo.processInfo.physicalMemory)
        let memUsed = Double(memory?.used ?? 0)
        let memRatio = memTotal > 0 ? min(1, memUsed / memTotal) : 0

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Metrics.gap) {
                statusBar(title: "Macintosh HD",
                          detail: disk.map { "\(DiskSpaceFormat.bytes($0.available)) free" } ?? "Unavailable",
                          fraction: diskRatio,
                          tint: Palette.auroraWarm)
                statusBar(title: "Memory",
                          detail: memory.map { Format.memory($0.used) } ?? "Unavailable",
                          fraction: memRatio,
                          tint: Palette.mint)
                Spacer(minLength: Metrics.compact)
                footerActions(result)
            }
            HStack(spacing: Metrics.compact) {
                Text(result.wasCancelled ? "Scan stopped" : "\(Format.items(flow.selectedCount)) selected")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                Spacer(minLength: 0)
                footerActions(result)
            }
        }
        .padding(.horizontal, Metrics.page)
        .padding(.vertical, Metrics.control)
    }

    @ViewBuilder private func footerActions(_ result: ModuleResult) -> some View {
        ReplaceScanButton(title: "Scan Again", symbol: "arrow.clockwise",
                          needsConfirmation: !result.allItems.isEmpty) { flow.startScan() }
        .buttonStyle(SecondaryButtonStyle())

        Button {
            flow.requestTrash(flow.selectedItems)
        } label: {
            Label(flow.selectedMovableCount > 0
                  ? "Review Selected (\(Format.bytes(flow.selectedMovableSize)) est.)"
                  : "Review Selected", systemImage: "trash")
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(flow.selectedCount == 0 || flow.stoppingScan)
        .accessibilityHint("Opens confirmation before moving files to the \(TrashWording.name)")
    }

    private func statusBar(title: String, detail: String, fraction: Double, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                Text(detail)
                    .font(TypeScale.caption)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.stroke.opacity(0.35))
                    Capsule().fill(tint).frame(width: max(4, geo.size.width * min(1, max(0, fraction))))
                }
            }
            .frame(width: 120, height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
    }
}

/// Keeps the explanation readable when a check has no items to review.
private struct OverviewResultRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
