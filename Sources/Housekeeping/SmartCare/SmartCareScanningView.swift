import HousekeepingCore
import SwiftUI

/// The shared scanning page with one row per check: waiting, scanning, then done with what it found. Reclaim's row
/// lists the categories it is reading.
struct SmartCareScanningView: View {
    let model: SmartCareModel
    let flow: ModuleFlow
    @State private var confirmStop = false
    @State private var startedAt = Date()
    @Environment(AppModel.self) private var app

    var body: some View {
        let parts = model.scannedParts
        let done = parts.compactMap { part in if case .done(let summary) = model.state(part) { summary } else { nil } }
        let running = parts.filter { model.state($0) == .scanning }
        ScanPage(stage: ScanStage(style: .of(.smartCare), title: "Checking your Mac", roots: app.roots,
                                  startedAt: startedAt, stopping: flow.stoppingScan,
                                  headline: .bytes("found so far") { foundBytes },
                                  completed: parts.isEmpty ? nil : (done.count, parts.count),
                                  step: running.isEmpty ? nil : running.map(\.title).formatted(.list(type: .and)),
                                  discoveries: done.filter { !$0.isEmpty }.count + flow.categoryStatuses.discoveryCount,
                                  items: { flow.itemsVisited }, path: { flow.currentPath }),
                 stop: { confirmStop = true }) {
            VStack(spacing: Metrics.pair) {
                ForEach(parts, id: \.self) { part in
                    let state = model.state(part)
                    PartProgressRow(part: part, state: state)
                    if part == .cleanup, state == .scanning, !flow.categoryStatuses.isEmpty {
                        reclaimProgress.transition(.blurFade)
                    }
                }
            }
            .motionAnimation(Motion.screen, value: model.state(.cleanup))
            .padding(Metrics.inner)
            .frame(maxWidth: .infinity)
            .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .rest)
        }
        .onAppear { startedAt = Date() }
        .scanStopDialog(flow: flow, isPresented: $confirmStop)
    }

    /// What finished checks found, plus Reclaim's finished categories while that check still runs.
    private var foundBytes: Int64 {
        model.scannedParts.reduce(0) { sum, part in
            switch model.state(part) {
            case .done(let summary): sum + (part.isRemovable ? summary.bytes : 0)
            case .scanning where part == .cleanup: sum + flow.categoryStatuses.foundBytes
            default: sum
            }
        }
    }

    private var reclaimProgress: some View {
        let statuses = flow.categoryStatuses
        return VStack(alignment: .leading, spacing: Metrics.compact) {
            Text("\(statuses.finishedCategoryCount) of \(statuses.count) categories finished")
                .font(TypeScale.captionStrong)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
                .rollingNumber(Double(statuses.finishedCategoryCount))
            LiveScanCategories(statuses: Array(statuses.filter { $0.state == .scanning }.prefix(4)))
        }
        .padding(.horizontal, Metrics.inner)
        .padding(.bottom, Metrics.compact)
    }
}

struct PartProgressRow: View {
    let part: SmartCarePart
    let state: SmartCareModel.PartState
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        ListRow(title: part.title, subtitle: part.shortDetail, minHeight: 48) {
            icon
        } trailing: {
            trailing
        }
        .background {
            if state == .scanning {
                RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [part.accent.opacity(0.12), Palette.cream.opacity(0.04)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.rowRadius, style: .continuous)
                            .strokeBorder(part.accent.opacity(0.35), lineWidth: 1)
                    )
                    .transition(.opacity)
            }
        }
        .motionAnimation(Motion.snappy, value: state)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(part.title)
        .accessibilityValue(accessibilityValue)
    }

    private var isWaiting: Bool { state == .waiting || state == .stopped }

    private var icon: some View {
        IconTile(symbol: part.symbol, accent: part.accent, size: 32)
            .opacity(isWaiting ? 0.45 : 1)

    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .waiting:
            Text("Waiting").font(TypeScale.body).foregroundStyle(Palette.secondary)
        case .stopped:
            Text("Stopped").font(TypeScale.body).foregroundStyle(Palette.secondary)
        case .scanning:
            WorkingLabel("Scanning…", tint: part.accent).font(TypeScale.body).foregroundStyle(Palette.cream)
        case .done(let summary):
            HStack(spacing: Metrics.compact) {
                if summary.needsFullDiskAccess {
                    Chip(text: "Needs access", symbol: "lock", tint: Palette.warning)
                }
                if let value = summary.valueText {
                    Text(value)
                        .font(TypeScale.rowDetail)
                        .monospacedDigit()
                        .foregroundStyle(summary.isEmpty ? Palette.secondary : Palette.cream)
                }
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Palette.mint)
                    .symbolEffect(.bounce, value: reduceMotion ? 0 : summary.seconds)
                    .transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
            }
        }
    }

    private var accessibilityValue: String {
        switch state {
        case .waiting: "Waiting"
        case .stopped: "Stopped before it finished"
        case .scanning: "Scanning"
        case .done(let summary):
            (["Finished", summary.valueText] + [summary.needsFullDiskAccess ? "Needs Full Disk Access" : nil]).compactMap { $0 }
                .joined(separator: ", ")
        }
    }
}

extension SmartCarePart {
    /// What the part looks at, under its title.
    var shortDetail: String {
        switch self {
        case .cleanup: "Caches, logs and other junk"
        case .duplicates: "Exact copies in your home folder"
        case .leftovers: "Removed apps and old installers"
        case .privacy: "Browser history and cookies"
        case .startup: "Background items"
        }
    }
}

extension SmartCarePartSummary {
    /// Nothing was found (and nothing was blocked).
    var isEmpty: Bool {
        switch part {
        case .privacy: (privacy?.traces ?? 0) == 0
        case .startup: (startup?.attention ?? 0) == 0
        default: bytes == 0
        }
    }

    /// "1.2 GB", "35 traces", "3 to check"; nil when a blocked part found nothing to show.
    @MainActor var valueText: String? { // `Format.bytes` is main-actor (M26 P16)
        if isEmpty && needsFullDiskAccess { return nil }
        switch part {
        case .privacy:
            let traces = privacy?.traces ?? 0
            return traces == 0 ? "No traces" : traces == 1 ? "1 trace" : "\(traces.formatted()) traces"
        case .startup:
            let count = startup?.attention ?? 0
            return count == 0 ? "All fine" : "\(count) to check"
        default:
            return bytes == 0 ? "Nothing found" : Format.bytes(bytes)
        }
    }
}
