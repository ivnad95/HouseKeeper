import AppKit
import HousekeepingCore
import SwiftUI

/// The Clean area of the disk card, one view per step. Nothing moves until "Move to Trash" in the confirmation.
struct CompanionCleanPanel: View {
    let cleaner: CompanionCleaner
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            switch cleaner.phase {
            case .idle:
                CleanIdleRow(cleaner: cleaner).transition(.blurFade)
            case .scanning:
                CleanScanningRow(cleaner: cleaner).transition(.blurFade)
            case .found(let plan) where plan.isEmpty:
                CleanNothingFound(cleaner: cleaner, plan: plan).transition(.blurFade)
            case .found(let plan):
                CleanFoundView(cleaner: cleaner, plan: plan).transition(.blurFade)
            case .confirming(let plan):
                CleanConfirmView(cleaner: cleaner, plan: plan)
                    .transition(.blurFade.combined(with: .scale(scale: 0.96, anchor: .top)))
            case .cleaning(let plan):
                CleanWorkingRow(symbol: "trash", text: "Moving \(Format.items(plan.count)) to the \(TrashWording.name)…").transition(.blurFade)
            case .cleaned(let receipt):
                CleanDoneView(cleaner: cleaner, receipt: receipt).transition(.blurFade.combined(with: .scale(scale: 0.94)))
            case .undoing(let receipt):
                CleanWorkingRow(symbol: "arrow.uturn.backward", text: "Putting back \(Format.items(receipt.moved))…")
                    .transition(.blurFade)
            case .restored(let receipt, let restored, let failures):
                CleanRestoredView(cleaner: cleaner, receipt: receipt, restored: restored, failures: failures)
                    .transition(.blurFade.combined(with: .scale(scale: 0.94)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .motionAnimation(Motion.spring, value: cleaner.phase)
    }
}

private struct CleanIdleRow: View {
    let cleaner: CompanionCleaner
    @State private var taps = 0
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack(alignment: .top, spacing: Metrics.control) {
                IconTile(symbol: ModuleStyle.of(.cleanup).symbol, accent: Palette.freeAction, size: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(cleaner.scanWasCancelled ? "Scan stopped" : "Find recommended items")
                        .font(TypeScale.bodyStrong)
                        .accessibilityAddTraits(.isHeader)
                    Text(cleaner.scanWasCancelled
                         ? "No recommended items are listed. You can scan again."
                         : "Look for caches and logs that apps rebuild. Nothing moves until you confirm.")
                        .font(TypeScale.caption)
                        .foregroundStyle(CompanionInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Metrics.compact) {
                Button {
                    taps += 1
                    cleaner.scan()
                } label: {
                    Label(cleaner.scanWasCancelled ? "Scan Again" : "Scan", systemImage: "scope")
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : taps)
                }
                .buttonStyle(PillButtonStyle(tint: Palette.freeAction, prominent: true))
                .accessibilityLabel("Scan for recommended items")
                .help("Looks for recommended items. Nothing moves until you confirm.")
                Button("Open Reclaim") { cleaner.companion?.openCleanup() }
                    .buttonStyle(PillButtonStyle())
                Spacer(minLength: 0)
            }
        }
    }
}

private struct CleanScanningRow: View {
    let cleaner: CompanionCleaner
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        let statuses = cleaner.categoryStatuses
        let done = statuses.finishedCategoryCount
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack(spacing: Metrics.control) {
                Image(systemName: ModuleStyle.of(.cleanup).symbol)
                    .font(TypeScale.subtitle.weight(.semibold))
                    .foregroundStyle(Palette.freeAction)
                    .frame(width: 30, height: 30)
                    .symbolEffect(.variableColor.iterative.reversing, isActive: !reduceMotion)
                    .symbolEffectsRemoved(reduceMotion)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    Text(cleaner.scanWasCancelled ? "Stopping the scan…" : "Looking for recommended items…")
                        .font(TypeScale.bodyStrong)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(cleaner.itemsVisited.formatted()) files checked")
                        .font(TypeScale.caption).monospacedDigit().foregroundStyle(CompanionInk.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            if statuses.isEmpty {
                ProgressView().progressViewStyle(.linear)
                    .accessibilityLabel("Preparing the scan")
            } else {
                ProgressView(value: Double(done), total: Double(statuses.count))
                    .tint(Palette.freeAction)
                    .accessibilityLabel("Completed categories")
                    .accessibilityValue("\(done) of \(statuses.count)")
                Text("\(done) of \(statuses.count) categories finished")
                    .font(TypeScale.caption).monospacedDigit()
                    .foregroundStyle(CompanionInk.secondary)
                LiveScanCategories(statuses: statuses, compact: true)
            }
            HStack(spacing: Metrics.compact) {
                Button("Stop and Review") { cleaner.stopAndKeepResults() }
                    .buttonStyle(PillButtonStyle())
                    .disabled(done == 0 || cleaner.scanWasCancelled)
                    .help("Keeps completed categories and discards unfinished ones.")
                Spacer(minLength: 0)
                Button("Cancel Scan") { cleaner.cancelScan() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .help("Stops looking and discards this scan. Nothing has been moved.")
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct CleanFoundView: View {
    let cleaner: CompanionCleaner
    let plan: QuickCleanPlan
    @Environment(\.reduceMotionEffective) private var reduceMotion
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            if cleaner.scanWasCancelled {
                Label("Scan stopped. Only completed categories are included.", systemImage: "stop.circle")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: Metrics.inset) {
                CountingBytes(bytes: plan.bytes)
                    .font(TypeScale.cardStat)
                    .foregroundStyle(CompanionInk.primary)
                Text("recommended").font(TypeScale.rowDetail).foregroundStyle(CompanionInk.secondary)
                Spacer(minLength: 4)
                CloseButton(label: "Dismiss") { cleaner.done() }
            }
            HStack {
                ClassificationChip(tier: .recommended, compact: true)
                Text(Format.items(plan.count))
                    .font(TypeScale.caption).foregroundStyle(CompanionInk.secondary)
                Spacer(minLength: 0)
            }
            VStack(spacing: Metrics.tight) {
                ForEach(Array((showAll ? plan.categories : plan.top(3)).enumerated()), id: \.element.id) { index, category in
                    CategoryRow(category: category, share: plan.bytes > 0 ? Double(category.bytes) / Double(plan.bytes) : 0)
                        .staggeredAppear(index)
                }
            }
            if plan.categories.count > 3 {
                Button(showAll ? "Show Fewer" : "Show All \(plan.categories.count) Categories") {
                    Motion.perform(reduceMotion, Motion.quick) { showAll.toggle() }
                }
                .buttonStyle(LinkButtonStyle())
                .font(TypeScale.caption)
            }
            if plan.needsAccess {
                Label("Some places need Full Disk Access to check.", systemImage: "lock.shield")
                    .font(TypeScale.caption).foregroundStyle(Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.compact) { actions }
                VStack(alignment: .leading, spacing: Metrics.compact) { actions }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            cleaner.requestClean()
        } label: {
            Label("Review \(Format.bytes(plan.bytes))…", systemImage: "trash")
        }
        .buttonStyle(PillButtonStyle(tint: Palette.freeAction, prominent: true))
        Button("Open Reclaim") { cleaner.companion?.openCleanup() }
            .buttonStyle(PillButtonStyle())
            .help("Opens Reclaim in the main window, with every category to review.")
    }
}

private struct CategoryRow: View {
    let category: QuickCleanPlan.Category
    let share: Double
    @State private var grown = false
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        HStack(spacing: Metrics.compact) {
            Image(systemName: category.symbol)
                .font(TypeScale.micro)
                .foregroundStyle(Palette.accentCyan.opacity(0.9))
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(category.title).font(TypeScale.label.weight(.regular)).foregroundStyle(CompanionInk.primary).lineLimit(1)
            Spacer(minLength: 6)
            Capsule().fill(Palette.accentCyan.opacity(0.55))
                .frame(width: 44 * (grown || reduceMotion ? max(share, 0.04) : 0.04), height: 4)
                .frame(width: 44, alignment: .leading)
                .accessibilityHidden(true)
            Text(Format.bytes(category.bytes)).font(TypeScale.note.weight(.medium)).monospacedDigit()
                .foregroundStyle(CompanionInk.secondary)
                .frame(minWidth: 58, alignment: .trailing)
        }
        .padding(.horizontal, Metrics.compact)
        .padding(.vertical, Metrics.inset)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.cream.opacity(0.05)))
        .onAppear { Motion.perform(reduceMotion, Motion.chart.delay(0.25)) { grown = true } }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Format.items(category.count))
    }
}

/// The required confirmation, inside the window: count, size, where it goes and that Undo exists.
private struct CleanConfirmView: View {
    let cleaner: CompanionCleaner
    let plan: QuickCleanPlan

    /// What can really move: the plan minus what the latest check holds back.
    private var moving: [ScanItem] {
        let held = Set((cleaner.confirmationHeld ?? []).map(\.id))
        return held.isEmpty ? plan.items : plan.items.filter { !held.contains($0.id) }
    }

    var body: some View {
        let moving = moving
        let movingBytes = moving.reduce(Int64(0)) { $0 + $1.allocatedSize }
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack(alignment: .top, spacing: Metrics.control) {
                Image(systemName: "trash.circle.fill")
                    .font(TypeScale.title.weight(.regular))
                    .foregroundStyle(Palette.accentCyan)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    Text(moving.isEmpty ? "Nothing can move right now"
                         : "Move \(Format.items(moving.count)) (\(Format.bytes(movingBytes))) to the \(TrashWording.name)?")
                        .font(TypeScale.bodyStrong)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("These are recommended items, such as caches and logs. You can undo the move here or in History.")
                        .font(TypeScale.caption).foregroundStyle(CompanionInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    let estimate = CleanupEstimate(items: moving)
                    if estimate.sharedBytes > 0 {
                        Text("Up to \(Format.bytes(estimate.sharedBytes)) is shared with other files.")
                            .font(TypeScale.caption).foregroundStyle(CompanionInk.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(ResultWording.estimateDetail(estimated: estimate.estimatedReclaimBytes, format: Format.bytes))
                        .font(TypeScale.caption).foregroundStyle(CompanionInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let held = cleaner.confirmationHeld {
                if held.isEmpty {
                    Label("No open apps or active projects are blocking these items.", systemImage: "checkmark.shield")
                        .font(TypeScale.caption)
                        .foregroundStyle(CompanionInk.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: Metrics.inset) {
                        Label("\(Format.items(held.count)) will stay in place", systemImage: "hand.raised")
                            .font(TypeScale.captionStrong)
                            .foregroundStyle(Palette.warning)
                        ForEach(held.prefix(3)) { entry in
                            Text("\(entry.item.title) · \(entry.reason)")
                                .font(TypeScale.caption)
                                .foregroundStyle(CompanionInk.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if held.count > 3 {
                            DisclosureGroup("Show \(held.count - 3) more") {
                                ForEach(held.dropFirst(3)) { entry in
                                    Text("\(entry.item.title) · \(entry.reason)")
                                        .font(TypeScale.caption)
                                        .foregroundStyle(CompanionInk.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .font(TypeScale.caption)
                        }
                    }
                }
                Button("Check Again") { cleaner.recheckConfirmation() }
                    .buttonStyle(LinkButtonStyle())
                    .font(TypeScale.caption)
                    .disabled(cleaner.checkingConfirmation)
            } else {
                HStack(spacing: Metrics.compact) {
                    WorkingSpinner(size: 12).accessibilityHidden(true)
                    Text("Checking open apps and active projects…")
                        .font(TypeScale.caption)
                        .foregroundStyle(CompanionInk.secondary)
                }
            }
            HStack(spacing: Metrics.compact) {
                Spacer(minLength: 0)
                Button("Cancel") { cleaner.cancelConfirmation() }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    cleaner.confirm()
                } label: {
                    Label("Move to \(TrashWording.name)", systemImage: "trash")
                }
                .buttonStyle(PillButtonStyle(tint: Palette.freeAction, prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(cleaner.confirmationHeld == nil || cleaner.confirmationHeld?.count == plan.count)
            }
        }
        .padding(Metrics.inner)
        .background(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous).fill(Palette.accentCyan.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous).strokeBorder(Palette.accentCyan.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Confirm moving \(Format.items(moving.count)) to the \(TrashWording.name)")
    }
}

/// M25: the symbol of the work (trash, put back) pulses while it runs; a symbol effect, not a spinner loop.
private struct CleanWorkingRow: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: Metrics.control) {
            CompanionWorkingSymbol(symbol: symbol)
            Text(text).font(TypeScale.rowDetail).foregroundStyle(CompanionInk.secondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Metrics.tight)
        .accessibilityElement(children: .combine)
    }
}

private struct CleanDoneView: View {
    let cleaner: CompanionCleaner
    let receipt: QuickCleanReceipt
    @State private var undoTaps = 0
    @Environment(AppModel.self) private var model
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack(spacing: Metrics.inner) {
                ResultMark(symbol: receipt.moved > 0 ? "checkmark" : "exclamationmark",
                           tint: receipt.moved > 0 ? Palette.mint : Palette.warning, sparks: receipt.moved > 0)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    CountingBytes(bytes: receipt.bytes, prefix: "Moved ", suffix: " to the \(TrashWording.name)")
                        .font(TypeScale.subtitle.weight(.semibold))
                    Text(Format.items(receipt.moved))
                        .font(TypeScale.caption).foregroundStyle(CompanionInk.muted)
                    if let details = receipt.details {
                        if receipt.moved > 0 {
                            Text("Freed by this move: \(Format.bytes(details.reclaimedBytes)). Estimated after emptying the \(TrashWording.name): \(Format.bytes(details.estimatedReclaimBytes)).")
                                .font(TypeScale.caption).foregroundStyle(CompanionInk.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            if details.sharedBytes > 0 {
                                Text("Up to \(Format.bytes(details.sharedBytes)) may remain shared with other files.")
                                    .font(TypeScale.caption).foregroundStyle(CompanionInk.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if details.notMovedCount > 0 {
                            Text("\(Format.items(details.notMovedCount)) (\(Format.bytes(details.notMovedBytes))) remained in place.")
                                .font(TypeScale.caption).foregroundStyle(CompanionInk.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if receipt.moved > 0 { TrashFreeNote(ink: CompanionInk.muted, font: TypeScale.caption) }
                }
                Spacer(minLength: 0)
            }
            Failures(failures: receipt.failures, verb: "couldn't be moved")
            HStack(spacing: Metrics.compact) {
                if receipt.moved > 0 {
                    Button {
                        undoTaps += 1
                        cleaner.undo()
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .symbolEffect(.bounce, value: reduceMotion ? 0 : undoTaps)
                    }
                    .buttonStyle(PillButtonStyle(tint: Palette.mint))
                    .help("Puts everything back where it was.")
                }
                Button("Open \(TrashWording.name)") { model.openTrash() }
                    .buttonStyle(PillButtonStyle())
                Spacer(minLength: 0)
                Button("Done") { cleaner.done() }
                    .buttonStyle(PillButtonStyle())
            }
        }
    }
}

private struct CleanRestoredView: View {
    let cleaner: CompanionCleaner
    let receipt: QuickCleanReceipt
    let restored: Int
    let failures: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            HStack(spacing: Metrics.inner) {
                ResultMark(symbol: "arrow.uturn.backward", tint: Palette.mint)
                VStack(alignment: .leading, spacing: Metrics.pair) {
                    Text("Put back \(Format.items(restored))").font(TypeScale.subtitle.weight(.semibold))
                    Text(failures.isEmpty ? "Everything is where it was." : "Some items stayed in the \(TrashWording.name).")
                        .font(TypeScale.caption).foregroundStyle(CompanionInk.muted)
                }
                Spacer(minLength: 0)
                Button("Done") { cleaner.done() }
                    .buttonStyle(PillButtonStyle())
            }
            Failures(failures: failures, verb: "couldn't be put back")
        }
    }
}

private struct CleanNothingFound: View {
    let cleaner: CompanionCleaner
    let plan: QuickCleanPlan

    var body: some View {
        HStack(spacing: Metrics.inner) {
            ResultMark(symbol: "checkmark.seal", tint: Palette.mint)
            VStack(alignment: .leading, spacing: Metrics.pair) {
                Text("No recommended items right now").font(TypeScale.bodyStrong)
                Text(plan.needsAccess ? "Some places need Full Disk Access to check." : "No recommended caches or logs were found.")
                    .font(TypeScale.caption).foregroundStyle(plan.needsAccess ? Palette.warning : CompanionInk.muted)
            }
            Spacer(minLength: 0)
            Button("Done") { cleaner.done() }
                .buttonStyle(PillButtonStyle())
        }
    }
}

/// A tinted tile with a symbol that springs in with one burst ring; `sparks` adds one spark burst (success only, M25).
private struct ResultMark: View {
    let symbol: String
    let tint: Color
    var sparks = false
    @State private var shown = false
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        IconTile(symbol: symbol, accent: tint, size: 36, prominent: true)
            .background(BurstRing(color: tint))
            .background { if sparks { SparkBurst(tint: tint, size: 40) } }
            .scaleEffect(shown || reduceMotion ? 1 : 0.5)
            .opacity(shown || reduceMotion ? 1 : 0)
            .symbolEffect(.bounce, value: reduceMotion ? false : shown)
            .onAppear { Motion.perform(reduceMotion, Motion.pop) { shown = true } }
            .accessibilityHidden(true)
    }
}

private struct Failures: View {
    let failures: [String]
    let verb: String

    var body: some View {
        if !failures.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Metrics.tight) {
                    ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                        Text(failure)
                            .font(TypeScale.caption)
                            .foregroundStyle(CompanionInk.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, Metrics.tight)
            } label: {
                Label("\(Format.items(failures.count)) \(verb)", systemImage: "exclamationmark.triangle")
                    .font(TypeScale.caption).foregroundStyle(Palette.warning)
            }
            .help(failures.prefix(8).joined(separator: "\n"))
        }
    }
}
