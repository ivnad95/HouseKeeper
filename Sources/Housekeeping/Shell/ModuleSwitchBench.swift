#if HOUSEKEEPER_DEV
import AppKit
import Foundation
import HousekeepingCore
import os

/// B10 (M26 D7), development builds only: logs each sidebar switch (`selectedModule` changes) in the `motion`
/// category. Those ordinary log entries record only when a switch occurs.
/// `HK_SWITCH_BENCH=1` drives six switches after launch, three into new modules and three back into seen ones,
/// and records a `module.switch` signpost and a `P6SWITCH` line for each. The duration runs from navigation until
/// the main run loop has laid out and displayed the window; it does not measure when the display presents a frame.
/// Set `HK_SWITCH_BENCH_OUTPUT` to a file path to save those lines. The 1.5-second pauses between switches are
/// programmed delays and are not rendering measurements.
@MainActor
enum ModuleSwitchBench {
    static let log = Logger(subsystem: "app.housekeeping", category: "motion")

    static let isDriving = ProcessInfo.processInfo.environment["HK_SWITCH_BENCH"] == "1"

    /// Time from navigation until the main run loop has laid out and displayed the window.
    static let firstVisitBudgetMs = 250.0
    static let returnVisitBudgetMs = 100.0

    static func switched(from old: ModuleID, to new: ModuleID) {
        log.notice("module switch \(old.rawValue, privacy: .public) -> \(new.rawValue, privacy: .public)")
    }

    /// Cleanup is on screen at launch; the first three go somewhere new, the last three return.
    static func drive(_ model: AppModel) async {
        guard isDriving else { return }
        try? await Task.sleep(for: .seconds(3))
        let output = ProcessInfo.processInfo.environment["HK_SWITCH_BENCH_OUTPUT"]
        var lines: [String] = []
        let modules: [ModuleID] = [.smartCare, .performance, .protection, .smartCare, .cleanup, .performance]
        for (index, module) in modules.enumerated() {
            let interval = BenchSignposts.begin("module.switch")
            let start = ContinuousClock.now
            model.navigate(to: .module(module))
            // Let SwiftUI process the navigation, then force layout and display on the main thread.
            await Task.yield()
            for window in NSApplication.shared.windows where window.isVisible {
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            }
            // The end of the current run-loop turn includes Core Animation's commit.
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.main.async {
                    for window in NSApplication.shared.windows where window.isVisible {
                        window.contentView?.layoutSubtreeIfNeeded()
                        window.displayIfNeeded()
                    }
                    continuation.resume()
                }
            }
            let duration = start.duration(to: .now)
            let ms = Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
            BenchSignposts.end("module.switch", interval)
            let returning = index >= 3
            let budget = returning ? returnVisitBudgetMs : firstVisitBudgetMs
            let line = String(format: "P6SWITCH | %d | %@ | %@ | %.2f | %.0f | %@", index + 1, module.rawValue,
                              returning ? "return" : "first", ms, budget, ms <= budget ? "within budget" : "over budget")
            log.notice("\(line, privacy: .public)")
            lines.append(line)
            try? await Task.sleep(for: .milliseconds(1500))
        }
        if let output, !output.isEmpty {
            try? (lines.joined(separator: "\n") + "\n").write(toFile: output, atomically: true, encoding: .utf8)
        }
        log.notice("module switch bench done")
    }
}
#endif
