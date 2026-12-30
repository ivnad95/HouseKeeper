import HousekeepingCore
import SwiftUI

/// Reclaim's starting screen: what the scan checks and how the findings are classified.
struct ReclaimLandingView: View {
    let flow: ModuleFlow?

    var body: some View {
        let style = ModuleStyle.of(.cleanup)
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                LandingHeading(title: style.title, claim: "Find caches, logs and build data, then choose what to remove.")

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: Metrics.block) {
                        introduction
                            .frame(minWidth: 300, maxWidth: .infinity, alignment: .leading)
                        artwork
                    }
                    introduction
                }
                .padding(Metrics.block)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: Metrics.cardRadius, tint: style.accent.opacity(0.10), elevation: .raised)

                VStack(alignment: .leading, spacing: Metrics.control) {
                    Text("What Reclaim checks")
                        .font(TypeScale.headline)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: Metrics.control)],
                              alignment: .leading, spacing: Metrics.control) {
                        ForEach(groups) { group in
                            let categories = CleanupCatalog.all.filter { $0.group.id == group.id }
                            HStack(alignment: .top, spacing: Metrics.control) {
                                IconTile(symbol: group.symbol, accent: style.accent, size: 32)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: Metrics.tight) {
                                    Text(group.title).font(TypeScale.bodyStrong)
                                    Text(categories.prefix(3).map(\.title).joined(separator: ", ")
                                         + (categories.count > 3 ? " and more" : ""))
                                        .font(TypeScale.caption)
                                        .foregroundStyle(Palette.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(Metrics.inner)
                            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: .infinity, alignment: .topLeading)
                            .insetSurface(cornerRadius: Metrics.panelRadius)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: Metrics.control) {
                    Text("How findings are classified")
                        .font(TypeScale.headline)
                        .accessibilityAddTraits(.isHeader)
                    CleaningTierLegend()
                    Label("Active projects and protected files stay in place. You confirm every move.",
                          systemImage: "checkmark.shield")
                        .font(TypeScale.caption)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Metrics.section)
                .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .rest)
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.section)
            .frame(maxWidth: 1040, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    private var groups: [CategoryGroup] {
        var seen = Set<String>()
        return CleanupCatalog.all.compactMap { seen.insert($0.group.id).inserted ? $0.group : nil }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            Text("Make room, with every step reviewed")
                .font(TypeScale.title)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Only recommended items start selected. Items that need your attention are listed separately, with the reason.")
                .font(TypeScale.body)
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let flow {
                LandingScanButton { flow.startScan() }
            }
            Label("Scanning only reads your files.", systemImage: "eye")
                .font(TypeScale.caption)
                .foregroundStyle(Palette.secondary)
        }
    }

    private var artwork: some View {
        let style = ModuleStyle.of(.cleanup)
        return ZStack {
            ForEach(0..<3) { index in
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(style.accent.opacity(0.08 + Double(index) * 0.04))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(style.accent.opacity(0.28), lineWidth: 1)
                    }
                    .frame(width: 132, height: 88)
                    .rotationEffect(.degrees(Double(index - 1) * 12))
                    .offset(x: CGFloat(index - 1) * 18, y: CGFloat(index - 1) * -12)
            }
            IconTile(symbol: style.symbol, accent: style.accent, size: 72, prominent: true)
        }
        .frame(width: 210, height: 150)
        .accessibilityHidden(true)
    }
}

struct ReclaimScanningView: View {
    let flow: ModuleFlow
    @Environment(AppModel.self) private var model
    @State private var confirmStop = false
    @State private var startedAt = Date()

    var body: some View {
        let statuses = flow.categoryStatuses
        ScanPage(stage: ScanStage(style: .of(.cleanup), title: "Scanning for files to review", roots: model.roots,
                                  startedAt: startedAt, stopping: flow.stoppingScan,
                                  headline: .bytes("found so far") { flow.categoryStatuses.foundBytes },
                                  completed: statuses.completed, unit: "categories", step: statuses.currentStep,
                                  discoveries: statuses.discoveryCount, items: { flow.itemsVisited },
                                  path: { flow.currentPath }),
                 stop: { confirmStop = true }) {
            ScanChecks(title: "Categories", statuses: statuses, preparing: "Preparing categories…",
                       message: "Reading installed apps and checking for active projects.")
        }
        .onAppear { startedAt = Date() }
        .scanStopDialog(flow: flow, isPresented: $confirmStop)
    }
}

/// Every category reports its own state, because several run in parallel.
struct LiveScanCategories: View {
    let statuses: [ScanCategoryStatus]
    var compact = false
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        if compact {
            VStack(alignment: .leading, spacing: Metrics.inset) {
                ForEach(compactStatuses) { status in row(status) }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: Metrics.compact)],
                      alignment: .leading, spacing: Metrics.compact) {
                ForEach(statuses) { status in row(status) }
            }
        }
    }

    /// In the menu bar, show active categories first, then the most recently listed finished ones.
    private var compactStatuses: [ScanCategoryStatus] {
        let active = statuses.filter { $0.state == .scanning }
        let finished = statuses.filter { $0.state == .finished && $0.itemCount > 0 }
        let rest = statuses.filter { status in
            !active.contains(where: { $0.id == status.id }) && !finished.contains(where: { $0.id == status.id })
        }
        return Array((active + finished + rest).prefix(4))
    }

    private func row(_ status: ScanCategoryStatus) -> some View {
        HStack(spacing: Metrics.compact) {
            Image(systemName: symbol(status))
                .font(TypeScale.captionStrong)
                .foregroundStyle(tint(status))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(status.title)
                .font(TypeScale.label)
                .foregroundStyle(status.state == .waiting ? Palette.secondary : Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Metrics.tight)
            VStack(alignment: .trailing, spacing: 0) {
                Text(status.label)
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                if status.state == .finished && status.bytes > 0 {
                    Text(Format.bytes(status.bytes))
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.textPrimary)
                        .transition(.blurFade)
                }
            }
            .monospacedDigit()
            .fixedSize()
        }
        .padding(.horizontal, Metrics.control)
        .padding(.vertical, Metrics.compact)
        .frame(maxWidth: .infinity, minHeight: compact ? 28 : 44, alignment: .leading)
        .insetSurface(cornerRadius: Metrics.panelRowRadius,
                      tint: status.state == .scanning ? Palette.freeAction.opacity(0.08) : nil)
        .motionAnimation(Motion.screen, value: status.state)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.title)
        .accessibilityValue(status.state == .finished && status.bytes > 0
                            ? "Finished, \(status.label), \(Format.bytes(status.bytes))" : status.label)
    }

    private func symbol(_ status: ScanCategoryStatus) -> String {
        switch status.state {
        case .waiting: "circle"
        case .scanning: "arrow.triangle.2.circlepath"
        case .cancelled: "stop.circle"
        case .finished: status.needsPermission ? "lock.fill" : "checkmark.circle.fill"
        }
    }

    private func tint(_ status: ScanCategoryStatus) -> Color {
        switch status.state {
        case .waiting, .cancelled: Palette.secondary
        case .scanning: Palette.freeAction
        case .finished: status.needsPermission ? Palette.warning : Palette.mint
        }
    }
}

extension View {
    func scanStopDialog(flow: ModuleFlow, isPresented: Binding<Bool>) -> some View {
        confirmationDialog("Stop scanning?", isPresented: isPresented) {
            Button("Stop and Review Completed") { flow.stopAndKeepResults() }
            Button("Stop and Discard", role: .destructive) { flow.stopScan() }
            Button("Keep Scanning", role: .cancel) {}
        } message: {
            Text("Nothing has been changed by scanning. Completed categories can be reviewed; unfinished categories are discarded.")
        }
    }
}

/// Explains an incomplete scan and lists locations that couldn't be read.
struct ScanNotices: View {
    let flow: ModuleFlow
    let result: ModuleResult
    @State private var confirmStop = false

    private var issues: [CategoryResult] {
        result.categories.filter { category in
            !category.isMeasuring && (category.unreadableCount > 0 ||
                (category.note != nil && category.items.isEmpty && category.needsPermission == nil))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.compact) {
            if result.isPartial {
                HStack(alignment: .center, spacing: Metrics.inner) {
                    WorkingSpinner(size: 16).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Metrics.pair) {
                        Text(flow.stoppingScan ? "Stopping the scan…" : "Scan in progress")
                            .font(TypeScale.bodyStrong)
                        Text("\(result.categories.filter { !$0.isMeasuring }.count) of \(result.categories.count) categories finished. You can review completed categories now.")
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Metrics.compact)
                    Button("Stop Scan") { confirmStop = true }
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .disabled(flow.stoppingScan || flow.phase == .acting)
                }
                .padding(Metrics.inner)
                .insetSurface(tint: Palette.freeAction.opacity(0.08))
                if !flow.categoryStatuses.isEmpty {
                    DisclosureGroup("Live categories") {
                        LiveScanCategories(statuses: flow.categoryStatuses.filter { $0.state != .finished })
                            .padding(.top, Metrics.compact)
                    }
                    .font(TypeScale.caption)
                    .padding(.horizontal, Metrics.inner)
                }
            } else if result.wasCancelled {
                notice(symbol: "stop.circle", title: "Scan stopped",
                       message: "Only completed checks are shown. Scan again to check everything.", tint: Palette.warning)
            }
            if !issues.isEmpty {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: Metrics.inset) {
                        ForEach(issues) { category in
                            VStack(alignment: .leading, spacing: Metrics.pair) {
                                Text(category.info.title).font(TypeScale.captionStrong)
                                if category.unreadableCount > 0 {
                                    Text(category.unreadableCount == 1
                                         ? "1 folder couldn't be read, so the size may be understated."
                                         : "\(category.unreadableCount) folders couldn't be read, so the size may be understated.")
                                        .font(TypeScale.caption)
                                }
                                if let note = category.note {
                                    Text(note).font(TypeScale.caption)
                                }
                            }
                            .foregroundStyle(Palette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, Metrics.compact)
                } label: {
                    Label("Some locations need attention", systemImage: "exclamationmark.triangle")
                        .font(TypeScale.bodyEmphasis)
                        .foregroundStyle(Palette.warning)
                }
                .padding(Metrics.inner)
                .insetSurface(tint: Palette.warning.opacity(0.08))
            }
        }
        .scanStopDialog(flow: flow, isPresented: $confirmStop)
    }

    private func notice(symbol: String, title: String, message: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: Metrics.control) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Metrics.pair) {
                Text(title).font(TypeScale.bodyStrong)
                Text(message).font(TypeScale.caption).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Metrics.inner)
        .insetSurface(tint: tint.opacity(0.08))
        .accessibilityElement(children: .combine)
    }
}

/// Counts of the findings by classification. Each entry opens the review filtered to that classification.
struct ScanClassificationSummary: View {
    let flow: ModuleFlow

    var body: some View {
        let counts = counts
        VStack(alignment: .leading, spacing: Metrics.compact) {
            Text("Findings by classification")
                .font(TypeScale.bodyStrong)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.compact) { entries(counts) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Metrics.compact)], spacing: Metrics.compact) {
                    entries(counts)
                }
            }
        }
    }

    private func entries(_ counts: [CleaningTier: Int]) -> some View {
        ForEach(CleaningTier.allCases) { tier in
            let count = counts[tier] ?? 0
            Button {
                flow.review(tier: tier)
            } label: {
                HStack(spacing: Metrics.inset) {
                    Image(systemName: tier.symbol)
                        .foregroundStyle(tier.colour)
                        .accessibilityHidden(true)
                    Text(tier.title)
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Metrics.tight)
                    Text(Format.items(count))
                        .font(TypeScale.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondary)
                        .fixedSize()
                }
                .padding(.horizontal, Metrics.inner)
                .padding(.vertical, Metrics.control)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .insetSurface(cornerRadius: Metrics.panelRowRadius)
                .contentShape(Rectangle())
            }
            .buttonStyle(ResultRowStyle(inset: 0))
            .disabled(count == 0)
            .help(tier.explanation)
            .accessibilityLabel("\(tier.title), \(Format.items(count))")
            .accessibilityHint(count == 0 ? "" : "Opens these items for review")
        }
    }

    private var counts: [CleaningTier: Int] {
        var counts: [CleaningTier: Int] = [:]
        var seen = Set<String>()
        for category in flow.result?.categories ?? [] {
            for item in category.items where seen.insert(item.id).inserted {
                let tier = flow.classification(for: item, category: category)
                counts[tier, default: 0] += 1
            }
        }
        return counts
    }
}
