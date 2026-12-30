import HousekeepingCore
import SwiftUI

/// One row per part: waiting → scanning (comet) → done ✓ with what it found, or needs access.
struct SmartCareScanningView: View {
    let model: SmartCareModel
    let flow: ModuleFlow
    @State private var confirmStop = false
    @Environment(AppModel.self) private var app

    var body: some View {
        let parts = model.scannedParts
        let done = parts.filter { if case .done = model.state($0) { true } else { false } }.count
        let active = parts.filter { model.state($0) == .scanning }
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    Text("System Overview")
                        .font(TypeScale.captionStrong)
                        .foregroundStyle(Palette.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Metrics.card) {
                            summary(done: done, total: parts.count, active: active.count)
                                .frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
                            scanner(done: done, total: parts.count, active: active.first)
                                .frame(width: 240)
                        }
                        summary(done: done, total: parts.count, active: active.count)
                    }
                    if parts.isEmpty {
                        ProgressView().progressViewStyle(.linear)
                            .accessibilityLabel("Preparing the scan")
                    } else {
                        ProgressView(value: Double(done), total: Double(parts.count))
                            .tint(Palette.freeAction)
                            .accessibilityLabel("Completed checks")
                            .accessibilityValue("\(done) of \(parts.count)")
                    }
                    ScanPathLabel(roots: app.roots, read: { flow.currentPath }, maxWidth: 760)
                }
                .padding(Metrics.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: Metrics.cardRadius, tint: Palette.pool.opacity(0.10))

                VStack(spacing: Metrics.pair) {
                    ForEach(parts, id: \.self) { part in
                        PartProgressRow(part: part, state: model.state(part))
                        if part == .cleanup, model.state(part) == .scanning, !flow.categoryStatuses.isEmpty {
                            cleanupProgress
                        }
                    }
                }
                .padding(Metrics.inner)
                .frame(maxWidth: .infinity)
                .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .rest)
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.section)
            .frame(maxWidth: 960)
            .frame(maxWidth: .infinity)
        }
        .pageFooter {
            HStack {
                Label("Nothing changes until you confirm.", systemImage: "checkmark.shield")
                    .font(TypeScale.caption)
                    .foregroundStyle(Palette.secondary)
                Spacer()
                ScanStopButton(flow: flow) { confirmStop = true }
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.inner)
        }
        .scanStopDialog(flow: flow, isPresented: $confirmStop)
    }

    private func summary(done: Int, total: Int, active: Int) -> some View {
        VStack(alignment: .leading, spacing: Metrics.compact) {
            Text(flow.stoppingScan ? "Stopping the scan…" : "Checking your Mac")
                .font(TypeScale.title)
                .accessibilityAddTraits(.isHeader)
            Text(total == 0 ? "Preparing the selected checks…" :
                 "\(done) of \(total) checks finished" + (active > 0 ? " · \(active) running" : ""))
                .font(TypeScale.body)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
            Sampled({ flow.itemsVisited }) { found in
                Text("\(found.formatted()) items checked")
                    .font(TypeScale.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.secondary)
            }
        }
    }

    private func scanner(done: Int, total: Int, active: SmartCarePart?) -> some View {
        OpticalWaveScanner(
            symbol: active?.symbol ?? "waveform.path.ecg",
            tint: active?.accent ?? Palette.peach,
            progress: total == 0 ? nil : Double(done) / Double(total),
            side: 100
        )
    }

    private var cleanupProgress: some View {
        let statuses = flow.categoryStatuses
        return VStack(alignment: .leading, spacing: Metrics.compact) {
            Text("Reclaim: \(statuses.finishedCategoryCount) of \(statuses.count) categories finished")
                .font(TypeScale.captionStrong)
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
            LiveScanCategories(statuses: statuses.filter { $0.state == .scanning }.prefix(4).map { $0 })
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
                    .shadow(color: part.accent.opacity(0.15), radius: 8)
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
            Text("Scanning…").font(TypeScale.body).foregroundStyle(Palette.cream)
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
                    .shadow(color: Palette.mint.opacity(0.55), radius: 4)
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
