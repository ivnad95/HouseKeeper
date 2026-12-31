import HousekeepingCore
import SwiftUI

/// What the scan found and how much of it can move, then one row per group. Cards scroll under the header.
struct ResultsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotionEffective) private var reduceMotion
    let flow: ModuleFlow
    @Environment(\.animateEntrance) private var animateEntrance
    @State private var focusedGroupID: String?

    var body: some View {
        if let result = flow.result {
            content(result)
        }
    }

    @ViewBuilder private func content(_ result: ModuleResult) -> some View {
        let needsFDA = result.categories.contains { $0.needsPermission == .fullDiskAccess }
        let nonEmptyGroups = result.groups.filter { group in
            result.categories(in: group).contains { !$0.items.isEmpty || $0.needsPermission != nil || $0.isMeasuring }
        }
        Group {
            if flow.usesScanExperience && result.allItems.isEmpty && !needsFDA && !result.isPartial {
                ScrollView {
                    VStack(spacing: Metrics.gap) {
                        ScanNotices(flow: flow, result: result)
                        StatePanel(symbol: result.wasCancelled ? "stop.circle" : "checkmark.seal",
                                   tint: result.wasCancelled ? Palette.warning : Palette.mint,
                                   title: result.wasCancelled ? "No completed items to review" : "Nothing to review in this scan",
                                   message: result.wasCancelled
                                       ? "The completed categories contain no items. Scan again to check every category."
                                       : "No items matched in the folders this scan could read. Some locations need Full Disk Access.",
                                   layout: .panel)
                    }
                    .padding(Metrics.page)
                    .frame(maxWidth: .infinity)
                }
            } else if result.allItems.isEmpty && !needsFDA && !result.isPartial { // zero-byte leftovers still count (M22 D13)
                EmptyStateView(symbol: "checkmark.seal", tint: Palette.mint, title: "Nothing to review in this scan",
                               message: "An empty result can be a good result: no items matched in the folders this scan could read. Some locations need Full Disk Access, and other categories only appear after a deeper scan.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: Metrics.gap) {
                            if needsFDA { PermissionBanner() }
                            if flow.usesScanExperience { ScanNotices(flow: flow, result: result) }
                            if !result.allItems.isEmpty {
                                reclaimSummary(result)
                                if flow.usesScanExperience { ScanClassificationSummary(flow: flow) }
                            }
                            groupList(result, groups: nonEmptyGroups, proxy: proxy)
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
        }
        // Coming back from the review or a move, the rows are simply there.
        .environment(\.animateEntrance, animateEntrance && !flow.resultsWereShown)
        .onDisappear { flow.resultsWereShown = true }
        .pageHeader { header(result) }
        .pageFooter { footer(result) }
        // ⌘⌫ (M26 D10): the same confirm sheet as the Clean button.
        .focusedSceneValue(\.trashCommand, ScreenCommand(title: "Move Selected to \(TrashWording.name)", enabled: flow.selectedCount > 0) {
            flow.requestTrash(flow.selectedItems)
        })
    }

    private func reclaimSummary(_ result: ModuleResult) -> some View {
        let estimate = CleanupEstimate(items: flow.selectedItems)
        return VStack(alignment: .leading, spacing: Metrics.compact) {
            ResultFigures(flow: flow, result: result) { recommendedButton }
            reclaimExplanation(estimate, result: result)
        }
        .padding(Metrics.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.panelRadius, tint: (flow.style ?? ModuleStyle.of(flow.module)).accent.opacity(0.10))
    }

    private func reclaimExplanation(_ estimate: CleanupEstimate, result: ModuleResult) -> some View {
        VStack(alignment: .leading, spacing: Metrics.tight) {
            StayedBehindNote(flow: flow)
            ResultSelectionNote(flow: flow, result: result)
            Text("Moving items to the \(TrashWording.name) doesn't free space until you empty it.")
            if estimate.sharedBytes > 0 {
                Label("Up to \(Format.bytes(estimate.sharedBytes)) of the selection is shared with other files.",
                      systemImage: "link")
            }
        }
        .font(TypeScale.caption)
        .foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var recommendedButton: some View {
        Button("Select Recommended") { flow.selectRecommended() }
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .accessibilityHint("Replaces the current selection with recommended items.")
    }

    private func groupList(_ result: ModuleResult, groups: [CategoryGroup], proxy: ScrollViewProxy) -> some View {
        let palette: [Color] = [Palette.pool, Palette.turquoise, Palette.accentCyan, Palette.mint, Palette.auroraWarm]
        let segments = groups.enumerated().map { idx, group in
            let bytes = result.categories(in: group).reduce(Int64(0)) { $0 + $1.totalSize }
            return SegmentedResultBar.Segment(id: group.id, title: group.title, bytes: bytes, tint: palette[idx % palette.count])
        }
        return VStack(alignment: .leading, spacing: Metrics.compact) {
            SegmentedResultBar(segments: segments, totalBytes: result.totalSize, selectedID: focusedGroupID) { groupID in
                Motion.perform(reduceMotion, Motion.snappy) {
                    if focusedGroupID == groupID {
                        focusedGroupID = nil
                    } else {
                        focusedGroupID = groupID
                        flow.focusedGroupID = groupID
                        proxy.scrollTo(groupID, anchor: .center)
                    }
                }
            }
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                let isFocused = focusedGroupID == group.id
                GroupCard(
                    flow: flow,
                    group: group,
                    categories: result.categories(in: group),
                    isExpanded: isFocused,
                    isFocused: isFocused
                ) {
                    Motion.perform(reduceMotion, Motion.snappy) {
                        focusedGroupID = isFocused ? nil : group.id
                        if !isFocused { flow.focusedGroupID = group.id }
                    }
                }
                .id(group.id)
                .staggeredAppear(index)
                if index < groups.count - 1 { Divider().opacity(0.28) }
            }
        }
        .padding(Metrics.inner)
        .glassSurface(cornerRadius: Metrics.cardRadius, tint: Palette.auroraWarm.opacity(0.09))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scan categories")
    }

    private func header(_ result: ModuleResult) -> some View {
        let style = flow.style ?? ModuleStyle.of(flow.module)
        let subtitle = result.allItems.isEmpty ? "No items were found in the completed checks."
            : "Recommended items are selected. Review the rest."
        return PageHeader(subtitle: subtitle,
                          accent: style.accent, eyebrow: (style.symbol, style.title)) {
            Text(result.wasCancelled ? "Partial scan results" : result.isPartial ? "Scanning for files" :
                 result.allItems.isEmpty ? "Nothing found" : "Scan results")
                .font(TypeScale.display).tracking(-0.5)
                .accessibilityAddTraits(.isHeader)
        } actions: {
            Button("Review All") { flow.review() }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(result.allItems.isEmpty)
        }
    }

    private func footer(_ result: ModuleResult) -> some View {
        HStack {
            let seconds = result.finishedAt.timeIntervalSince(result.startedAt)
            let duration = seconds < 0.1 ? "under 0.1 s" : "\(seconds.formatted(.number.precision(.fractionLength(1)))) s"
            HStack(spacing: 0) {
                if result.isPartial {
                    Text("Still measuring large folders").workingText()
                } else if flow.usesScanExperience && result.wasCancelled {
                    Text("Scan stopped")
                } else {
                    Text("Scanned in \(duration)")
                }
                Text(" · nothing changes until you confirm")
            }
            .accessibilityElement(children: .combine)
            .font(TypeScale.caption)
            .foregroundStyle(Palette.secondary)
            Spacer()
            ReplaceScanButton(title: "Scan Again", symbol: "arrow.clockwise",
                              needsConfirmation: !result.allItems.isEmpty) { flow.startScan() }
            .buttonStyle(SecondaryButtonStyle())
            ReviewSelectedButton(flow: flow)
        }
        .padding(.horizontal, Metrics.page)
        .padding(.vertical, Metrics.control)
    }
}

/// One group: total, what it is, one chip, and one action (Clean what's preselected, or Review). Clicking the card
/// opens its review; clicking a segment in `SegmentedResultBar` or the disclosure pill expands categories inline.
private struct GroupCard: View {
    @Environment(\.reduceMotionEffective) private var reduceMotion
    let flow: ModuleFlow
    let group: CategoryGroup
    let categories: [CategoryResult]
    var isExpanded = false
    var isFocused = false
    var onToggleExpand: () -> Void = {}

    var body: some View {
        let items = categories.flatMap(\.items)
        let total = items.reduce(Int64(0)) { $0 + $1.allocatedSize }
        let selected = items.filter { flow.isSelected($0) }
        let accent = (flow.style ?? ModuleStyle.of(flow.module)).accent
        let visibleCategories = categories.filter { !$0.items.isEmpty || $0.needsPermission != nil || $0.isMeasuring }

        return VStack(alignment: .leading, spacing: Metrics.inset) {
            HStack(alignment: .center, spacing: Metrics.control) {
                TriCheckbox(state: flow.state(of: items), enabled: items.contains(where: \.canTrash),
                            label: "Select all in \(group.title)") {
                    flow.toggleAll(items)
                }
                Button {
                    flow.review(group: group)
                } label: {
                    HStack(spacing: Metrics.control) {
                        IconTile(symbol: group.symbol, accent: accent, size: 36, prominent: true)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Metrics.pair) {
                            Text(group.title).font(TypeScale.bodyStrong).foregroundStyle(Palette.cream)
                            Text(group.summary).font(TypeScale.caption).foregroundStyle(Palette.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: Metrics.inset)
                        VStack(alignment: .trailing, spacing: Metrics.pair) {
                            Text(Format.bytes(total)).font(TypeScale.bodyStrong).monospacedDigit()
                                .rollingNumber(Double(total))
                                .fixedSize()
                            Text("\(selected.count) selected")
                                .font(TypeScale.caption).monospacedDigit()
                                .rollingNumber(Double(selected.count))
                                .foregroundStyle(Palette.secondary)
                        }
                        Image(systemName: "chevron.right").font(TypeScale.caption).foregroundStyle(Palette.secondary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(ResultRowStyle())
                .accessibilityLabel("Review \(group.title), \(Format.bytes(total)), \(selected.count) selected")
            }
            HStack(spacing: Metrics.inset) {
                chip(items: items, selected: selected)
                if !visibleCategories.isEmpty {
                    Button {
                        onToggleExpand()
                    } label: {
                        Label(isExpanded ? "Hide categories" : visibleCategories.count == 1 ? "1 category" : "\(visibleCategories.count) categories",
                              systemImage: isExpanded ? "chevron.up" : "chevron.down")
                    }
                    .buttonStyle(QuietChipStyle(active: isExpanded))
                    .accessibilityLabel(isExpanded ? "Collapse \(group.title) categories" : "Expand \(group.title) categories")
                    .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                }
                Spacer(minLength: 0)
                if !selected.isEmpty {
                    Button("Review \(Format.bytes(selected.reduce(0) { $0 + $1.allocatedSize })) selected") {
                        flow.requestTrash(selected)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityLabel("Review selected items from \(group.title)")
                }
            }
            if isExpanded && !visibleCategories.isEmpty {
                VStack(spacing: Metrics.tight) {
                    ForEach(visibleCategories) { category in
                        categoryRow(category)
                    }
                }
                .padding(Metrics.compact)
                .insetSurface(cornerRadius: Metrics.panelRowRadius)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -Metrics.compact)))
            }
        }
        .padding(.horizontal, isFocused ? Metrics.compact : 0)
        .padding(.vertical, Metrics.inset)
        .background {
            if isFocused {
                RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous)
                    .fill(Palette.pool.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous)
                            .strokeBorder(Palette.pool.opacity(0.42), lineWidth: 1)
                    )
            }
        }
    }

    private func categoryRow(_ category: CategoryResult) -> some View {
        let catState = flow.state(ofCategory: category)
        let actionable = flow.hasActionable(category)
        return HStack(spacing: Metrics.compact) {
            if actionable {
                TriCheckbox(state: catState, enabled: true, label: category.info.title) {
                    flow.toggleAll(category.items)
                }
            } else {
                Image(systemName: "eye")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.tertiary)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
            }
            Button {
                flow.review(group: group)
                flow.focusedCategoryID = category.id
            } label: {
                HStack(spacing: Metrics.compact) {
                    Image(systemName: category.info.symbol)
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.accentCyan)
                        .frame(width: 16)
                    Text(category.info.title)
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.cream)
                        .lineLimit(2)
                    if let need = category.needsPermission {
                        StatusChip(need: need)
                    } else if category.isMeasuring {
                        Chip(text: "Measuring…", symbol: "hourglass", working: true)
                    } else {
                        Text(Format.items(category.items.count))
                            .font(TypeScale.caption)
                            .foregroundStyle(Palette.tertiary)
                    }
                    Spacer(minLength: 4)
                    Text(category.isMeasuring ? "—" : Format.bytes(category.totalSize))
                        .font(TypeScale.captionStrong)
                        .monospacedDigit()
                        .foregroundStyle(Palette.cream)
                    Image(systemName: "chevron.right")
                        .font(TypeScale.glyph)
                        .foregroundStyle(Palette.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ResultRowStyle(inset: Metrics.tight, cornerRadius: Metrics.rowRadius))
            .accessibilityLabel("Review \(category.info.title), \(Format.bytes(category.totalSize))")
            .accessibilityValue(categoryAccessibility(category))
        }
        .padding(.horizontal, Metrics.compact)
        .padding(.vertical, Metrics.inset)
    }

    private func categoryAccessibility(_ category: CategoryResult) -> String {
        if category.isMeasuring { return "Still measuring" }
        if category.needsPermission == .fullDiskAccess { return "Needs Full Disk Access" }
        if category.needsPermission == .administrator { return "Needs administrator access" }
        return Format.items(category.items.count)
    }

    /// The one chip: what needs attention first, otherwise how many items there are.
    @ViewBuilder private func chip(items: [ScanItem], selected: [ScanItem]) -> some View {
        let actionable = items.contains(where: \.canTrash)
        if categories.contains(where: \.isMeasuring) {
            Chip(text: "Measuring…", symbol: "hourglass", working: true)
        } else if let need = categories.compactMap(\.needsPermission).first {
            StatusChip(need: need)
        } else if !actionable && !items.isEmpty {
            Chip(text: "List only", symbol: "eye")
        } else if actionable && selected.isEmpty && !items.isEmpty {
            Chip(text: "Review first", symbol: "hand.raised")
        } else if !items.isEmpty {
            Chip(text: Format.items(items.count), symbol: "doc.on.doc")
        }
    }
}

struct PermissionBanner: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Metrics.gap) {
            IconTile(symbol: "lock.shield", accent: Palette.warning, size: 36)
            VStack(alignment: .leading, spacing: Metrics.pair) {
                Text("Some places need Full Disk Access").font(TypeScale.headline).accessibilityAddTraits(.isHeader)
                Text("macOS protects Mail, the \(TrashWording.name) and some app data. Allow HouseKeeper in System Settings, then scan again.")
                    .font(TypeScale.body)
                    .foregroundStyle(Palette.secondary)
            }
            Spacer()
            Button("Open System Settings") { model.openFullDiskAccessSettings() }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding(Metrics.section)
        .glassSurface(cornerRadius: Metrics.glassRadius, tint: Palette.warning.opacity(0.12))
        .accessibilityElement(children: .contain)
    }
}
