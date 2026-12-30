import HousekeepingCore
import SwiftUI

/// The one scanning screen. Every module shows the same card (what is running, what it has found, where it is) and,
/// under it, the module's own checks. All figures come from the running scan. A bar has a fraction only when the scan
/// announced how many checks it runs; a walk of unknown length shows an indeterminate bar.
struct ScanPage<Checks: View>: View {
    let stage: ScanStage
    var promise = "Nothing changes until you confirm."
    /// Nil for the short checks that end by themselves.
    var stop: (() -> Void)?
    @ViewBuilder let checks: () -> Checks

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                stage
                checks()
            }
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.section)
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pageFooter {
            HStack {
                LandingPromise(text: promise)
                Spacer(minLength: Metrics.control)
                if let stop {
                    Button(stage.stopping ? "Stopping…" : "Stop Scan", action: stop)
                        .buttonStyle(SecondaryButtonStyle())
                        .keyboardShortcut(.cancelAction)
                        .disabled(stage.stopping)
                        .accessibilityLabel(stage.stopping ? "Stopping scan" : "Stop scan")
                }
            }
            .frame(minHeight: 36)
            .padding(.horizontal, Metrics.page)
            .padding(.vertical, Metrics.inner)
        }
    }
}

/// The scanning card. Its live figures are read by `Sampled` views at 4 Hz, so the card's own body runs only when a
/// check starts or finishes.
struct ScanStage: View {
    /// The figure in large type, when the scan has one that grows with real results.
    enum Headline {
        case bytes(String, () -> Int64)
        case items(String, () -> Int)
    }

    let style: ModuleStyle
    let title: String
    let roots: Roots
    let startedAt: Date
    var stopping = false
    var headline: Headline?
    /// Checks finished and checks announced. Nil while the total isn't known.
    var completed: (done: Int, total: Int)?
    /// What `completed` counts: "categories", "checks".
    var unit = "checks"
    /// What is being read right now, in words ("User Caches, Logs").
    var step: String?
    /// Grows by one when a finished check found something. Each rise plays one soft pulse.
    var discoveries = 0
    var items: (() -> Int)?
    let path: () -> String

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Metrics.block) {
                    summary.frame(minWidth: 320, maxWidth: .infinity, alignment: .leading)
                    OpticalWaveScanner(symbol: style.symbol, tint: style.accent, progress: fraction, side: 120)
                        .frame(width: 270)
                }
                summary
            }
            bar
            ScanPathLabel(roots: roots, read: path, maxWidth: 760)
        }
        .padding(Metrics.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.cardRadius, tint: style.accent.opacity(0.10))
        .scanBeam(active: !stopping, cornerRadius: Metrics.cardRadius, tint: style.accent)
    }

    private var fraction: Double? {
        completed.flatMap { $0.total > 0 ? Double($0.done) / Double($0.total) : nil }
    }

    @ViewBuilder private var bar: some View {
        if let completed, completed.total > 0 {
            ProgressView(value: Double(completed.done), total: Double(completed.total))
                .tint(style.accent)
                .motionAnimation(Motion.chart, value: completed.done)
                .accessibilityLabel("Finished \(unit)")
                .accessibilityValue("\(completed.done) of \(completed.total)")
        } else {
            ProgressView()
                .progressViewStyle(.linear)
                .tint(style.accent)
                .accessibilityLabel("Scan in progress")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Metrics.compact) {
            Text(style.title)
                .font(TypeScale.captionStrong)
                .foregroundStyle(Palette.secondary)
            Text(stopping ? "Stopping the scan…" : title)
                .font(TypeScale.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let headline {
                ScanFigure(headline: headline)
                    .background { DiscoveryPulse(count: discoveries, tint: style.accent) }
            }
            if let step {
                Text(step)
                    .font(TypeScale.body)
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .motionAnimation(Motion.quick, value: step)
                    .accessibilityLabel("Now checking \(step)")
            }
            ChipFlowLayout(spacing: Metrics.inner) {
                if let completed, completed.total > 0 {
                    Text("\(completed.done) of \(completed.total) \(unit) finished")
                        .rollingNumber(Double(completed.done))
                }
                if let items {
                    Sampled(items) { count in
                        Text("\(count.formatted()) items checked").rollingNumber(Double(count))
                    }
                }
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                    Text("\(elapsed) s elapsed").accessibilityLabel("Elapsed \(elapsed) seconds")
                }
            }
            .font(TypeScale.caption)
            .monospacedDigit()
            .foregroundStyle(Palette.secondary)
        }
    }
}

private struct ScanFigure: View {
    let headline: ScanStage.Headline

    var body: some View {
        switch headline {
        case .bytes(let label, let read):
            Sampled(read) { bytes in figure(Format.bytes(bytes), label: label, value: Double(bytes)) }
        case .items(let label, let read):
            Sampled(read) { count in figure(count.formatted(), label: label, value: Double(count)) }
        }
    }

    private func figure(_ text: String, label: String, value: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.compact) {
            Text(text)
                .font(TypeScale.display)
                .monospacedDigit()
                .foregroundStyle(Palette.textPrimary)
                .rollingNumber(value)
                .continuesScanFigure()
            Text(label)
                .font(TypeScale.label)
                .foregroundStyle(Palette.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }
}

/// One soft glow behind the figure when a finished check found something; nothing on appearance, nothing in a loop.
private struct DiscoveryPulse: View {
    let count: Int
    let tint: Color
    @Environment(\.reduceMotionEffective) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous)
                .fill(RadialGradient(colors: [tint.opacity(0.42), tint.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: 150))
                .padding(.horizontal, -Metrics.block)
                .padding(.vertical, -Metrics.inner)
                .phaseAnimator([false, true, false], trigger: count) { glow, lit in
                    glow.opacity(lit ? 1 : 0).scaleEffect(lit ? 1.04 : 0.94)
                } animation: { lit in
                    lit ? Motion.quick : Motion.reflection
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// The module's checks in one card. Each row fills in when its check really ends.
struct ScanChecks: View {
    let title: String
    let statuses: [ScanCategoryStatus]
    var preparing = "Preparing…"
    var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.control) {
            Text(title)
                .font(TypeScale.headline)
                .accessibilityAddTraits(.isHeader)
            if statuses.isEmpty {
                LoadingStateView(title: preparing, message: message, rows: 3)
            } else {
                LiveScanCategories(statuses: statuses)
            }
        }
        .padding(Metrics.section)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: Metrics.cardRadius, elevation: .rest)
    }
}

extension Array where Element == ScanCategoryStatus {
    /// Checks finished and announced; nil before the scan has said what it will run.
    var completed: (done: Int, total: Int)? { isEmpty ? nil : (finishedCategoryCount, count) }

    /// The checks running now, in words. Several run at once, so at most two are named.
    var currentStep: String? {
        let running = filter { $0.state == .scanning }.map(\.title)
        guard let first = running.first else { return nil }
        switch running.count {
        case 1: return first
        case 2: return "\(first) and \(running[1])"
        default: return "\(first), \(running[1]) and \(running.count - 2) more"
        }
    }
}

/// A scan whose checks report through one `ScanProgress` (App Manager, Privacy & Integrity, Resource Monitor): the
/// screen reads it at 4 Hz, so the model holds no copy of its progress.
struct ProgressScanPage: View {
    let style: ModuleStyle
    let title: String
    let progress: ScanProgress
    let startedAt: Date
    let roots: Roots
    var headline: ScanStage.Headline?
    var showsChecks = true

    var body: some View {
        Sampled({ progress.categoryStatuses }) { statuses in
            ScanPage(stage: ScanStage(style: style, title: title, roots: roots, startedAt: startedAt, headline: headline,
                                      completed: statuses.completed, step: statuses.currentStep,
                                      discoveries: statuses.discoveryCount, path: { progress.currentPath })) {
                if showsChecks { ScanChecks(title: "Checks", statuses: statuses) }
            }
        }
    }
}
